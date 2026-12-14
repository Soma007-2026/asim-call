import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../services/call_manager.dart';
import 'outgoing_call_screen.dart';
import 'video_call_screen.dart';
import 'voice_call_screen.dart';

/// Route `/call`: shows the right screen for the current phase and closes
/// itself when the call is over.
class CallHost extends ConsumerStatefulWidget {
  const CallHost({super.key});
  @override
  ConsumerState<CallHost> createState() => _CallHostState();
}

class _CallHostState extends ConsumerState<CallHost> {
  @override
  Widget build(BuildContext context) {
    final m = ref.watch(callManagerProvider);
    ref.listen(callManagerProvider, (_, next) {
      if (next.phase == CallPhase.idle) popWhenIdle(context, next);
    });
    if (m.phase == CallPhase.idle) {
      WidgetsBinding.instance.addPostFrameCallback((_) => popWhenIdle(context, m));
      return const Scaffold(backgroundColor: Colors.black);
    }

    final Widget screen;
    if (m.phase == CallPhase.outgoingRinging || (m.phase == CallPhase.connecting && m.outgoing && m.connectedAt == null)) {
      screen = const OutgoingCallScreen();
    } else if (m.type == CallType.video || m.cameraEnabled || m.remoteVideo != null) {
      // a voice call becomes a video call as soon as either side turns the camera on
      screen = const VideoCallScreen();
    } else {
      screen = const VoiceCallScreen();
    }
    return PopScope(
      canPop: true, // back = minimise; the call goes on (mini bar / PiP)
      child: AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: screen),
    );
  }
}
