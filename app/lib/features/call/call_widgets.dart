import 'package:flutter/material.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../services/call_manager.dart';

/// Dark gradient background shared by all call screens.
class CallBackground extends StatelessWidget {
  const CallBackground({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF0B1B4D), Color(0xFF0B1020), Color(0xFF06363A)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: child,
      );
}

class PeerHeader extends StatelessWidget {
  const PeerHeader({super.key, required this.peer, required this.status, this.big = true});
  final UserSummary? peer;
  final String status;
  final bool big;
  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Brand.teal.withValues(alpha: 0.6), width: 2)),
        child: UserAvatar(name: peer?.fullName ?? '', url: peer?.profileImage, radius: big ? 64 : 40),
      ),
      const SizedBox(height: 18),
      Text(peer?.fullName ?? '',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white, fontSize: big ? 28 : 22, fontWeight: FontWeight.w800)),
      if ((peer?.username ?? '').isNotEmpty)
        Text('@${peer!.username}', style: const TextStyle(color: Colors.white60)),
      const SizedBox(height: 10),
      Text(status, style: const TextStyle(color: Colors.white70, fontSize: 16)),
    ]);
  }
}

String callStatusText(BuildContext context, CallManager m) {
  switch (m.phase) {
    case CallPhase.outgoingRinging:
      return context.tr(m.callId == null ? 'calling' : 'ringing');
    case CallPhase.incomingRinging:
      return context.tr(m.type == CallType.video ? 'incoming_video' : 'incoming_voice');
    case CallPhase.connecting:
      return context.tr('connecting');
    case CallPhase.reconnecting:
      return context.tr('reconnecting');
    case CallPhase.connected:
      return formatDuration(m.elapsed);
    case CallPhase.ended:
      return context.tr(m.endReasonKey ?? 'call_ended');
    case CallPhase.idle:
      return '';
  }
}
