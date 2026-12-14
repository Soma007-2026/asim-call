import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:livekit_client/livekit_client.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/call_manager.dart';
import 'call_tools.dart';
import 'call_widgets.dart';

class VideoCallScreen extends ConsumerStatefulWidget {
  const VideoCallScreen({super.key});
  @override
  ConsumerState<VideoCallScreen> createState() => _VideoCallScreenState();
}

class _VideoCallScreenState extends ConsumerState<VideoCallScreen> {
  bool _controlsVisible = true;
  bool _swap = false; // tap the small preview to swap views

  @override
  Widget build(BuildContext context) {
    final m = ref.watch(callManagerProvider);
    final ended = m.phase == CallPhase.ended;
    final remote = m.remoteVideo;
    final local = m.localVideo;
    final big = _swap ? local : remote;
    final small = _swap ? remote : local;

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _controlsVisible = !_controlsVisible),
        child: Stack(children: [
          // ------------------------------------------------ main view
          Positioned.fill(
            child: big != null
                ? VideoTrackRenderer(big, fit: VideoViewFit.cover, mirrorMode: _swap ? VideoViewMirrorMode.mirror : VideoViewMirrorMode.off)
                : CallBackground(
                    child: Center(child: PeerHeader(peer: m.peer, status: callStatusText(context, m))),
                  ),
          ),
          if (big == null)
            const PositionedDirectional(
              top: 0,
              start: 0,
              child: SafeArea(child: Padding(padding: EdgeInsets.all(8), child: MinimizeCallButton())),
            ),
          // ------------------------------------------------ top bar
          if (big != null)
            PositionedDirectional(
              top: 0,
              start: 0,
              end: 0,
              child: SafeArea(
                child: AnimatedOpacity(
                  opacity: _controlsVisible ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(children: [
                      const MinimizeCallButton(),
                      UserAvatar(name: m.peer?.fullName ?? '', url: m.peer?.profileImage, radius: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(m.peer?.fullName ?? '',
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
                          Text(callStatusText(context, m), style: const TextStyle(color: Colors.white70)),
                        ]),
                      ),
                      if (m.remoteMicMuted) const Icon(Icons.mic_off, color: Colors.white70),
                      PopupMenuButton<String>(
                        icon: const Icon(Icons.more_vert, color: Colors.white),
                        onSelected: (v) {
                          switch (v) {
                            case 'audio':
                              showAudioOutputSheet(context, speakerOn: m.speakerOn, setSpeaker: m.setSpeaker, room: m.room);
                            case 'add':
                              showAddToCallSheet(context);
                            case 'people':
                              showCallParticipantsSheet(context, m);
                          }
                        },
                        itemBuilder: (ctx) => [
                          PopupMenuItem(value: 'audio', child: Text(ctx.tr('audio_output'))),
                          PopupMenuItem(value: 'add', enabled: m.phase == CallPhase.connected, child: Text(ctx.tr('add_participants'))),
                          PopupMenuItem(value: 'people', child: Text(ctx.tr('participants'))),
                        ],
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          // ------------------------------------------------ self preview
          PositionedDirectional(
            top: 90,
            end: 16,
            child: SafeArea(
              child: GestureDetector(
                onTap: () => setState(() => _swap = !_swap),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    width: 110,
                    height: 160,
                    color: const Color(0xFF1B2238),
                    child: small != null
                        ? VideoTrackRenderer(small,
                            fit: VideoViewFit.cover,
                            mirrorMode: !_swap && m.frontCamera ? VideoViewMirrorMode.mirror : VideoViewMirrorMode.off)
                        : Center(
                            child: Icon(_swap ? Icons.person : Icons.videocam_off, color: Colors.white54, size: 36),
                          ),
                  ),
                ),
              ),
            ),
          ),
          if (m.phase == CallPhase.reconnecting)
            const Center(child: CircularProgressIndicator(color: Colors.white)),
          // ------------------------------------------------ controls
          PositionedDirectional(
            start: 0,
            end: 0,
            bottom: 0,
            child: AnimatedSlide(
              offset: _controlsVisible ? Offset.zero : const Offset(0, 1.2),
              duration: const Duration(milliseconds: 220),
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 20, 12, 28),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Colors.transparent, Colors.black.withValues(alpha: 0.75)],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                  CallControl(
                    icon: m.micEnabled ? Icons.mic : Icons.mic_off,
                    label: context.tr(m.micEnabled ? 'mute' : 'unmute'),
                    active: !m.micEnabled,
                    size: 56,
                    onTap: ended ? null : m.toggleMic,
                  ),
                  CallControl(
                    icon: m.cameraEnabled ? Icons.videocam : Icons.videocam_off,
                    label: context.tr(m.cameraEnabled ? 'camera_off' : 'camera'),
                    active: !m.cameraEnabled,
                    size: 56,
                    onTap: ended ? null : m.toggleCamera,
                  ),
                  CallControl(
                    icon: Icons.cameraswitch,
                    label: context.tr('flip'),
                    size: 56,
                    onTap: ended || !m.cameraEnabled ? null : m.flipCamera,
                  ),
                  CallControl(
                    icon: m.speakerOn ? Icons.volume_up : Icons.hearing,
                    label: context.tr('speaker'),
                    active: m.speakerOn,
                    size: 56,
                    onTap: ended ? null : m.toggleSpeaker,
                  ),
                  CallControl(
                    icon: Icons.call_end,
                    label: context.tr('end'),
                    color: Brand.red,
                    size: 56,
                    onTap: ended ? null : () => m.hangup(),
                  ),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
