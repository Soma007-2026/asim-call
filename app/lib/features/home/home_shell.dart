import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/l10n.dart';
import '../../data/chat_repository.dart';
import '../../data/repositories.dart';
import '../../services/call_manager.dart';
import '../../services/contact_sync_service.dart';
import '../chat/chats_screen.dart';
import '../contacts/contacts_screen.dart';
import '../history/call_history_screen.dart';
import '../settings/settings_screen.dart';
import 'home_screen.dart';

/// Bottom navigation: Home · Chats · Contacts · Calls · Settings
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
    WidgetsBinding.instance.addPostFrameCallback((_) => _askContactsOnce());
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

  /// First open after sign-in: explain contact sync, then ask the OS.
  Future<void> _askContactsOnce() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('contacts_asked') ?? false) return;
    if (await ContactSyncService.instance.hasPermission()) {
      await prefs.setBool('contacts_asked', true);
      ContactSyncService.instance.autoSync().then((_) {
        if (mounted) ref.read(refreshTick.notifier).state++;
      });
      return;
    }
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.contacts, size: 36),
        title: Text(ctx.tr('contacts_permission_title')),
        content: Text(ctx.tr('contacts_permission_body')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.tr('not_now'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.tr('allow'))),
        ],
      ),
    );
    await prefs.setBool('contacts_asked', true);
    if (ok != true) return;
    final synced = await ContactSyncService.instance.sync(askPermission: true);
    if (!mounted) return;
    ref.read(refreshTick.notifier).state++;
    if (!synced && ContactSyncService.instance.errorKey != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr(ContactSyncService.instance.errorKey!))));
    }
  }

  @override
  void dispose() {
    CallManager.instance.removeListener(_onCall);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final unread = ref.watch(unreadChatsProvider);
    return Scaffold(
      body: IndexedStack(index: _index, children: [
        // HomeScreen links: 1 = contacts, 2 = calls (old numbering)
        HomeScreen(onOpenTab: (i) => setState(() => _index = i + 1)),
        const ChatsScreen(),
        const ContactsScreen(),
        const CallHistoryScreen(),
        const SettingsScreen(),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        height: 68,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: [
          NavigationDestination(icon: const Icon(Icons.home_outlined), selectedIcon: const Icon(Icons.home), label: context.tr('home')),
          NavigationDestination(
            icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.chat_bubble_outline)),
            selectedIcon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.chat_bubble)),
            label: context.tr('chats'),
          ),
          NavigationDestination(icon: const Icon(Icons.people_outline), selectedIcon: const Icon(Icons.people), label: context.tr('contacts')),
          NavigationDestination(icon: const Icon(Icons.call_outlined), selectedIcon: const Icon(Icons.call), label: context.tr('calls')),
          NavigationDestination(icon: const Icon(Icons.settings_outlined), selectedIcon: const Icon(Icons.settings), label: context.tr('settings')),
        ],
      ),
    );
  }
}
