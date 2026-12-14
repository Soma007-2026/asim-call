import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart';

import '../../core/l10n.dart';
import '../../core/router.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/call_background.dart';
import '../../services/call_manager.dart';
import '../../services/group_call_manager.dart';

const _callRoutes = {'/call', '/call/incoming', '/group/call'};

/// Wraps every route (from MaterialApp.builder):
///  * picture-in-picture (Android): only the call video / avatar is drawn;
///  * otherwise, while a call is running and its screen is not on top, a
///    green bar above the developer credit leads back to the call.
class CallOverlay extends StatefulWidget {
  const CallOverlay({super.key, required this.child});
  final Widget child;
  @override
  State<CallOverlay> createState() => _CallOverlayState();
}

class _CallOverlayState extends State<CallOverlay> {
  late final Listenable _all = Listenable.merge([
    CallManager.instance,
    GroupCallManager.instance,
    CallBackground.instance.inPip,
    appRouter.routerDelegate,
  ]);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _all,
      builder: (context, _) {
        final one = CallManager.instance;
        final group = GroupCallManager.instance;
        final oneOn = one.isActive;
        final groupOn = group.isActive;

        if (CallBackground.instance.inPip.value && (oneOn || groupOn)) {
          return _PipView(one: oneOn ? one : null, group: groupOn ? group : null);
        }

        String path;
        try {
          path = appRouter.routerDelegate.currentConfiguration.uri.path;
        } catch (_) {
          path = '';
        }
        final showBar = (oneOn || groupOn) && !_callRoutes.contains(path) && one.phase != CallPhase.incomingRinging;
        if (!showBar) return widget.child;

        final String title;
        final String status;
        if (oneOn) {
          title = one.peer?.fullName ?? '';
          status = switch (one.phase) {
            CallPhase.outgoingRinging => context.tr('ringing'),
            CallPhase.connecting => context.tr('connecting'),
            CallPhase.reconnecting => context.tr('reconnecting'),
            _ => formatDuration(one.elapsed),
          };
        } else {
          title = group.info?.name ?? '';
          status = group.phase == GroupPhase.connected ? formatDuration(group.elapsed) : context.tr('connecting');
        }
        final micOn = oneOn ? one.micEnabled : group.micEnabled;

        return Column(children: [
          Expanded(child: widget.child),
          Material(
            color: Brand.green,
            child: InkWell(
              onTap: () => appRouter.push(oneOn ? '/call' : '/group/call'),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(children: [
                  Icon(oneOn ? Icons.call : Icons.groups, color: Colors.white),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '$title · $status',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: Icon(micOn ? Icons.mic : Icons.mic_off, color: Colors.white),
                    onPressed: oneOn ? one.toggleMic : group.toggleMic,
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.call_end, color: Colors.white),
                    style: IconButton.styleFrom(backgroundColor: Brand.red),
                    onPressed: () => oneOn ? one.hangup() : group.leave(),
                  ),
                ]),
              ),
            ),
          ),
        ]);
      },
    );
  }
}

/// What the small PiP window shows.
class _PipView extends StatelessWidget {
  const _PipView({this.one, this.group});
  final CallManager? one;
  final GroupCallManager? group;

  @override
  Widget build(BuildContext context) {
    VideoTrack? video;
    String name;
    String? avatar;
    String status;
    if (one != null) {
      video = one!.remoteVideo ?? one!.localVideo;
      name = one!.peer?.fullName ?? '';
      avatar = one!.peer?.profileImage;
      status = one!.phase == CallPhase.connected ? formatDuration(one!.elapsed) : context.tr('connecting');
    } else {
      final g = group!;
      final tiles = g.tiles;
      final withVideo = tiles.where((t) => t.video != null && !t.isLocal).firstOrNull ?? tiles.where((t) => t.video != null).firstOrNull;
      video = withVideo?.video;
      name = g.info?.name ?? '';
      status = formatDuration(g.elapsed);
    }
    return Material(
      color: Colors.black,
      child: video != null
          ? VideoTrackRenderer(video, fit: VideoViewFit.cover)
          : Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF0B1B4D), Color(0xFF06363A)],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
              child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (one != null) UserAvatar(name: name, url: avatar, radius: 28) else const Icon(Icons.groups, color: Colors.white, size: 40),
                  const SizedBox(height: 6),
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  Text(status, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                ]),
              ),
            ),
    );
  }
}
