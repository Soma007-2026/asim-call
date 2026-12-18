import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../services/group_invite_manager.dart';
import '../call/call_widgets.dart';

/// Ringing screen for an invitation to a group call: who invited you, the
/// room's name, the call type and how many people are already in it.
class IncomingGroupCallScreen extends ConsumerStatefulWidget {
  const IncomingGroupCallScreen({super.key});
  @override
  ConsumerState<IncomingGroupCallScreen> createState() => _IncomingGroupCallScreenState();
}

class _IncomingGroupCallScreenState extends ConsumerState<IncomingGroupCallScreen> {
  bool _joining = false;

  @override
  Widget build(BuildContext context) {
    final mgr = ref.watch(groupInviteProvider);
    final inv = mgr.current;
    ref.listen(groupInviteProvider, (_, next) {
      // declined, timed out or answered on the native UI
      if (next.current == null && !_joining && Navigator.of(context).canPop()) Navigator.of(context).pop();
    });
    if (inv == null) return const Scaffold(body: CallBackground(child: SizedBox.expand()));

    final video = inv.type == CallType.video;
    final count = inv.participants;
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: CallBackground(
          child: SafeArea(
            child: Column(children: [
              const SizedBox(height: 48),
              Icon(video ? Icons.videocam : Icons.groups, color: Brand.teal, size: 30),
              const SizedBox(height: 8),
              Text(
                context.tr(video ? 'incoming_group_video' : 'incoming_group_voice'),
                style: const TextStyle(color: Colors.white70, fontSize: 16),
              ),
              const SizedBox(height: 32),
              Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Brand.teal.withValues(alpha: 0.6), width: 2),
                ),
                child: UserAvatar(name: inv.roomName, radius: 64),
              ),
              const SizedBox(height: 18),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  inv.roomName,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(height: 8),
              if (inv.inviterName.isNotEmpty)
                Text(context.tr('group_invited_by', {'name': inv.inviterName}),
                    style: const TextStyle(color: Colors.white70, fontSize: 16)),
              if (count != null) ...[
                const SizedBox(height: 6),
                Text(context.tr('participants_count', {'n': count, 'max': 10}),
                    style: const TextStyle(color: Colors.white60)),
              ],
              const Spacer(),
              Padding(
                padding: const EdgeInsets.fromLTRB(40, 0, 40, 48),
                child: _joining
                    ? const Center(child: CircularProgressIndicator(color: Colors.white))
                    : Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        CallControl(
                          icon: Icons.call_end,
                          label: context.tr('reject'),
                          color: Brand.red,
                          size: 72,
                          onTap: () => mgr.decline(),
                        ),
                        CallControl(
                          icon: video ? Icons.videocam : Icons.call,
                          label: context.tr('join'),
                          color: Brand.green,
                          size: 72,
                          onTap: () async {
                            setState(() => _joining = true);
                            try {
                              await mgr.accept();
                            } catch (e) {
                              if (!context.mounted) return;
                              showError(context, e);
                              if (Navigator.of(context).canPop()) Navigator.of(context).pop();
                            }
                          },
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
