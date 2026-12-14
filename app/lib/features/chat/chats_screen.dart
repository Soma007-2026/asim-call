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
import 'chat_actions.dart';

/// Chats tab: pinned first, then most recent; unread badges; long-press
/// for pin / mute / delete.
class ChatsScreen extends ConsumerWidget {
  const ChatsScreen({super.key});

  Future<void> _menu(BuildContext context, WidgetRef ref, Conversation c) async {
    final repo = ref.read(chatRepo);
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: Icon(c.pinned ? Icons.push_pin_outlined : Icons.push_pin),
            title: Text(ctx.tr(c.pinned ? 'unpin_chat' : 'pin_chat')),
            onTap: () => Navigator.pop(ctx, 'pin'),
          ),
          ListTile(
            leading: Icon(c.muted ? Icons.notifications_active_outlined : Icons.notifications_off_outlined),
            title: Text(ctx.tr(c.muted ? 'unmute_chat' : 'mute_chat')),
            onTap: () => Navigator.pop(ctx, 'mute'),
          ),
          ListTile(
            leading: Icon(Icons.delete_outline, color: Theme.of(ctx).colorScheme.error),
            title: Text(ctx.tr(c.isGroup ? 'leave_group' : 'delete_chat'),
                style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
            onTap: () => Navigator.pop(ctx, 'delete'),
          ),
        ]),
      ),
    );
    if (choice == null || !context.mounted) return;
    try {
      switch (choice) {
        case 'pin':
          await repo.pin(c.id, !c.pinned);
        case 'mute':
          await repo.mute(c.id, !c.muted);
        case 'delete':
          final ok = await confirmDialog(context, context.tr(c.isGroup ? 'leave_group_confirm' : 'delete_chat_confirm'),
              danger: true);
          if (!ok) return;
          await repo.leave(c.id);
      }
      ref.read(chatTick.notifier).state++;
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(conversationsProvider);
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text(context.tr('chats')),
        actions: [
          IconButton(
            tooltip: context.tr('search_messages'),
            icon: const Icon(Icons.search),
            onPressed: () => context.push('/chat-search'),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: context.tr('new_chat'),
        onPressed: () => context.push('/chat-new'),
        child: const Icon(Icons.chat),
      ),
      body: RefreshIndicator(
        onRefresh: () async => ref.read(chatTick.notifier).state++,
        child: data.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(children: [
            EmptyState(
              icon: Icons.wifi_off,
              text: errorText(context, e),
              action: TextButton(onPressed: () => ref.read(chatTick.notifier).state++, child: Text(context.tr('retry'))),
            ),
          ]),
          data: (list) => list.isEmpty
              ? ListView(children: [
                  EmptyState(
                    icon: Icons.chat_bubble_outline,
                    text: context.tr('no_chats'),
                    action: FilledButton.tonal(onPressed: () => context.push('/chat-new'), child: Text(context.tr('new_chat'))),
                  ),
                ])
              : ListView.separated(
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const Divider(height: 1, indent: 76),
                  itemBuilder: (_, i) => _ChatRow(
                    c: list[i],
                    onTap: () => context.push('/chat/${list[i].id}'),
                    onLongPress: () => _menu(context, ref, list[i]),
                  ),
                ),
        ),
      ),
    );
  }
}

class _ChatRow extends StatelessWidget {
  const _ChatRow({required this.c, required this.onTap, required this.onLongPress});
  final Conversation c;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final mine = c.lastSenderId == currentUserId;
    final preview = messagePreview(context, c.lastKind, c.lastBody, deleted: c.lastDeleted);
    final hint = Theme.of(context).hintColor;
    return ListTile(
      onTap: onTap,
      onLongPress: onLongPress,
      leading: c.isGroup
          ? CircleAvatar(
              radius: 24,
              backgroundColor: Brand.teal.withValues(alpha: 0.15),
              child: const Icon(Icons.groups, color: Brand.teal),
            )
          : UserAvatar(name: c.title, url: c.avatar, status: c.otherStatus),
      title: Row(children: [
        Expanded(
          child: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
        if (c.lastAt != null)
          Text(chatListTime(context, c.lastAt!),
              style: TextStyle(fontSize: 12, color: c.unread > 0 ? Brand.green : hint)),
      ]),
      subtitle: Row(children: [
        if (mine && c.lastKind != 'system') Icon(Icons.done_all, size: 16, color: hint),
        if (mine && c.lastKind != 'system') const SizedBox(width: 4),
        Expanded(child: Text(preview, maxLines: 1, overflow: TextOverflow.ellipsis)),
        if (c.muted) Icon(Icons.notifications_off, size: 16, color: hint),
        if (c.pinned) Icon(Icons.push_pin, size: 16, color: hint),
        if (c.unread > 0) ...[
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: c.muted ? Colors.grey : Brand.green,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text('${c.unread}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        ],
      ]),
    );
  }
}
