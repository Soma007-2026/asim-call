import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:livekit_client/livekit_client.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/widgets.dart';
import '../../data/repositories.dart';
import '../../services/call_background.dart';
import '../../services/call_manager.dart';

/// Leave the call screen without ending the call: picture-in-picture on
/// Android when available, otherwise back to the app with the mini call bar.
Future<void> minimizeCall(BuildContext context) async {
  if (await CallBackground.instance.enterPip()) return;
  if (context.mounted && Navigator.of(context).canPop()) Navigator.of(context).pop();
}

/// Small round button for the top of call screens.
class MinimizeCallButton extends StatelessWidget {
  const MinimizeCallButton({super.key});
  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: context.tr('minimize'),
        icon: const Icon(Icons.keyboard_arrow_down, color: Colors.white, size: 30),
        onPressed: () => minimizeCall(context),
      );
}

IconData _outputIcon(MediaDevice d) {
  final s = '${d.deviceId} ${d.label}'.toLowerCase();
  if (s.contains('bluetooth')) return Icons.bluetooth_audio;
  if (s.contains('speaker')) return Icons.volume_up;
  if (s.contains('headset') || s.contains('wired') || s.contains('headphone')) return Icons.headset;
  if (s.contains('earpiece') || s.contains('phone')) return Icons.phone_in_talk;
  return Icons.speaker;
}

String _outputLabel(BuildContext context, MediaDevice d) {
  final s = '${d.deviceId} ${d.label}'.toLowerCase();
  if (s.contains('bluetooth')) return d.label.isNotEmpty && !d.label.toLowerCase().startsWith('bluetooth') ? d.label : context.tr('audio_bluetooth');
  if (s.contains('speaker')) return context.tr('audio_speaker');
  if (s.contains('headset') || s.contains('wired') || s.contains('headphone')) return context.tr('audio_headset');
  if (s.contains('earpiece')) return context.tr('audio_earpiece');
  return d.label.isEmpty ? d.deviceId : d.label;
}

/// Pick where the call audio plays: earpiece, speaker, wired or Bluetooth.
/// Android lists the real devices; iOS only offers speaker on/off here (the
/// system route picker / Control Centre handles Bluetooth).
Future<void> showAudioOutputSheet(
  BuildContext context, {
  required bool speakerOn,
  required Future<void> Function(bool on) setSpeaker,
  Room? room,
}) async {
  var outputs = <MediaDevice>[];
  if (Platform.isAndroid) {
    try {
      outputs = await Hardware.instance.audioOutputs();
    } catch (_) {}
  }
  if (!context.mounted) return;
  final selectedId = Hardware.instance.selectedAudioOutput?.deviceId;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(ctx.tr('audio_output'), style: Theme.of(ctx).textTheme.titleMedium),
        ),
        if (outputs.length > 1)
          for (final d in outputs)
            ListTile(
              leading: Icon(_outputIcon(d)),
              title: Text(_outputLabel(ctx, d)),
              trailing: d.deviceId == selectedId ? const Icon(Icons.check) : null,
              onTap: () async {
                Navigator.pop(ctx);
                try {
                  if (room != null) {
                    await room.setAudioOutputDevice(d);
                  } else {
                    await Hardware.instance.selectAudioOutput(d);
                  }
                } catch (e) {
                  debugPrint('audio output: $e');
                }
              },
            )
        else ...[
          ListTile(
            leading: const Icon(Icons.phone_in_talk),
            title: Text(ctx.tr('audio_earpiece')),
            trailing: !speakerOn ? const Icon(Icons.check) : null,
            onTap: () {
              Navigator.pop(ctx);
              setSpeaker(false);
            },
          ),
          ListTile(
            leading: const Icon(Icons.volume_up),
            title: Text(ctx.tr('audio_speaker')),
            trailing: speakerOn ? const Icon(Icons.check) : null,
            onTap: () {
              Navigator.pop(ctx);
              setSpeaker(true);
            },
          ),
        ],
      ]),
    ),
  );
}

/// 1:1 call: who is in the call.
Future<void> showCallParticipantsSheet(BuildContext context, CallManager m) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(ctx.tr('participants_count', {'n': 2, 'max': 10}), style: Theme.of(ctx).textTheme.titleMedium),
        ListTile(
          leading: UserAvatar(name: ctx.tr('you'), radius: 20),
          title: Text(ctx.tr('you')),
          trailing: Icon(m.micEnabled ? Icons.mic : Icons.mic_off),
        ),
        if (m.peer != null)
          ListTile(
            leading: UserAvatar(name: m.peer!.fullName, url: m.peer!.profileImage, radius: 20),
            title: Text(m.peer!.fullName),
            trailing: Icon(m.remoteMicMuted ? Icons.mic_off : Icons.mic),
          ),
        ListTile(
          leading: const Icon(Icons.person_add_alt_1),
          title: Text(ctx.tr('add_participants')),
          enabled: m.phase == CallPhase.connected,
          onTap: () {
            Navigator.pop(ctx);
            showAddToCallSheet(context);
          },
        ),
      ]),
    ),
  );
}

/// Turn the 1:1 call into a group call (max 10 people) and invite friends.
Future<void> showAddToCallSheet(BuildContext context) async {
  final m = CallManager.instance;
  if (m.phase != CallPhase.connected) return;
  final picked = await showModalBottomSheet<List<String>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _AddPeopleSheet(excludeId: m.peer?.id),
  );
  if (picked == null || picked.isEmpty || !context.mounted) return;
  try {
    await m.addParticipants(picked, name: context.tr('group_call_with', {'name': m.peer?.fullName ?? ''}));
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

class _AddPeopleSheet extends ConsumerStatefulWidget {
  const _AddPeopleSheet({this.excludeId});
  final String? excludeId;
  @override
  ConsumerState<_AddPeopleSheet> createState() => _AddPeopleSheetState();
}

class _AddPeopleSheetState extends ConsumerState<_AddPeopleSheet> {
  final _sel = <String>{};
  static const _maxInvitees = 8; // me + the other person + 8 = 10

  @override
  Widget build(BuildContext context) {
    final friends = ref.watch(friendsProvider);
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.7,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            Expanded(
              child: Text('${context.tr('add_participants')} (${_sel.length}/$_maxInvitees)',
                  style: Theme.of(context).textTheme.titleMedium),
            ),
            FilledButton(
              onPressed: _sel.isEmpty ? null : () => Navigator.pop(context, _sel.toList()),
              child: Text(context.tr('add')),
            ),
          ]),
        ),
        Expanded(
          child: friends.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => EmptyState(icon: Icons.wifi_off, text: errorText(context, e)),
            data: (list) {
              final l = list.where((u) => u.id != widget.excludeId).toList();
              if (l.isEmpty) return EmptyState(icon: Icons.people_outline, text: context.tr('no_friends'));
              return ListView(children: [
                for (final u in l)
                  CheckboxListTile(
                    value: _sel.contains(u.id),
                    onChanged: (v) => setState(() {
                      if (v == true && _sel.length < _maxInvitees) {
                        _sel.add(u.id);
                      } else {
                        _sel.remove(u.id);
                      }
                    }),
                    secondary: UserAvatar(name: u.fullName, url: u.profileImage, status: u.status),
                    title: Text(u.fullName),
                    subtitle: Text('@${u.username}'),
                  ),
              ]);
            },
          ),
        ),
      ]),
    );
  }
}
