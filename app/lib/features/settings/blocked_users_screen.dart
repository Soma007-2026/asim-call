import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/widgets.dart';
import '../../data/repositories.dart';

class BlockedUsersScreen extends ConsumerWidget {
  const BlockedUsersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(blockedProvider);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('blocked_users'))),
      body: data.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => EmptyState(icon: Icons.error_outline, text: errorText(context, e)),
        data: (list) => list.isEmpty
            ? EmptyState(icon: Icons.block, text: context.tr('no_blocked'))
            : ListView.builder(
                itemCount: list.length,
                itemBuilder: (_, i) => ListTile(
                  leading: UserAvatar(name: list[i].fullName, url: list[i].profileImage),
                  title: Text(list[i].fullName),
                  subtitle: Text('@${list[i].username}'),
                  trailing: TextButton(
                    onPressed: () async {
                      try {
                        await ref.read(userRepo).unblock(list[i].id);
                        ref.read(refreshTick.notifier).state++;
                      } catch (e) {
                        if (context.mounted) showError(context, e);
                      }
                    },
                    child: Text(context.tr('unblock')),
                  ),
                ),
              ),
      ),
    );
  }
}
