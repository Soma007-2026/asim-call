import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/repositories.dart';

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
                    SegmentedButton<String>(
                      segments: [
                        ButtonSegment(value: 'everyone', label: Text(context.tr('everyone'))),
                        ButtonSegment(value: 'friends', label: Text(context.tr('friends_only'))),
                        ButtonSegment(value: 'nobody', label: Text(context.tr('nobody'))),
                      ],
                      selected: {value},
                      onSelectionChanged: (s) => _set(context, ref, {column: s.first}),
                    ),
                  ]),
                ),
              );
          return ListView(padding: const EdgeInsets.all(16), children: [
            levelPicker(context.tr('who_sees_online'), 'show_online_status', p.showOnlineStatus),
            levelPicker(context.tr('who_can_call'), 'who_can_call', p.whoCanCall),
            Card(
              child: SwitchListTile(
                value: p.allowEmailSearch,
                title: Text(context.tr('allow_email_search')),
                onChanged: (v) => _set(context, ref, {'allow_email_search': v}),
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
