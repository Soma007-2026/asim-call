import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/chat_models.dart';
import '../../data/chat_repository.dart';
import '../../data/repositories.dart';
import '../common/user_tile.dart';

/// Group chat details: name, members, add / remove (admin), leave.
class GroupInfoScreen extends ConsumerStatefulWidget {
  const GroupInfoScreen({super.key, required this.conversationId});
  final String conversationId;
  @override
  ConsumerState<GroupInfoScreen> createState() => _GroupInfoScreenState();
}

class _GroupInfoScreenState extends ConsumerState<GroupInfoScreen> {
  final _repo = ChatRepository.instance;
  ConversationInfo? _info;
  List<ChatMember> _members = [];
  bool _loading = true;
  Object? _error;

  String get _id => widget.conversationId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([_repo.info(_id), _repo.members(_id)]);
      if (!mounted) return;
      setState(() {
        _info = r[0] as ConversationInfo?;
        _members = r[1] as List<ChatMember>;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  Future<void> _run(Future<void> Function() f) async {
    try {
      await f();
      ref.read(chatTick.notifier).state++;
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _rename() async {
    final c = TextEditingController(text: _info?.title);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr('rename_group')),
        content: TextField(controller: c, maxLength: 80, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: Text(ctx.tr('save'))),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) await _run(() => _repo.rename(_id, name));
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('group_info'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null || info == null
              ? EmptyState(icon: Icons.error_outline, text: _error == null ? context.tr('no_results') : errorText(context, _error!))
              : ListView(children: [
                  const SizedBox(height: 20),
                  const Center(
                    child: CircleAvatar(radius: 44, backgroundColor: Brand.teal, child: Icon(Icons.groups, size: 48, color: Colors.white)),
                  ),
                  const SizedBox(height: 12),
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Flexible(
                      child: Text(info.title,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                    ),
                    if (info.isAdmin) IconButton(icon: const Icon(Icons.edit, size: 20), onPressed: _rename),
                  ]),
                  Text(context.tr('members_count', {'n': _members.length}), textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  if (info.isAdmin)
                    ListTile(
                      leading: const CircleAvatar(backgroundColor: Brand.blue, child: Icon(Icons.person_add, color: Colors.white)),
                      title: Text(context.tr('add_members')),
                      onTap: () async {
                        final added = await context.push<bool>('/chat-new?add=$_id');
                        if (added == true) await _load();
                      },
                    ),
                  for (final m in _members)
                    ListTile(
                      leading: UserAvatar(name: m.fullName, url: m.profileImage, status: m.status),
                      title: Text(m.userId == currentUserId ? '${m.fullName} (${context.tr('you')})' : m.fullName),
                      subtitle: Text(statusText(context, m.status)),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (m.isAdmin) Chip(label: Text(context.tr('admin')), visualDensity: VisualDensity.compact),
                        if (info.isAdmin && m.userId != currentUserId)
                          IconButton(
                            tooltip: context.tr('remove'),
                            icon: Icon(Icons.remove_circle_outline, color: Theme.of(context).colorScheme.error),
                            onPressed: () async {
                              if (await confirmDialog(context, context.tr('remove_member_confirm', {'name': m.fullName}), danger: true)) {
                                await _run(() => _repo.removeMember(_id, m.userId));
                              }
                            },
                          ),
                      ]),
                      onTap: m.userId == currentUserId ? null : () => context.push('/user/${m.userId}'),
                    ),
                  const Divider(),
                  ListTile(
                    leading: Icon(Icons.logout, color: Theme.of(context).colorScheme.error),
                    title: Text(context.tr('leave_group'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    onTap: () async {
                      if (!await confirmDialog(context, context.tr('leave_group_confirm'), danger: true)) return;
                      try {
                        await _repo.leave(_id);
                        ref.read(chatTick.notifier).state++;
                        if (context.mounted) context.go('/');
                      } catch (e) {
                        if (context.mounted) showError(context, e);
                      }
                    },
                  ),
                ]),
    );
  }
}
