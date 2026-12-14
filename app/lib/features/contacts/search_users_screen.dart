import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/phone.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../common/user_tile.dart';

/// Search by name, username, exact phone number or exact email address.
/// Phones / emails are only matched on the server and never returned.
class SearchUsersScreen extends ConsumerStatefulWidget {
  const SearchUsersScreen({super.key, this.initialQuery});
  final String? initialQuery;
  @override
  ConsumerState<SearchUsersScreen> createState() => _SearchUsersScreenState();
}

class _SearchUsersScreenState extends ConsumerState<SearchUsersScreen> {
  final _q = TextEditingController();
  Timer? _debounce;
  List<UserSummary>? _results;
  bool _loading = false;
  Object? _error;

  void _onChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _search(v.trim()));
  }

  Future<void> _search(String q) async {
    if (q.length < 2) {
      setState(() => _results = null);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // phone numbers typed in local format are sent in E.164
      var term = q;
      if (looksLikePhone(q)) {
        final iso = countryOfE164(ref.read(myProfileProvider).valueOrNull?.phone) ?? deviceCountry();
        term = toE164(q, iso: iso, strict: false) ?? q;
      }
      final r = await ref.read(userRepo).search(term);
      if (mounted && _q.text.trim() == q) setState(() => _results = r);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _add(UserSummary u) async {
    try {
      await ref.read(userRepo).sendFriendRequest(u.id);
      if (!mounted) return;
      showInfo(context, context.tr('request_sent'));
      ref.read(refreshTick.notifier).state++;
      _search(_q.text.trim());
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  void initState() {
    super.initState();
    final q = widget.initialQuery?.trim() ?? '';
    if (q.isNotEmpty) {
      _q.text = q;
      WidgetsBinding.instance.addPostFrameCallback((_) => _search(q));
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _q,
          autofocus: true,
          onChanged: _onChanged,
          textInputAction: TextInputAction.search,
          onSubmitted: (v) => _search(v.trim()),
          decoration: InputDecoration(
            hintText: context.tr('search_hint'),
            prefixIcon: const Icon(Icons.search),
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
          ),
        ),
      ),
      body: Column(children: [
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        Expanded(child: _body()),
      ]),
    );
  }

  Widget _body() {
    if (_error != null) return EmptyState(icon: Icons.wifi_off, text: errorText(context, _error!));
    final r = _results;
    if (r == null) return EmptyState(icon: Icons.person_search, text: context.tr('search_min'));
    if (r.isEmpty) return EmptyState(icon: Icons.search_off, text: context.tr('no_results'));
    return ListView.builder(
      itemCount: r.length,
      itemBuilder: (_, i) {
        final u = r[i];
        Widget trailing;
        if (u.isFriend) {
          trailing = Chip(label: Text(context.tr('friend')));
        } else if (u.requestStatus == 'pending' && u.requestOutgoing) {
          trailing = Chip(label: Text(context.tr('request_sent')));
        } else if (u.requestStatus == 'pending') {
          trailing = FilledButton.tonal(onPressed: () => _add(u), child: Text(context.tr('accept')));
        } else {
          trailing = IconButton.filledTonal(
            tooltip: context.tr('add_friend'),
            icon: const Icon(Icons.person_add_alt_1),
            onPressed: () => _add(u),
          );
        }
        return UserTile(user: u, trailing: trailing);
      },
    );
  }
}
