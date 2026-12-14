import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../chat/chat_actions.dart';
import '../common/user_tile.dart';
import 'report_sheet.dart';

class UserProfileScreen extends ConsumerStatefulWidget {
  const UserProfileScreen({super.key, required this.userId});
  final String userId;
  @override
  ConsumerState<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends ConsumerState<UserProfileScreen> {
  late Future<UserProfile?> _future = _load();
  bool _busy = false;

  Future<UserProfile?> _load() => ref.read(userRepo).profile(widget.userId);

  Future<void> _run(Future<void> Function() action, {String? doneKey}) async {
    setState(() => _busy = true);
    try {
      await action();
      ref.read(refreshTick.notifier).state++;
      if (doneKey != null && mounted) showInfo(context, context.tr(doneKey));
      setState(() => _future = _load());
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.read(userRepo);
    final isMe = widget.userId == currentUserId;
    return Scaffold(
      appBar: AppBar(),
      body: FutureBuilder<UserProfile?>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snap.hasError) return EmptyState(icon: Icons.error_outline, text: errorText(context, snap.error!));
          final u = snap.data;
          if (u == null) return EmptyState(icon: Icons.person_off_outlined, text: context.tr('no_results'));

          return ListView(padding: const EdgeInsets.all(24), children: [
            Center(child: UserAvatar(name: u.fullName, url: u.profileImage, radius: 56, status: u.status)),
            const SizedBox(height: 16),
            Text(u.fullName, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            Text('@${u.username}', textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).hintColor)),
            const SizedBox(height: 6),
            Text(
              statusText(context, u.status, u.lastSeen),
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: u.status == 'offline' ? Theme.of(context).hintColor : statusColor(u.status),
                  fontWeight: FontWeight.w600),
            ),
            if (u.phone != null || u.email != null) ...[
              const SizedBox(height: 14),
              if (u.phone != null)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.phone_outlined),
                  title: Directionality(textDirection: TextDirection.ltr, child: Text(u.phone!, textAlign: context.isArabic ? TextAlign.right : TextAlign.left)),
                ),
              if (u.email != null)
                ListTile(dense: true, leading: const Icon(Icons.mail_outline), title: Text(u.email!)),
            ],
            const SizedBox(height: 28),
            if (!isMe && !u.isBlocked)
              Row(children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: Brand.green),
                    onPressed: () => startCall(context, u, CallType.audio),
                    icon: const Icon(Icons.call),
                    label: Text(context.tr('voice_call')),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => startCall(context, u, CallType.video),
                    icon: const Icon(Icons.videocam),
                    label: Text(context.tr('video_call')),
                  ),
                ),
              ]),
            if (!isMe && !u.isBlocked) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => openDirectChat(context, u.id),
                icon: const Icon(Icons.chat_bubble_outline),
                label: Text(context.tr('send_message')),
              ),
            ],
            const SizedBox(height: 20),
            if (!isMe) ...[
              if (!u.isBlocked) ...[
                if (u.isFriend)
                  _Action(Icons.person_remove_outlined, context.tr('remove_friend'), _busy ? null : () => _run(() => repo.removeFriend(u.id)))
                else if (u.requestStatus == 'pending' && u.requestOutgoing)
                  _Action(Icons.hourglass_top, context.tr('request_sent'), null)
                else if (u.requestStatus == 'pending')
                  _Action(Icons.how_to_reg, context.tr('accept'),
                      _busy ? null : () => _run(() => repo.respondFriendRequest(u.requestId!, true)))
                else
                  _Action(Icons.person_add_alt_1, context.tr('add_friend'),
                      _busy ? null : () => _run(() => repo.sendFriendRequest(u.id), doneKey: 'request_sent')),
                if (u.isContact)
                  _Action(Icons.bookmark_remove_outlined, context.tr('remove_contact'), _busy ? null : () => _run(() => repo.removeContact(u.id)))
                else
                  _Action(Icons.bookmark_add_outlined, context.tr('add_contact'), _busy ? null : () => _run(() => repo.addContact(u.id))),
              ],
              _Action(
                u.isBlocked ? Icons.lock_open : Icons.block,
                context.tr(u.isBlocked ? 'unblock' : 'block'),
                _busy
                    ? null
                    : () async {
                        if (u.isBlocked) return _run(() => repo.unblock(u.id));
                        if (await confirmDialog(context, context.tr('block_confirm', {'name': u.fullName}),
                            confirmLabel: context.tr('block'), danger: true)) {
                          await _run(() => repo.block(u.id));
                        }
                      },
                danger: !u.isBlocked,
              ),
              _Action(Icons.flag_outlined, context.tr('report'), _busy ? null : () => showReportSheet(context, u), danger: true),
            ],
          ]);
        },
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action(this.icon, this.label, this.onTap, {this.danger = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool danger;
  @override
  Widget build(BuildContext context) {
    final color = danger ? Theme.of(context).colorScheme.error : null;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: Icon(icon, color: color),
        title: Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
        onTap: onTap,
      ),
    );
  }
}
