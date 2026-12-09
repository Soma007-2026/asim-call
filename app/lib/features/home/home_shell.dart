import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n.dart';
import '../../data/repositories.dart';
import '../../services/call_manager.dart';
import '../contacts/contacts_screen.dart';
import '../history/call_history_screen.dart';
import '../settings/settings_screen.dart';
import 'home_screen.dart';

/// Bottom navigation: Home · Contacts · Calls · Settings
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});
  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  int _index = 0;
  CallPhase _lastPhase = CallPhase.idle;

  @override
  void initState() {
    super.initState();
    CallManager.instance.addListener(_onCall);
  }

  /// Refresh history / lists when a call finishes.
  void _onCall() {
    final p = CallManager.instance.phase;
    if (p == CallPhase.ended && _lastPhase != CallPhase.ended) {
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) ref.read(refreshTick.notifier).state++;
      });
    }
    _lastPhase = p;
  }

  @override
  void dispose() {
    CallManager.instance.removeListener(_onCall);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _index, children: [
        HomeScreen(onOpenTab: (i) => setState(() => _index = i)),
        const ContactsScreen(),
        const CallHistoryScreen(),
        const SettingsScreen(),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        height: 68,
        destinations: [
          NavigationDestination(icon: const Icon(Icons.home_outlined), selectedIcon: const Icon(Icons.home), label: context.tr('home')),
          NavigationDestination(icon: const Icon(Icons.people_outline), selectedIcon: const Icon(Icons.people), label: context.tr('contacts')),
          NavigationDestination(icon: const Icon(Icons.call_outlined), selectedIcon: const Icon(Icons.call), label: context.tr('calls')),
          NavigationDestination(icon: const Icon(Icons.settings_outlined), selectedIcon: const Icon(Icons.settings), label: context.tr('settings')),
        ],
      ),
    );
  }
}
