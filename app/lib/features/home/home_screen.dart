import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../../services/group_call_manager.dart';
import '../common/user_tile.dart';
import '../history/call_history_screen.dart' show HistoryTile;

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key, required this.onOpenTab});
  final void Function(int) onOpenTab;
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    // keep "online now" fresh
    _poll = Timer.periodic(const Duration(seconds: 30), (_) => ref.invalidate(friendsProvider));
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _quickCall(CallType type) async {
    final friends = ref.read(friendsProvider).valueOrNull ?? [];
    final p = await pickPerson(context, friends);
    if (p != null && mounted) await startCall(context, p, type);
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(myProfileProvider);
    final friends = ref.watch(friendsProvider);
    final history = ref.watch(historyProvider);
    final rooms = ref.watch(myRoomsProvider);
    final notifications = ref.watch(notificationsProvider);
    final unread = notifications.valueOrNull?.where((n) => !n.read).length ?? 0;

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async => ref.read(refreshTick.notifier).state++,
          child: CustomScrollView(slivers: [
            // ---------------------------------------------------- header
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                child: Row(children: [
                  me.when(
                    data: (p) => UserAvatar(name: p.fullName, url: p.profileImage, radius: 26, online: true),
                    loading: () => const CircleAvatar(radius: 26),
                    error: (_, __) => const CircleAvatar(radius: 26, child: Icon(Icons.person)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(me.valueOrNull?.fullName ?? '…',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                      Row(children: [
                        const OnlineDot(online: true, size: 10),
                        const SizedBox(width: 6),
                        Text('@${me.valueOrNull?.username ?? ''} · ${context.tr('online')}',
                            style: TextStyle(color: Theme.of(context).hintColor, fontSize: 13)),
                      ]),
                    ]),
                  ),
                  IconButton(
                    tooltip: context.tr('notifications'),
                    onPressed: () => context.push('/notifications'),
                    icon: Badge(
                      isLabelVisible: unread > 0,
                      label: Text('$unread'),
                      child: const Icon(Icons.notifications_outlined, size: 28),
                    ),
                  ),
                ]),
              ),
            ),
            // ---------------------------------------------------- search
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => context.push('/search'),
                  child: InputDecorator(
                    decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: context.tr('search_hint')),
                    child: Text(context.tr('search_hint'), style: TextStyle(color: Theme.of(context).hintColor)),
                  ),
                ),
              ),
            ),
            // ---------------------------------------------------- actions
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                child: Row(children: [
                  _Action(icon: Icons.call, color: Brand.green, label: context.tr('voice_call'), onTap: () => _quickCall(CallType.audio)),
                  _Action(icon: Icons.videocam, color: Brand.blue, label: context.tr('video_call'), onTap: () => _quickCall(CallType.video)),
                  _Action(icon: Icons.groups, color: Brand.teal, label: context.tr('group_call'), onTap: () => context.push('/group/create')),
                  _Action(icon: Icons.meeting_room_outlined, color: Colors.deepPurple, label: context.tr('join_room'), onTap: () => context.push('/join')),
                ]),
              ),
            ),
            // ---------------------------------------------------- online now
            SliverToBoxAdapter(child: SectionHeader(context.tr('online_now'))),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 96,
                child: friends.when(
                  data: (list) {
                    final online = list.where((f) => f.online).toList();
                    if (online.isEmpty) {
                      return Center(child: Text(context.tr('no_one_online'), style: TextStyle(color: Theme.of(context).hintColor)));
                    }
                    return ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      itemCount: online.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 16),
                      itemBuilder: (_, i) => InkWell(
                        onTap: () => context.push('/user/${online[i].id}'),
                        child: SizedBox(
                          width: 64,
                          child: Column(children: [
                            UserAvatar(name: online[i].fullName, url: online[i].profileImage, radius: 28, online: true),
                            const SizedBox(height: 6),
                            Text(online[i].fullName.split(' ').first, maxLines: 1, overflow: TextOverflow.ellipsis),
                          ]),
                        ),
                      ),
                    );
                  },
                  loading: () => const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Center(child: Text(errorText(context, e))),
                ),
              ),
            ),
            // ---------------------------------------------------- rooms
            ...rooms.maybeWhen(
              data: (list) => list.isEmpty
                  ? <Widget>[]
                  : [
                      SliverToBoxAdapter(child: SectionHeader(context.tr('active_rooms'))),
                      SliverList.builder(
                        itemCount: list.length,
                        itemBuilder: (_, i) => _RoomTile(room: list[i]),
                      ),
                    ],
              orElse: () => <Widget>[],
            ),
            // ---------------------------------------------------- recent calls
            SliverToBoxAdapter(
              child: SectionHeader(context.tr('recent_calls'),
                  trailing: TextButton(onPressed: () => widget.onOpenTab(2), child: Text(context.tr('see_all')))),
            ),
            history.when(
              data: (list) => list.isEmpty
                  ? SliverToBoxAdapter(child: EmptyState(icon: Icons.call_outlined, text: context.tr('no_calls')))
                  : SliverList.builder(
                      itemCount: list.length.clamp(0, 3),
                      itemBuilder: (_, i) => HistoryTile(entry: list[i]),
                    ),
              loading: () => const SliverToBoxAdapter(child: Center(child: CircularProgressIndicator())),
              error: (e, _) => SliverToBoxAdapter(child: Center(child: Text(errorText(context, e)))),
            ),
            // ---------------------------------------------------- friends
            SliverToBoxAdapter(
              child: SectionHeader(context.tr('friends'),
                  trailing: TextButton(onPressed: () => widget.onOpenTab(1), child: Text(context.tr('see_all')))),
            ),
            friends.when(
              data: (list) => list.isEmpty
                  ? SliverToBoxAdapter(
                      child: EmptyState(
                        icon: Icons.person_add_alt,
                        text: context.tr('no_friends'),
                        action: FilledButton.tonal(onPressed: () => context.push('/search'), child: Text(context.tr('search_users'))),
                      ),
                    )
                  : SliverList.builder(itemCount: list.length, itemBuilder: (_, i) => UserTile(user: list[i])),
              loading: () => const SliverToBoxAdapter(child: SizedBox.shrink()),
              error: (e, _) => SliverToBoxAdapter(child: Center(child: Text(errorText(context, e)))),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ]),
        ),
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.color, required this.label, required this.onTap});
  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(18)),
                child: Icon(icon, color: color, size: 28),
              ),
              const SizedBox(height: 8),
              Text(label, textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      );
}

class _RoomTile extends ConsumerWidget {
  const _RoomTile({required this.room});
  final RoomInfo room;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ListTile(
        leading: CircleAvatar(
          backgroundColor: Brand.teal.withValues(alpha: 0.15),
          child: Icon(room.type == CallType.video ? Icons.video_call : Icons.groups, color: Brand.teal),
        ),
        title: Text(room.name, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text('${context.tr('participants_count', {'n': room.currentParticipants, 'max': 10})} · ${room.code}'),
        trailing: FilledButton.tonal(
          onPressed: () async {
            try {
              await GroupCallManager.instance.join(room.id, type: room.type);
              if (context.mounted) context.push('/group/call');
            } catch (e) {
              if (context.mounted) showError(context, e);
            }
          },
          child: Text(context.tr('join')),
        ),
      );
}
