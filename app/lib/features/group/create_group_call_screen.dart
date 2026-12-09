import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/env.dart';
import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../../services/group_call_manager.dart';
import '../auth/auth_widgets.dart' show BusyButton;

class CreateGroupCallScreen extends ConsumerStatefulWidget {
  const CreateGroupCallScreen({super.key});
  @override
  ConsumerState<CreateGroupCallScreen> createState() => _CreateGroupCallScreenState();
}

class _CreateGroupCallScreenState extends ConsumerState<CreateGroupCallScreen> {
  final _name = TextEditingController();
  CallType _type = CallType.video;
  final _selected = <String>{};
  bool _busy = false;

  // including the creator
  static const _maxInvitees = AppInfo.maxGroupParticipants - 1;

  Future<void> _create() async {
    if (_name.text.trim().isEmpty) {
      showInfo(context, context.tr('room_name'));
      return;
    }
    setState(() => _busy = true);
    try {
      final (room, _) = await ref.read(roomRepo).create(_name.text.trim(), _type, _selected.toList());
      await GroupCallManager.instance.join(room.id, type: _type);
      ref.read(refreshTick.notifier).state++;
      if (mounted) context.pushReplacement('/group/call');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final friends = ref.watch(friendsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('create_group_call'))),
      body: Column(children: [
        Expanded(
          child: ListView(padding: const EdgeInsets.all(20), children: [
            TextField(
              controller: _name,
              maxLength: 60,
              decoration: InputDecoration(
                labelText: context.tr('room_name'),
                hintText: context.tr('room_name_hint'),
                prefixIcon: const Icon(Icons.edit_outlined),
              ),
            ),
            const SizedBox(height: 8),
            Text(context.tr('call_kind'), style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            SegmentedButton<CallType>(
              segments: [
                ButtonSegment(value: CallType.audio, icon: const Icon(Icons.call), label: Text(context.tr('audio'))),
                ButtonSegment(value: CallType.video, icon: const Icon(Icons.videocam), label: Text(context.tr('video'))),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
            const SizedBox(height: 20),
            Row(children: [
              Expanded(child: Text(context.tr('add_participants'), style: const TextStyle(fontWeight: FontWeight.w700))),
              Text(context.tr('selected_count', {'n': _selected.length, 'max': _maxInvitees}),
                  style: TextStyle(color: Theme.of(context).hintColor)),
            ]),
            Text(context.tr('max_participants_note'), style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12.5)),
            const SizedBox(height: 8),
            friends.when(
              data: (list) => list.isEmpty
                  ? EmptyState(icon: Icons.group_outlined, text: context.tr('no_friends'))
                  : Column(
                      children: list.map((f) {
                        final checked = _selected.contains(f.id);
                        final full = !checked && _selected.length >= _maxInvitees;
                        return CheckboxListTile(
                          value: checked,
                          onChanged: full
                              ? null
                              : (v) => setState(() => v == true ? _selected.add(f.id) : _selected.remove(f.id)),
                          secondary: UserAvatar(name: f.fullName, url: f.profileImage, online: f.online),
                          title: Text(f.fullName),
                          subtitle: Text('@${f.username}'),
                        );
                      }).toList(),
                    ),
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Text(errorText(context, e)),
            ),
          ]),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              child: BusyButton(busy: _busy, label: context.tr('start_call'), onPressed: _create),
            ),
          ),
        ),
      ]),
    );
  }
}
