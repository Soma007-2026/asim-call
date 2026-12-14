import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../../services/group_call_manager.dart';
import '../common/user_tile.dart';

class CallHistoryScreen extends ConsumerStatefulWidget {
  const CallHistoryScreen({super.key, this.standalone = false});
  final bool standalone;
  @override
  ConsumerState<CallHistoryScreen> createState() => _CallHistoryScreenState();
}

class _CallHistoryScreenState extends ConsumerState<CallHistoryScreen> {
  String _filter = 'all';

  bool _match(HistoryEntry e) => switch (_filter) {
        'incoming' => e.direction == 'incoming' && e.result == 'answered',
        'outgoing' => e.direction == 'outgoing',
        'missed' => e.direction == 'incoming' && e.result == 'missed',
        'group' => e.direction == 'group',
        _ => true,
      };

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(historyProvider);
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: widget.standalone,
        title: Text(context.tr('call_history')),
        actions: [
          IconButton(
            tooltip: context.tr('clear_history'),
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: () async {
              if (!await confirmDialog(context, context.tr('clear_history_confirm'), danger: true)) return;
              try {
                await ref.read(callRepo).clearHistory();
                ref.invalidate(historyProvider);
              } catch (e) {
                if (context.mounted) showError(context, e);
              }
            },
          ),
        ],
      ),
      body: Column(children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(children: [
            for (final f in ['all', 'incoming', 'outgoing', 'missed', 'group'])
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: ChoiceChip(
                  label: Text(context.tr(f)),
                  selected: _filter == f,
                  onSelected: (_) => setState(() => _filter = f),
                ),
              ),
          ]),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async => ref.invalidate(historyProvider),
            child: data.when(
              data: (all) {
                final list = all.where(_match).toList();
                if (list.isEmpty) {
                  return ListView(children: [EmptyState(icon: Icons.call_outlined, text: context.tr('no_calls'))]);
                }
                return ListView.builder(itemCount: list.length, itemBuilder: (_, i) => HistoryTile(entry: list[i]));
              },
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => ListView(children: [EmptyState(icon: Icons.wifi_off, text: errorText(context, e))]),
            ),
          ),
        ),
      ]),
    );
  }
}

class HistoryTile extends StatelessWidget {
  const HistoryTile({super.key, required this.entry});
  final HistoryEntry entry;

  String _when(BuildContext context) {
    final lang = context.isArabic ? 'ar' : 'en';
    final now = DateTime.now();
    final d = entry.createdAt;
    final time = DateFormat.jm(lang).format(d);
    if (DateUtils.isSameDay(d, now)) return '${context.tr('today')} $time';
    if (DateUtils.isSameDay(d, now.subtract(const Duration(days: 1)))) return '${context.tr('yesterday')} $time';
    return '${DateFormat.yMMMd(lang).format(d)} $time';
  }

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final missed = e.result == 'missed' && e.direction == 'incoming';
    final (IconData icon, Color color) = switch (e.direction) {
      'group' => (Icons.groups, Brand.teal),
      'incoming' when missed => (Icons.call_missed, Brand.red),
      'incoming' => (Icons.call_received, Brand.green),
      _ => (Icons.call_made, Brand.blue),
    };
    final resultKey = switch (e.result) {
      'missed' => 'missed',
      'rejected' => 'rejected',
      'cancelled' => 'cancelled',
      _ => e.direction == 'group' ? 'group' : e.direction,
    };
    final title = e.direction == 'group' ? (e.roomName ?? context.tr('group_call')) : (e.peer?.fullName ?? '—');
    final dur = e.duration > Duration.zero ? ' · ${formatDuration(e.duration)}' : '';

    return ListTile(
      onTap: e.peer == null ? null : () => context.push('/user/${e.peer!.id}'),
      leading: e.direction == 'group'
          ? CircleAvatar(backgroundColor: Brand.teal.withValues(alpha: 0.15), child: const Icon(Icons.groups, color: Brand.teal))
          : UserAvatar(name: e.peer?.fullName ?? '?', url: e.peer?.profileImage),
      title: Text(title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontWeight: FontWeight.w600, color: missed ? Brand.red : null)),
      subtitle: Row(children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 4),
        Icon(e.type == CallType.video ? Icons.videocam_outlined : Icons.call_outlined, size: 14, color: Theme.of(context).hintColor),
        const SizedBox(width: 4),
        Flexible(child: Text('${context.tr(resultKey)} · ${_when(context)}$dur', maxLines: 1, overflow: TextOverflow.ellipsis)),
      ]),
      trailing: e.peer != null
          ? IconButton(
              tooltip: context.tr('call_back'),
              icon: Icon(e.type == CallType.video ? Icons.videocam : Icons.call, color: Brand.green),
              onPressed: () => startCall(context, e.peer!, e.type),
            )
          : (e.roomId != null
              ? IconButton(
                  tooltip: context.tr('rejoin'),
                  icon: const Icon(Icons.login, color: Brand.teal),
                  onPressed: () async {
                    try {
                      await GroupCallManager.instance.join(e.roomId!, type: e.type);
                      if (context.mounted) context.push('/group/call');
                    } catch (err) {
                      if (context.mounted) showError(context, err);
                    }
                  },
                )
              : null),
    );
  }
}
