import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/call_manager.dart';
import 'call_tools.dart';
import 'call_widgets.dart';

class VoiceCallScreen extends ConsumerWidget {
  const VoiceCallScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(callManagerProvider);
    final ended = m.phase == CallPhase.ended;
    return Scaffold(
      body: CallBackground(
        child: SafeArea(
          child: Column(children: [
            Align(alignment: AlignmentDirectional.centerStart, child: const MinimizeCallButton()),
            const SizedBox(height: 16),
            PeerHeader(peer: m.peer, status: callStatusText(context, m)),
            if (m.remoteMicMuted && m.phase == CallPhase.connected)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Icon(Icons.mic_off, color: Colors.white54),
              ),
            if (m.phase == CallPhase.reconnecting)
              const Padding(padding: EdgeInsets.only(top: 16), child: CircularProgressIndicator(color: Colors.white)),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                CallControl(
                  icon: m.micEnabled ? Icons.mic : Icons.mic_off,
                  label: context.tr(m.micEnabled ? 'mute' : 'unmute'),
                  active: !m.micEnabled,
                  onTap: ended ? null : m.toggleMic,
                ),
                CallControl(
                  icon: m.speakerOn ? Icons.volume_up : Icons.volume_down,
                  label: context.tr('speaker'),
                  active: m.speakerOn,
                  onTap: ended ? null : m.toggleSpeaker,
                ),
                CallControl(
                  icon: Icons.videocam_outlined,
                  label: context.tr('camera'),
                  active: m.cameraEnabled,
                  onTap: ended ? null : m.toggleCamera,
                ),
              ]),
            ),
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                CallControl(
                  icon: Icons.speaker_group_outlined,
                  label: context.tr('audio_output'),
                  onTap: ended ? null : () => showAudioOutputSheet(context, speakerOn: m.speakerOn, setSpeaker: m.setSpeaker, room: m.room),
                ),
                CallControl(
                  icon: Icons.person_add_alt_1,
                  label: context.tr('add_participants'),
                  onTap: m.phase == CallPhase.connected ? () => showAddToCallSheet(context) : null,
                ),
                CallControl(
                  icon: Icons.people_outline,
                  label: context.tr('participants'),
                  onTap: ended ? null : () => showCallParticipantsSheet(context, m),
                ),
              ]),
            ),
            const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsets.only(bottom: 32),
              child: CallControl(
                icon: Icons.call_end,
                label: context.tr('end'),
                color: Brand.red,
                size: 72,
                onTap: ended ? null : () => m.hangup(),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
