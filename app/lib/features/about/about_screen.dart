import 'package:flutter/material.dart';

import '../../core/env.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('about'))),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        const Center(child: AppLogo(size: 120, showName: true)),
        const SizedBox(height: 8),
        Center(child: Text(context.tr('version', {'v': AppInfo.version}), style: TextStyle(color: Theme.of(context).hintColor))),
        const SizedBox(height: 24),
        Text(context.tr('about_body'), textAlign: TextAlign.center, style: const TextStyle(height: 1.6)),
        const SizedBox(height: 24),
        Card(
          child: Column(children: [
            ListTile(
              leading: const Icon(Icons.person_outline, color: Brand.blue),
              title: Text(context.tr('developer')),
              subtitle: const Text(AppInfo.developer),
            ),
            ListTile(
              leading: const Icon(Icons.volunteer_activism_outlined, color: Brand.green),
              title: Text(context.tr('free_forever')),
            ),
            ListTile(
              leading: const Icon(Icons.groups_outlined, color: Brand.teal),
              title: Text(context.tr('max_participants_note')),
            ),
            ListTile(
              leading: const Icon(Icons.lock_outline, color: Brand.teal),
              title: Text(context.tr('security_note')),
            ),
          ]),
        ),
        const SizedBox(height: 16),
        Center(
          child: TextButton(
            onPressed: () => showLicensePage(
              context: context,
              applicationName: AppInfo.name,
              applicationVersion: AppInfo.version,
              applicationLegalese: AppInfo.credit,
            ),
            child: const Text('Open-source licenses'),
          ),
        ),
      ]),
    );
  }
}
