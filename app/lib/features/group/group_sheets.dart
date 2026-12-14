import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:share_plus/share_plus.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../../services/group_call_manager.dart';

/// Participants list with admin actions (mute / remove).
Future<void> showParticipantsSheet(BuildContext context, GroupCallManager g) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => ListenableBuilder(
      listenable: g,
      builder: (ctx, _) {
        final tiles = g.tiles;
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          builder: (ctx, scroll) => ListView(controller: scroll, children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
              child: Text(ctx.tr('participants_count', {'n': tiles.length, 'max': 10}),
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
            for (final t in tiles)
              ListTile(
                leading: UserAvatar(name: t.name, url: t.avatar),
                title: Text(t.isLocal ? '${t.name} (${ctx.tr('you')})' : t.name),
                subtitle: t.isAdmin ? Text(ctx.tr('admin'), style: const TextStyle(color: Colors.amber)) : null,
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(t.micOn ? Icons.mic : Icons.mic_off, color: t.micOn ? Brand.green : Brand.red),
                  const SizedBox(width: 6),
                  Icon(t.cameraOn ? Icons.videocam : Icons.videocam_off, color: Theme.of(ctx).hintColor),
                  if (g.amAdmin && !t.isLocal)
                    PopupMenuButton<String>(
                      onSelected: (v) async {
                        try {
                          if (v == 'mute') await g.muteParticipant(t.userId);
                          if (v == 'remove' &&
                              await confirmDialog(ctx, ctx.tr('remove_confirm', {'name': t.name}), danger: true)) {
                            await g.removeParticipant(t.userId);
                          }
                        } catch (e) {
                          if (ctx.mounted) showError(ctx, e);
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(value: 'mute', enabled: t.micOn, child: Text(ctx.tr('mute_participant'))),
                        PopupMenuItem(value: 'remove', child: Text(ctx.tr('remove_participant'))),
                      ],
                    ),
                ]),
              ),
          ]),
        );
      },
    ),
  );
}

/// Invite link: copy / share / regenerate (admin), and invite friends.
Future<void> showInviteSheet(BuildContext context, GroupCallManager g) async {
  final room = g.info;
  if (room == null) return;
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _InviteSheet(room: room, isAdmin: g.amAdmin),
  );
}

class _InviteSheet extends StatefulWidget {
  const _InviteSheet({required this.room, required this.isAdmin});
  final RoomInfo room;
  final bool isAdmin;
  @override
  State<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends State<_InviteSheet> {
  final _repo = RoomRepository();
  RoomInvite? _invite;
  List<UserSummary> _friends = [];
  final _picked = <String>{};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final inv = await _repo.currentInvite(widget.room.id);
      final friends = await UserRepository().friends();
      if (mounted) {
        setState(() {
          _invite = inv;
          _friends = friends;
        });
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  String get _link => _invite == null ? '' : RoomRepository.inviteLink(_invite!);

  String _message(BuildContext context) =>
      context.tr('invite_message', {'name': widget.room.name, 'code': widget.room.code, 'link': _link});

  @override
  Widget build(BuildContext context) {
    final inv = _invite;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
            Text(context.tr('invite_link'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            if (inv == null)
              const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
            else ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${context.tr('room_code')}: ${inv.code}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                    const SizedBox(height: 6),
                    SelectableText(_link, style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12.5)),
                    const SizedBox(height: 6),
                    Text(
                      context.tr('link_expires', {
                        'time': DateFormat.MMMd(context.isArabic ? 'ar' : 'en').add_jm().format(inv.expiresAt),
                      }),
                      style: const TextStyle(fontSize: 12, color: Brand.teal),
                    ),
                  ]),
                ),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.copy),
                    label: Text(context.tr('copy_link')),
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: _link));
                      if (context.mounted) showInfo(context, context.tr('link_copied'));
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.share),
                    label: Text(context.tr('share_link')),
                    onPressed: () => Share.share(_message(context), subject: 'Asim Call'),
                  ),
                ),
              ]),
              if (widget.isAdmin)
                TextButton.icon(
                  icon: const Icon(Icons.refresh),
                  label: Text(context.tr('new_link')),
                  onPressed: () async {
                    try {
                      final i = await _repo.resetInvite(widget.room.id);
                      setState(() => _invite = i);
                    } catch (e) {
                      if (context.mounted) showError(context, e);
                    }
                  },
                ),
            ],
            const Divider(height: 28),
            Text(context.tr('invite_more'), style: const TextStyle(fontWeight: FontWeight.w700)),
            for (final f in _friends)
              CheckboxListTile(
                value: _picked.contains(f.id),
                onChanged: (v) => setState(() => v == true ? _picked.add(f.id) : _picked.remove(f.id)),
                secondary: UserAvatar(name: f.fullName, url: f.profileImage, online: f.online),
                title: Text(f.fullName),
              ),
            if (_friends.isNotEmpty)
              FilledButton(
                onPressed: _picked.isEmpty || _busy
                    ? null
                    : () async {
                        setState(() => _busy = true);
                        try {
                          await _repo.invite(widget.room.id, _picked.toList());
                          if (context.mounted) Navigator.pop(context);
                        } catch (e) {
                          if (context.mounted) showError(context, e);
                        } finally {
                          if (mounted) setState(() => _busy = false);
                        }
                      },
                child: Text(context.tr('invite_more')),
              ),
          ]),
        ),
      ),
    );
  }
}
