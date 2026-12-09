import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/widgets.dart';
import '../../data/repositories.dart';

class NotificationSettingsScreen extends ConsumerWidget {
  const NotificationSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(myProfileProvider);
    Future<void> set(Map<String, dynamic> v) async {
      try {
        await ref.read(userRepo).updateMe(v);
        ref.invalidate(myProfileProvider);
      } catch (e) {
        if (context.mounted) showError(context, e);
      }
    }

    return Scaffold(
      appBar: AppBar(title: Text(context.tr('notification_settings'))),
      body: me.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => EmptyState(icon: Icons.error_outline, text: errorText(context, e)),
        data: (p) => ListView(padding: const EdgeInsets.all(16), children: [
          Card(
            child: Column(children: [
              SwitchListTile(
                value: p.notifyCalls,
                secondary: const Icon(Icons.call_missed),
                title: Text(context.tr('notify_calls')),
                onChanged: (v) => set({'notify_calls': v}),
              ),
              SwitchListTile(
                value: p.notifySocial,
                secondary: const Icon(Icons.people_outline),
                title: Text(context.tr('notify_social')),
                onChanged: (v) => set({'notify_social': v}),
              ),
            ]),
          ),
          const SizedBox(height: 16),
          Text(context.tr('notif_system_note'), style: TextStyle(color: Theme.of(context).hintColor)),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.settings_applications_outlined),
            label: Text(context.tr('open_settings')),
            onPressed: openAppSettings,
          ),
        ]),
      ),
    );
  }
}
