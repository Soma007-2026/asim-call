import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/repositories.dart';
import '../../services/contact_sync_service.dart';

/// Who sees what, who can call, contact sync and blocking.
class PrivacyScreen extends ConsumerWidget {
  const PrivacyScreen({super.key});

  Future<void> _set(BuildContext context, WidgetRef ref, Map<String, dynamic> v) async {
    try {
      await ref.read(userRepo).updateMe(v);
      ref.invalidate(myProfileProvider);
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _deleteSynced(BuildContext context, WidgetRef ref) async {
    if (!await confirmDialog(context, context.tr('delete_synced_confirm'), danger: true)) return;
    try {
      await ContactSyncService.instance.deleteSyncedData();
      ref.read(refreshTick.notifier).state++;
      if (context.mounted) showInfo(context, context.tr('delete_synced_done'));
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(myProfileProvider);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('privacy_settings'))),
      body: me.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => EmptyState(icon: Icons.error_outline, text: errorText(context, e)),
        data: (p) {
          Widget levelPicker(String title, String column, String value) => Card(
                margin: const EdgeInsets.only(bottom: 14),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<String>(
                        showSelectedIcon: false,
                        segments: [
                          ButtonSegment(value: 'everyone', label: Text(context.tr('everyone'))),
                          ButtonSegment(value: 'friends', label: Text(context.tr('friends_only'))),
                          ButtonSegment(value: 'nobody', label: Text(context.tr('nobody'))),
                        ],
                        selected: {value},
                        onSelectionChanged: (s) => _set(context, ref, {column: s.first}),
                      ),
                    ),
                  ]),
                ),
              );
          Widget header(String key) => Padding(
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
                child: Text(context.tr(key),
                    style: const TextStyle(fontWeight: FontWeight.w800, color: Brand.teal, fontSize: 15)),
              );

          return ListView(padding: const EdgeInsets.all(16), children: [
            header('privacy_visibility'),
            levelPicker(context.tr('who_sees_online'), 'show_online_status', p.showOnlineStatus),
            levelPicker(context.tr('who_sees_last_seen'), 'show_last_seen', p.showLastSeen),
            levelPicker(context.tr('who_sees_avatar'), 'who_sees_avatar', p.whoSeesAvatar),
            levelPicker(context.tr('who_sees_phone'), 'show_phone', p.showPhone),
            levelPicker(context.tr('who_sees_email'), 'show_email', p.showEmail),

            header('privacy_calls'),
            levelPicker(context.tr('who_can_call'), 'who_can_call', p.whoCanCall),
            Card(
              child: SwitchListTile(
                value: p.busy,
                secondary: const Icon(Icons.do_not_disturb_on_outlined),
                title: Text(context.tr('busy_mode')),
                subtitle: Text(context.tr('busy_mode_note')),
                onChanged: (v) => _set(context, ref, {'busy': v}),
              ),
            ),

            header('privacy_search'),
            Card(
              child: Column(children: [
                SwitchListTile(
                  value: p.allowEmailSearch,
                  title: Text(context.tr('allow_email_search')),
                  onChanged: (v) => _set(context, ref, {'allow_email_search': v}),
                ),
                SwitchListTile(
                  value: p.allowPhoneSearch,
                  title: Text(context.tr('allow_phone_search')),
                  onChanged: (v) => _set(context, ref, {'allow_phone_search': v}),
                ),
              ]),
            ),

            header('privacy_contacts'),
            Card(
              child: Column(children: [
                SwitchListTile(
                  value: p.contactSyncEnabled,
                  title: Text(context.tr('contact_sync')),
                  subtitle: Text(context.tr('contact_sync_note')),
                  onChanged: (v) async {
                    await _set(context, ref, {'contact_sync_enabled': v});
                    if (!v) ContactSyncService.instance.clear(); // the server deletes the stored hashes
                  },
                ),
                SwitchListTile(
                  value: p.contactAutoSync,
                  title: Text(context.tr('contact_auto_sync')),
                  onChanged: p.contactSyncEnabled ? (v) => _set(context, ref, {'contact_auto_sync': v}) : null,
                ),
                ListTile(
                  leading: Icon(Icons.delete_sweep_outlined, color: Theme.of(context).colorScheme.error),
                  title: Text(context.tr('delete_synced'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  onTap: () => _deleteSynced(context, ref),
                ),
              ]),
            ),

            header('privacy_blocking'),
            Card(
              child: ListTile(
                leading: const Icon(Icons.block),
                title: Text(context.tr('blocked_users')),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/settings/blocked'),
              ),
            ),
            const SizedBox(height: 16),
            ListTile(
              leading: const Icon(Icons.visibility_off_outlined, color: Brand.teal),
              title: Text(context.tr('privacy_note')),
            ),
            ListTile(
              leading: const Icon(Icons.lock_outline, color: Brand.teal),
              title: Text(context.tr('security_note')),
            ),
          ]);
        },
      ),
    );
  }
}
