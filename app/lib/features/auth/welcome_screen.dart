import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n.dart';
import '../../core/settings_controller.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

class WelcomeScreen extends ConsumerWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, c) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: c.maxHeight),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: TextButton.icon(
                          icon: const Icon(Icons.language),
                          label: Text(context.isArabic ? 'English' : 'العربية'),
                          onPressed: () => settings.setLocale(Locale(context.isArabic ? 'en' : 'ar')),
                        ),
                      ),
                      const SizedBox(height: 24),
                      const AppLogo(size: 128, showName: true),
                      const SizedBox(height: 36),
                      Text(context.tr('welcome_title'),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 12),
                      Text(context.tr('welcome_body'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Theme.of(context).hintColor, height: 1.5)),
                      const SizedBox(height: 20),
                      Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
                        _Chip(Icons.call, context.tr('voice_call')),
                        _Chip(Icons.videocam, context.tr('video_call')),
                        _Chip(Icons.groups, '${context.tr('group_call')} · 10'),
                        _Chip(Icons.money_off, context.tr('free_forever')),
                      ]),
                      const SizedBox(height: 36),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(onPressed: () => context.push('/register'), child: Text(context.tr('get_started'))),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton(onPressed: () => context.push('/login'), child: Text(context.tr('have_account'))),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.icon, this.label);
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Chip(
        avatar: Icon(icon, size: 18, color: Brand.blue),
        label: Text(label),
        side: BorderSide.none,
        backgroundColor: Brand.blue.withValues(alpha: 0.08),
      );
}
