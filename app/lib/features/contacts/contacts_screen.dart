import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../common/user_tile.dart';

/// Friends (mutual) · Contacts (personal list) · Friend requests
class ContactsScreen extends ConsumerWidget {
  const ContactsScreen({super.key, this.standalone = false});
  final bool standalone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifications = ref.watch(notificationsProvider).valueOrNull ?? [];
    final requests = notifications.where((n) => n.type == 'friend_request' && !n.read).toList();

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: standalone,
          title: Text(context.tr('contacts')),
          actions: [
            IconButton(
              tooltip: context.tr('search_users'),
              icon: const Icon(Icons.person_add_alt_1),
              onPressed: () => context.push('/search'),
            ),
          ],
          bottom: TabBar(tabs: [
            Tab(text: context.tr('friends')),
            Tab(text: context.tr('contacts')),
            Tab(
              child: Badge(
                isLabelVisible: requests.isNotEmpty,
                label: Text('${requests.length}'),
                child: Text(context.tr('friend_requests')),
              ),
            ),
          ]),
        ),
        body: TabBarView(children: [
          _PeopleList(provider: friendsProvider, emptyKey: 'no_friends'),
          _PeopleList(provider: contactsProvider, emptyKey: 'no_contacts'),
          _Requests(requests: requests),
        ]),
      ),
    );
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
