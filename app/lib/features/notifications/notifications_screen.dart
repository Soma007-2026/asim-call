import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  static (IconData, Color) _icon(String type) => switch (type) {
        'friend_request' => (Icons.person_add_alt_1, Brand.blue),
        'friend_accepted' => (Icons.how_to_reg, Brand.green),
        'room_invite' || 'group_call' => (Icons.groups, Brand.teal),
        'missed_call' => (Icons.call_missed, Brand.red),
        'incoming_video_call' => (Icons.videocam, Brand.blue),
        _ => (Icons.call, Brand.green),
      };

  Future<void> _open(BuildContext context, WidgetRef ref, AppNotification n) async {
    final repo = ref.read(notificationRepo);
    if (!n.read) {
      await repo.markRead(n.id).catchError((_) {});
      ref.invalidate(notificationsProvider);
    }
    if (!context.mounted) return;
    switch (n.type) {
      case 'room_invite':
        context.push('/join?code=${n.payload['room_code']}');
      case 'missed_call':
        context.push('/history');
      default:
        if (n.actorId != null) context.push('/user/${n.actorId}');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(notificationsProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('notifications')),
        actions: [
          IconButton(
            tooltip: context.tr('mark_all_read'),
            icon: const Icon(Icons.done_all),
            onPressed: () async {
              try {
                await ref.read(notificationRepo).markAllRead();
                ref.invalidate(notificationsProvider);
              } catch (e) {
                if (context.mounted) showError(context, e);
              }
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(notificationsProvider),
        child: data.when(
          data: (list) => list.isEmpty
              ? ListView(children: [EmptyState(icon: Icons.notifications_none, text: context.tr('no_notifications'))])
              : ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final n = list[i];
                    final (icon, color) = _icon(n.type);
                    return Dismissible(
                      key: ValueKey(n.id),
                      onDismissed: (_) => ref.read(notificationRepo).delete(n.id).catchError((_) {}),
                      background: Container(color: Brand.red.withValues(alpha: 0.2)),
                      child: ListTile(
                        tileColor: n.read ? null : Brand.blue.withValues(alpha: 0.06),
                        leading: CircleAvatar(backgroundColor: color.withValues(alpha: 0.15), child: Icon(icon, color: color)),
                        title: Text(
                          context.tr('n_${n.type}', {'name': n.message}),
                          style: TextStyle(fontWeight: n.read ? FontWeight.w400 : FontWeight.w700),
                        ),
                        subtitle: Text(
                          [
                            if (n.payload['room_name'] != null) n.payload['room_name'],
                            DateFormat.yMMMd(context.isArabic ? 'ar' : 'en').add_jm().format(n.createdAt),
                          ].join(' · '),
                        ),
                        onTap: () => _open(context, ref, n),
                      ),
                    );
                  },
                ),
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(children: [EmptyState(icon: Icons.wifi_off, text: errorText(context, e))]),
        ),
      ),
    );
  }
}
