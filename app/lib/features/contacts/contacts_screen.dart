import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/env.dart';
import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../../services/contact_sync_service.dart';
import '../common/user_tile.dart';

final contactSyncProvider = ChangeNotifierProvider<ContactSyncService>((_) => ContactSyncService.instance);

/// Friends (mutual, incl. automatically matched contacts) · Contacts
/// (personal list) · Friend requests · Invite friends
class ContactsScreen extends ConsumerStatefulWidget {
  const ContactsScreen({super.key, this.standalone = false});
  final bool standalone;
  @override
  ConsumerState<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends ConsumerState<ContactsScreen> {
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    // statuses (online / busy / in a call) refresh by themselves
    _poll = Timer.periodic(const Duration(seconds: 45), (_) {
      if (mounted) ref.invalidate(friendsProvider);
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _sync() async {
    final s = ref.read(contactSyncProvider);
    final ok = await s.sync(askPermission: true);
    if (!mounted) return;
    ref.invalidate(friendsProvider);
    ref.invalidate(contactsProvider);
    if (ok) {
      final added = s.matched.where((m) => m.isNew).length;
      showInfo(context, context.tr('sync_done', {'n': s.matched.length, 'added': added}));
    } else if (s.errorKey != null) {
      showInfo(context, context.tr(s.errorKey!));
    }
  }

  @override
  Widget build(BuildContext context) {
    final notifications = ref.watch(notificationsProvider).valueOrNull ?? [];
    final requests = notifications.where((n) => n.type == 'friend_request' && !n.read).toList();
    final sync = ref.watch(contactSyncProvider);

    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: widget.standalone,
          title: Text(context.tr('contacts')),
          actions: [
            IconButton(
              tooltip: context.tr('sync_contacts'),
              icon: sync.syncing
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.sync),
              onPressed: sync.syncing ? null : _sync,
            ),
            IconButton(
              tooltip: context.tr('search_users'),
              icon: const Icon(Icons.person_add_alt_1),
              onPressed: () => context.push('/search'),
            ),
          ],
          bottom: TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [
            Tab(text: context.tr('friends')),
            Tab(text: context.tr('contacts')),
            Tab(
              child: Badge(
                isLabelVisible: requests.isNotEmpty,
                label: Text('${requests.length}'),
                child: Text(context.tr('friend_requests')),
              ),
            ),
            Tab(text: context.tr('invite_friends')),
          ]),
        ),
        body: TabBarView(children: [
          _FriendsTab(onSync: _sync),
          _PeopleList(provider: contactsProvider, emptyKey: 'no_contacts'),
          _Requests(requests: requests),
          _InviteTab(onSync: _sync),
        ]),
      ),
    );
  }
}

/// Friends with a local search box (name / username) and the sync status.
class _FriendsTab extends ConsumerStatefulWidget {
  const _FriendsTab({required this.onSync});
  final Future<void> Function() onSync;
  @override
  ConsumerState<_FriendsTab> createState() => _FriendsTabState();
}

class _FriendsTabState extends ConsumerState<_FriendsTab> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(friendsProvider);
    final sync = ref.watch(contactSyncProvider);
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(friendsProvider);
        await ref.read(friendsProvider.future).catchError((_) => <UserSummary>[]);
      },
      child: ListView(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: TextField(
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: context.tr('search_friends_hint'),
              isDense: true,
            ),
            onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
          ),
        ),
        ListTile(
          dense: true,
          leading: const Icon(Icons.contacts_outlined, color: Brand.teal),
          title: Text(sync.lastSync == null
              ? context.tr('sync_never')
              : context.tr('sync_last', {'time': formatLastSeen(context, sync.lastSync!)})),
          subtitle: Text(context.tr('sync_privacy_note')),
          trailing: TextButton(onPressed: sync.syncing ? null : widget.onSync, child: Text(context.tr('sync_now'))),
        ),
        const Divider(height: 1),
        ...data.when(
          data: (list) {
            final filtered = _q.isEmpty
                ? list
                : list
                    .where((u) => u.fullName.toLowerCase().contains(_q) || u.username.toLowerCase().contains(_q))
                    .toList();
            if (list.isEmpty) {
              return [
                EmptyState(
                  icon: Icons.people_outline,
                  text: context.tr('no_friends'),
                  action: FilledButton.tonal(onPressed: () => context.push('/search'), child: Text(context.tr('search_users'))),
                ),
              ];
            }
            if (filtered.isEmpty) {
              return [
                EmptyState(
                  icon: Icons.search_off,
                  text: context.tr('no_results'),
                  action: TextButton(
                    onPressed: () => context.push('/search?q=${Uri.encodeComponent(_q)}'),
                    child: Text(context.tr('search_everyone')),
                  ),
                ),
              ];
            }
            // online first, then busy / in a call, then offline
            int rank(UserSummary u) => switch (u.status) { 'online' => 0, 'busy' => 1, 'in_call' => 1, _ => 2 };
            final sorted = [...filtered]..sort((a, b) {
                final r = rank(a).compareTo(rank(b));
                return r != 0 ? r : a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase());
              });
            return sorted.map((u) => UserTile(user: u)).toList();
          },
          loading: () => [const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))],
          error: (e, _) => [
            EmptyState(
              icon: Icons.wifi_off,
              text: errorText(context, e),
              action: TextButton(onPressed: () => ref.invalidate(friendsProvider), child: Text(context.tr('retry'))),
            ),
          ],
        ),
      ]),
    );
  }
}

/// Address-book people who don't use Asim Call yet.
class _InviteTab extends ConsumerWidget {
  const _InviteTab({required this.onSync});
  final Future<void> Function() onSync;

  String _message(BuildContext context) {
    final link = Env.appDownloadUrl;
    return context.tr('app_invite_message') + (link.isEmpty ? '' : '\n$link');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(contactSyncProvider);
    final list = sync.invite;
    return ListView(children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: FilledButton.icon(
          icon: const Icon(Icons.share),
          label: Text(context.tr('invite_share')),
          onPressed: () => Share.share(_message(context), subject: 'Asim Call'),
        ),
      ),
      if (list.isEmpty)
        EmptyState(
          icon: Icons.contacts_outlined,
          text: context.tr(sync.lastSync == null ? 'invite_sync_first' : 'invite_none'),
          action: sync.lastSync == null
              ? FilledButton.tonal(onPressed: sync.syncing ? null : onSync, child: Text(context.tr('sync_now')))
              : null,
        )
      else
        ...list.map((c) => ListTile(
              leading: UserAvatar(name: c.name),
              title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Directionality(
                textDirection: TextDirection.ltr,
                child: Text(c.phone ?? c.email ?? '', textAlign: context.isArabic ? TextAlign.right : TextAlign.left),
              ),
              trailing: OutlinedButton(
                onPressed: () => Share.share(_message(context), subject: 'Asim Call'),
                child: Text(context.tr('invite')),
              ),
            )),
    ]);
  }
}

class _PeopleList extends ConsumerWidget {
  const _PeopleList({required this.provider, required this.emptyKey});
  final FutureProvider<List<UserSummary>> provider;
  final String emptyKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(provider);
    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(provider),
      child: data.when(
        data: (list) => list.isEmpty
            ? ListView(children: [
                EmptyState(
                  icon: Icons.people_outline,
                  text: context.tr(emptyKey),
                  action: FilledButton.tonal(onPressed: () => context.push('/search'), child: Text(context.tr('search_users'))),
                ),
              ])
            : ListView.builder(itemCount: list.length, itemBuilder: (_, i) => UserTile(user: list[i])),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ListView(children: [
          EmptyState(
            icon: Icons.wifi_off,
            text: errorText(context, e),
            action: TextButton(onPressed: () => ref.invalidate(provider), child: Text(context.tr('retry'))),
          ),
        ]),
      ),
    );
  }
}

class _Requests extends ConsumerWidget {
  const _Requests({required this.requests});
  final List<AppNotification> requests;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (requests.isEmpty) {
      return EmptyState(icon: Icons.mark_email_read_outlined, text: context.tr('no_notifications'));
    }
    return ListView.builder(
      itemCount: requests.length,
      itemBuilder: (_, i) {
        final n = requests[i];
        final requestId = n.payload['request_id'] as String?;
        return ListTile(
          leading: UserAvatar(name: n.message),
          title: Text(n.message, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(context.tr('n_friend_request', {'name': n.message})),
          onTap: n.actorId == null ? null : () => context.push('/user/${n.actorId}'),
          trailing: requestId == null
              ? null
              : Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                    tooltip: context.tr('decline'),
                    icon: const Icon(Icons.close),
                    onPressed: () => _respond(context, ref, requestId, false),
                  ),
                  IconButton.filled(
                    tooltip: context.tr('accept'),
                    icon: const Icon(Icons.check),
                    onPressed: () => _respond(context, ref, requestId, true),
                  ),
                ]),
        );
      },
    );
  }

  Future<void> _respond(BuildContext context, WidgetRef ref, String id, bool accept) async {
    try {
      await ref.read(userRepo).respondFriendRequest(id, accept);
      ref.read(refreshTick.notifier).state++;
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }
}
