import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../services/call_manager.dart';
import 'call_widgets.dart';

class IncomingCallScreen extends ConsumerWidget {
  const IncomingCallScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(callManagerProvider);
    ref.listen(callManagerProvider, (_, next) {
      if (next.phase == CallPhase.idle) popWhenIdle(context, next);
    });
    final ringing = m.phase == CallPhase.incomingRinging;

    return PopScope(
      canPop: false,
      child: Scaffold(
        body: CallBackground(
          child: SafeArea(
            child: Column(children: [
              const SizedBox(height: 48),
              Icon(m.type == CallType.video ? Icons.videocam : Icons.call, color: Brand.teal, size: 30),
              const SizedBox(height: 32),
              PeerHeader(peer: m.peer, status: callStatusText(context, m)),
              const Spacer(),
              if (ringing)
                Padding(
                  padding: const EdgeInsets.fromLTRB(40, 0, 40, 48),
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    CallControl(
                      icon: Icons.call_end,
                      label: context.tr('reject'),
                      color: Brand.red,
                      size: 72,
                      onTap: () => m.reject(),
                    ),
                    CallControl(
                      icon: m.type == CallType.video ? Icons.videocam : Icons.call,
                      label: context.tr('accept'),
                      color: Brand.green,
                      size: 72,
                      onTap: () async {
                        try {
                          final accept = m.accept();
                          context.pushReplacement('/call');
                          await accept;
                        } catch (e) {
                          if (context.mounted) showError(context, e);
                        }
                      },
                    ),
                  ]),
                )
              else
                const Padding(padding: EdgeInsets.only(bottom: 64), child: CircularProgressIndicator(color: Colors.white)),
            ]),
          ),
        ),
      ),
    );
  }
}
