import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/widgets.dart';
import '../../data/chat_models.dart';
import '../../data/chat_repository.dart';
import 'chat_actions.dart';

/// Search text messages in all chats, or in one chat ([conversationId]).
/// In single-chat mode it pops with the chosen message id.
class ChatSearchScreen extends StatefulWidget {
  const ChatSearchScreen({super.key, this.conversationId});
  final String? conversationId;
  @override
  State<ChatSearchScreen> createState() => _ChatSearchScreenState();
}

class _ChatSearchScreenState extends State<ChatSearchScreen> {
  final _q = TextEditingController();
  Timer? _debounce;
  List<MessageHit>? _hits;
  bool _loading = false;
  Object? _error;

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _onChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _search(v.trim()));
  }

  Future<void> _search(String q) async {
    if (q.length < 2) {
      setState(() => _hits = null);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await ChatRepository.instance.search(q, conversationId: widget.conversationId);
      if (mounted && _q.text.trim() == q) setState(() => _hits = r);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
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
          decoration: InputDecoration(
            hintText: context.tr(widget.conversationId == null ? 'search_messages' : 'search_in_chat'),
            border: InputBorder.none,
            filled: false,
          ),
        ),
      ),
      body: Column(children: [
        if (_loading) const LinearProgressIndicator(),
        Expanded(child: _body()),
      ]),
    );
  }

  Widget _body() {
    if (_error != null) return EmptyState(icon: Icons.error_outline, text: errorText(context, _error!));
    final hits = _hits;
    if (hits == null) return EmptyState(icon: Icons.manage_search, text: context.tr('search_min'));
    if (hits.isEmpty) return EmptyState(icon: Icons.search_off, text: context.tr('no_results'));
    final q = _q.text.trim().toLowerCase();
    return ListView.separated(
      itemCount: hits.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final h = hits[i];
        return ListTile(
          title: Text(
            widget.conversationId == null ? h.conversationTitle : (h.senderName ?? ''),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: _highlighted(h.body, q),
          trailing: Text(chatListTime(context, h.createdAt), style: const TextStyle(fontSize: 12)),
          onTap: () {
            if (widget.conversationId != null) {
              Navigator.of(context).pop(h.id);
            } else {
              context.push('/chat/${h.conversationId}');
            }
          },
        );
      },
    );
  }

  Widget _highlighted(String body, String q) {
    final i = body.toLowerCase().indexOf(q);
    if (q.isEmpty || i < 0) return Text(body, maxLines: 2, overflow: TextOverflow.ellipsis);
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: body.substring(0, i)),
        TextSpan(
          text: body.substring(i, i + q.length),
          style: const TextStyle(fontWeight: FontWeight.w800, backgroundColor: Color(0x55FFC107)),
        ),
        TextSpan(text: body.substring(i + q.length)),
      ]),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }
}
