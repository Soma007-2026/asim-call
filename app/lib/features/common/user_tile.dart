import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../services/call_manager.dart';

Future<void> startCall(BuildContext context, UserSummary user, CallType type) async {
  try {
    await CallManager.instance.startCall(user, type);
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

class UserTile extends StatelessWidget {
  const UserTile({super.key, required this.user, this.showCallButtons = true, this.trailing, this.subtitle});
  final UserSummary user;
  final bool showCallButtons;
  final Widget? trailing;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: () => context.push('/user/${user.id}'),
      leading: UserAvatar(name: user.fullName, url: user.profileImage, status: user.status),
      title: Text(user.fullName, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: subtitle != null
          ? Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis)
          : Text.rich(
              TextSpan(children: [
                TextSpan(text: '@${user.username} · '),
                TextSpan(
                  text: statusText(context, user.status, user.lastSeen),
                  style: TextStyle(color: user.status == 'offline' ? null : statusColor(user.status)),
                ),
              ]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
      trailing: trailing ??
          (showCallButtons
              ? Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                    tooltip: context.tr('voice_call'),
                    icon: const Icon(Icons.call, color: Brand.green),
                    onPressed: () => startCall(context, user, CallType.audio),
                  ),
                  IconButton(
                    tooltip: context.tr('video_call'),
                    icon: const Icon(Icons.videocam, color: Brand.blue),
                    onPressed: () => startCall(context, user, CallType.video),
                  ),
                ])
              : null),
    );
  }
}

/// Bottom sheet to pick someone from the friends list (used by the
/// "Voice call" / "Video call" quick actions on Home).
Future<UserSummary?> pickPerson(BuildContext context, List<UserSummary> people) {
  return showModalBottomSheet<UserSummary>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      builder: (ctx, scroll) => Column(children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(ctx.tr('choose_person'), style: Theme.of(ctx).textTheme.titleMedium),
        ),
        Expanded(
          child: people.isEmpty
              ? EmptyState(icon: Icons.group_outlined, text: ctx.tr('no_friends'))
              : ListView.builder(
                  controller: scroll,
                  itemCount: people.length,
                  itemBuilder: (_, i) => ListTile(
                    leading: UserAvatar(name: people[i].fullName, url: people[i].profileImage, online: people[i].online),
                    title: Text(people[i].fullName),
                    subtitle: Text('@${people[i].username}'),
                    onTap: () => Navigator.pop(ctx, people[i]),
                  ),
                ),
        ),
      ]),
    ),
  );
}

/// "Online", "Busy", "In a call", "Last seen today 14:05" or "Offline".
String statusText(BuildContext context, String status, [DateTime? lastSeen]) {
  switch (status) {
    case 'online':
      return context.tr('status_online');
    case 'busy':
      return context.tr('status_busy');
    case 'in_call':
      return context.tr('status_in_call');
  }
  if (lastSeen == null) return context.tr('status_offline');
  return context.tr('last_seen', {'time': formatLastSeen(context, lastSeen)});
}

String formatLastSeen(BuildContext context, DateTime t) {
  final now = DateTime.now();
  final locale = Localizations.localeOf(context).languageCode;
  final time = DateFormat.Hm(locale).format(t);
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(t.year, t.month, t.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return context.tr('today_at', {'time': time});
  if (diff == 1) return context.tr('yesterday_at', {'time': time});
  return '${DateFormat.yMMMd(locale).format(t)} $time';
}
