import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../services/call_manager.dart';
import 'call_widgets.dart';

class OutgoingCallScreen extends ConsumerWidget {
  const OutgoingCallScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(callManagerProvider);
    final ended = m.phase == CallPhase.ended;
    return Scaffold(
      body: CallBackground(
        child: SafeArea(
          child: Column(children: [
            const SizedBox(height: 64),
            PeerHeader(peer: m.peer, status: callStatusText(context, m)),
            const SizedBox(height: 24),
            if (!ended) const _Pulse(),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.only(bottom: 48),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                CallControl(
                  icon: m.micEnabled ? Icons.mic : Icons.mic_off,
                  label: context.tr(m.micEnabled ? 'mute' : 'unmute'),
                  active: !m.micEnabled,
                  onTap: ended ? null : m.toggleMic,
                ),
                CallControl(
                  icon: Icons.call_end,
                  label: context.tr('end'),
                  color: Brand.red,
                  size: 72,
                  onTap: ended ? null : () => m.hangup(reasonKey: 'call_cancelled'),
                ),
                CallControl(
                  icon: m.type == CallType.video ? Icons.cameraswitch : Icons.volume_up,
                  label: context.tr(m.type == CallType.video ? 'flip' : 'speaker'),
                  active: m.type != CallType.video && m.speakerOn,
                  onTap: ended ? null : (m.type == CallType.video ? m.flipCamera : m.toggleSpeaker),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Pulse extends StatefulWidget {
  const _Pulse();
  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (i) {
            final t = ((_c.value + i / 3) % 1.0);
            return Container(
              margin: const EdgeInsets.symmetric(horizontal: 5),
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: Brand.teal.withValues(alpha: 0.25 + 0.75 * (1 - t)), shape: BoxShape.circle),
            );
          }),
        ),
      );
}
