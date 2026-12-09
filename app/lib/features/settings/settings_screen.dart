import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/settings_controller.dart';
import '../../core/widgets.dart';
import '../../data/repositories.dart';
import '../../services/push_service.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key, this.standalone = false});
  final bool standalone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(myProfileProvider);
    final settings = ref.watch(settingsProvider);

    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: standalone, title: Text(context.tr('settings'))),
      body: ListView(padding: const EdgeInsets.symmetric(vertical: 8), children: [
        me.when(
          data: (p) => ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            leading: UserAvatar(name: p.fullName, url: p.profileImage, radius: 30),
            title: Text(p.fullName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
            subtitle: Text('@${p.username}\n${p.email}'),
            isThreeLine: true,
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => context.push('/settings/profile'),
          ),
          loading: () => const LinearProgressIndicator(),
          error: (e, _) => ListTile(title: Text(errorText(context, e))),
        ),
        _Group(context.tr('account'), [
          _Item(Icons.person_outline, context.tr('edit_profile'), () => context.push('/settings/profile')),
          _Item(Icons.lock_outline, context.tr('change_password'), () => context.push('/settings/password')),
          _Item(Icons.people_outline, context.tr('manage_contacts'), () => context.push('/contacts')),
          _Item(Icons.block, context.tr('blocked_users'), () => context.push('/settings/blocked')),
        ]),
        _Group(context.tr('settings'), [
          ListTile(
            leading: const Icon(Icons.language),
            title: Text(context.tr('language')),
            trailing: DropdownButton<String>(
              value: settings.locale?.languageCode ?? Localizations.localeOf(context).languageCode,
              underline: const SizedBox(),
              items: [
                DropdownMenuItem(value: 'ar', child: Text(context.tr('arabic'))),
                DropdownMenuItem(value: 'en', child: Text(context.tr('english'))),
              ],
              onChanged: (v) => settings.setLocale(Locale(v!)),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.dark_mode_outlined),
            title: Text(context.tr('theme')),
            trailing: DropdownButton<ThemeMode>(
              value: settings.themeMode,
              underline: const SizedBox(),
              items: [
                DropdownMenuItem(value: ThemeMode.system, child: Text(context.tr('theme_system'))),
                DropdownMenuItem(value: ThemeMode.light, child: Text(context.tr('theme_light'))),
                DropdownMenuItem(value: ThemeMode.dark, child: Text(context.tr('theme_dark'))),
              ],
              onChanged: (v) => settings.setThemeMode(v!),
            ),
          ),
          _Item(Icons.shield_outlined, context.tr('privacy_settings'), () => context.push('/settings/privacy')),
          _Item(Icons.notifications_outlined, context.tr('notification_settings'), () => context.push('/settings/notifications')),
        ]),
        _Group(context.tr('about'), [
          _Item(Icons.info_outline, context.tr('about'), () => context.push('/about')),
        ]),
        Padding(
          padding: const EdgeInsets.all(20),
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            icon: const Icon(Icons.logout),
            label: Text(context.tr('logout')),
            onPressed: () async {
              if (!await confirmDialog(context, context.tr('logout_confirm'), confirmLabel: context.tr('logout'))) return;
              await PushService.instance.stop();
              await ref.read(authRepo).signOut();
              if (context.mounted) context.go('/welcome');
            },
          ),
        ),
      ]),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group(this.title, this.children);
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 8, bottom: 6),
            child: Text(title, style: TextStyle(color: Theme.of(context).hintColor, fontWeight: FontWeight.w700)),
          ),
          Card(child: Column(children: children)),
        ]),
      );
}

class _Item extends StatelessWidget {
  const _Item(this.icon, this.label, this.onTap);
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ListTile(
        leading: Icon(icon),
        title: Text(label),
        trailing: Icon(Directionality.of(context) == TextDirection.rtl ? Icons.chevron_left : Icons.chevron_right),
        onTap: onTap,
      );
}
