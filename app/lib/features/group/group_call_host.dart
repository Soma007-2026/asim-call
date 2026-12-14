import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../services/group_call_manager.dart';
import '../call/call_tools.dart';
import '../call/call_widgets.dart';
import 'group_call_screen.dart';
import 'group_sheets.dart';
import 'group_video_call_screen.dart';

/// Route `/group/call`: voice layout or video grid, shared top bar and
/// controls, admin menu, notices, and auto-close at the end.
class GroupCallHost extends ConsumerStatefulWidget {
  const GroupCallHost({super.key});
  @override
  ConsumerState<GroupCallHost> createState() => _GroupCallHostState();
}

class _GroupCallHostState extends ConsumerState<GroupCallHost> {
  StreamSubscription<String>? _notices;

  @override
  void initState() {
    super.initState();
    _notices = GroupCallManager.instance.notices.stream.listen((key) {
      if (mounted) showInfo(context, context.tr(key));
    });
  }

  @override
  void dispose() {
    _notices?.cancel();
    super.dispose();
  }

  Future<void> _leave(GroupCallManager g) async {
    if (g.amAdmin) {
      final choice = await showModalBottomSheet<String>(
        context: context,
        builder: (ctx) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              leading: const Icon(Icons.logout),
              title: Text(ctx.tr('leave')),
              subtitle: Text(ctx.tr('leave_confirm')),
              onTap: () => Navigator.pop(ctx, 'leave'),
            ),
            ListTile(
              leading: const Icon(Icons.call_end, color: Brand.red),
              title: Text(ctx.tr('end_for_all'), style: const TextStyle(color: Brand.red)),
              onTap: () => Navigator.pop(ctx, 'end'),
            ),
          ]),
        ),
      );
      if (choice == 'leave') await g.leave();
      if (choice == 'end' && mounted && await confirmDialog(context, context.tr('end_for_all_confirm'), danger: true)) {
        try {
          await g.endForAll();
        } catch (e) {
          if (mounted) showError(context, e);
        }
      }
    } else {
      if (await confirmDialog(context, context.tr('leave_confirm'), confirmLabel: context.tr('leave'))) await g.leave();
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = ref.watch(groupCallProvider);
    ref.listen(groupCallProvider, (_, next) {
      if (next.phase == GroupPhase.idle && context.mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    });
    if (g.phase == GroupPhase.idle) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted && Navigator.of(context).canPop()) Navigator.of(context).pop();
      });
      return const Scaffold(backgroundColor: Colors.black);
    }
    final ended = g.phase == GroupPhase.ended;
    final tiles = g.tiles;
    final anyVideo = tiles.any((t) => t.video != null) || g.info?.type == CallType.video;
    final status = switch (g.phase) {
      GroupPhase.connecting => context.tr('connecting'),
      GroupPhase.reconnecting => context.tr('reconnecting'),
      GroupPhase.ended => context.tr(g.endReasonKey ?? 'call_ended'),
      _ => formatDuration(g.elapsed),
    };

    return PopScope(
      canPop: true, // back = minimise; leave only through the red button
      child: Scaffold(
        backgroundColor: Colors.black,
        body: CallBackground(
          child: SafeArea(
            child: Column(children: [
              // ------------------------------------------- top bar
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 8, 8),
                child: Row(children: [
                  const MinimizeCallButton(),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(g.info?.name ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
                      Text('$status · ${context.tr('participants_count', {'n': tiles.length, 'max': 10})}',
                          style: const TextStyle(color: Colors.white70)),
                    ]),
                  ),
                  IconButton(
                    tooltip: context.tr('participants'),
                    icon: Badge(label: Text('${tiles.length}'), child: const Icon(Icons.people, color: Colors.white)),
                    onPressed: ended ? null : () => showParticipantsSheet(context, g),
                  ),
                  IconButton(
                    tooltip: context.tr('audio_output'),
                    icon: const Icon(Icons.speaker_group_outlined, color: Colors.white),
                    onPressed: ended
                        ? null
                        : () => showAudioOutputSheet(context, speakerOn: g.speakerOn, setSpeaker: g.setSpeaker, room: g.room),
                  ),
                  IconButton(
                    tooltip: context.tr('invite_link'),
                    icon: const Icon(Icons.person_add_alt_1, color: Colors.white),
                    onPressed: ended ? null : () => showInviteSheet(context, g),
                  ),
                ]),
              ),
              // ------------------------------------------- body
              Expanded(
                child: ended
                    ? Center(
                        child: Text(status,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
                      )
                    : g.phase == GroupPhase.connecting
                        ? const Center(child: CircularProgressIndicator(color: Colors.white))
                        : anyVideo
                            ? GroupVideoCallScreen(tiles: tiles)
                            : GroupCallScreen(tiles: tiles),
              ),
              // ------------------------------------------- controls
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 20),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                  CallControl(
                    icon: g.micEnabled ? Icons.mic : Icons.mic_off,
                    label: context.tr(g.micEnabled ? 'mute' : 'unmute'),
                    active: !g.micEnabled,
                    size: 54,
                    onTap: ended ? null : g.toggleMic,
                  ),
                  CallControl(
                    icon: g.cameraEnabled ? Icons.videocam : Icons.videocam_off,
                    label: context.tr('camera'),
                    active: g.cameraEnabled,
                    size: 54,
                    onTap: ended ? null : g.toggleCamera,
                  ),
                  CallControl(
                    icon: Icons.cameraswitch,
                    label: context.tr('flip'),
                    size: 54,
                    onTap: ended || !g.cameraEnabled ? null : g.flipCamera,
                  ),
                  CallControl(
                    icon: g.speakerOn ? Icons.volume_up : Icons.hearing,
                    label: context.tr('speaker'),
                    active: g.speakerOn,
                    size: 54,
                    onTap: ended ? null : g.toggleSpeaker,
                  ),
                  CallControl(
                    icon: Icons.call_end,
                    label: context.tr('leave'),
                    color: Brand.red,
                    size: 54,
                    onTap: ended ? null : () => _leave(g),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
