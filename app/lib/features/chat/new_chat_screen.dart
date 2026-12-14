import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/chat_repository.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';

/// Start a 1:1 chat with a friend, or create a group chat.
/// With [addToConversation] it picks people to add to an existing group.
class NewChatScreen extends ConsumerStatefulWidget {
  const NewChatScreen({super.key, this.addToConversation});
  final String? addToConversation;
  @override
  ConsumerState<NewChatScreen> createState() => _NewChatScreenState();
}

class _NewChatScreenState extends ConsumerState<NewChatScreen> {
  late bool _group = widget.addToConversation != null;
  final _selected = <String>{};
  final _title = TextEditingController();
  String _q = '';
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _openDirect(UserSummary u) async {
    setState(() => _busy = true);
    try {
      final id = await ref.read(chatRepo).directWith(u.id);
      if (mounted) context.pushReplacement('/chat/$id');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _create() async {
    final add = widget.addToConversation;
    if (_selected.isEmpty) return;
    if (add == null && _title.text.trim().isEmpty) {
      showInfo(context, context.tr('group_name_required'));
      return;
    }
    setState(() => _busy = true);
    try {
      if (add != null) {
        await ref.read(chatRepo).addMembers(add, _selected.toList());
        if (mounted) Navigator.of(context).pop(true);
      } else {
        final id = await ref.read(chatRepo).createGroup(_title.text.trim(), _selected.toList());
        ref.read(chatTick.notifier).state++;
        if (mounted) context.pushReplacement('/chat/$id');
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final friends = ref.watch(friendsProvider);
    final adding = widget.addToConversation != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr(adding ? 'add_members' : (_group ? 'new_group' : 'new_chat'))),
        actions: [
          if (_group)
            TextButton(
              onPressed: _busy || _selected.isEmpty ? null : _create,
              child: Text(context.tr(adding ? 'add' : 'create')),
            ),
        ],
      ),
      body: Column(children: [
        if (_group && !adding)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: TextField(
              controller: _title,
              maxLength: 80,
              decoration: InputDecoration(labelText: context.tr('group_name'), prefixIcon: const Icon(Icons.groups)),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: TextField(
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: context.tr('search_friends_hint'), isDense: true),
            onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
          ),
        ),
        if (!_group)
          ListTile(
            leading: const CircleAvatar(backgroundColor: Brand.teal, child: Icon(Icons.group_add, color: Colors.white)),
            title: Text(context.tr('new_group'), style: const TextStyle(fontWeight: FontWeight.w700)),
            onTap: () => setState(() => _group = true),
          ),
        if (_busy) const LinearProgressIndicator(),
        Expanded(
          child: friends.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => EmptyState(icon: Icons.wifi_off, text: errorText(context, e)),
            data: (list) {
              final f = list
                  .where((u) => _q.isEmpty || u.fullName.toLowerCase().contains(_q) || u.username.toLowerCase().contains(_q))
                  .toList();
              if (f.isEmpty) return EmptyState(icon: Icons.people_outline, text: context.tr('no_friends'));
              return ListView.builder(
                itemCount: f.length,
                itemBuilder: (_, i) {
                  final u = f[i];
                  if (!_group) {
                    return ListTile(
                      leading: UserAvatar(name: u.fullName, url: u.profileImage, status: u.status),
                      title: Text(u.fullName),
                      subtitle: Text('@${u.username}'),
                      onTap: _busy ? null : () => _openDirect(u),
                    );
                  }
                  return CheckboxListTile(
                    value: _selected.contains(u.id),
                    onChanged: (v) => setState(() => v == true ? _selected.add(u.id) : _selected.remove(u.id)),
                    secondary: UserAvatar(name: u.fullName, url: u.profileImage, status: u.status),
                    title: Text(u.fullName),
                    subtitle: Text('@${u.username}'),
                  );
                },
              );
            },
          ),
        ),
      ]),
    );
  }
}
