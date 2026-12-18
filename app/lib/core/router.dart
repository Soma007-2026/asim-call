import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'l10n.dart';

import '../features/about/about_screen.dart';
import '../features/auth/email_verification_screen.dart';
import '../features/auth/forgot_password_screen.dart';
import '../features/auth/login_screen.dart';
import '../features/auth/register_screen.dart';
import '../features/auth/reset_password_screen.dart';
import '../features/auth/splash_screen.dart';
import '../features/auth/welcome_screen.dart';
import '../features/call/call_host.dart';
import '../features/call/incoming_call_screen.dart';
import '../features/chat/chat_screen.dart';
import '../features/chat/chat_search_screen.dart';
import '../features/chat/group_info_screen.dart';
import '../features/chat/new_chat_screen.dart';
import '../features/contacts/contacts_screen.dart';
import '../features/contacts/search_users_screen.dart';
import '../features/contacts/user_profile_screen.dart';
import '../features/group/create_group_call_screen.dart';
import '../features/group/group_call_host.dart';
import '../features/group/incoming_group_call_screen.dart';
import '../features/group/join_room_screen.dart';
import '../features/history/call_history_screen.dart';
import '../features/home/home_shell.dart';
import '../features/notifications/notifications_screen.dart';
import '../features/settings/blocked_users_screen.dart';
import '../features/settings/change_password_screen.dart';
import '../features/settings/edit_profile_screen.dart';
import '../features/settings/notification_settings_screen.dart';
import '../features/settings/privacy_screen.dart';
import '../features/settings/settings_screen.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>();

/// Re-evaluates redirects whenever the auth state changes.
class _AuthListenable extends ChangeNotifier {
  _AuthListenable() {
    _sub = Supabase.instance.client.auth.onAuthStateChange.listen((s) {
      if (s.event == AuthChangeEvent.passwordRecovery) {
        appRouter.go('/reset-password');
      }
      notifyListeners();
    });
  }
  late final StreamSubscription _sub;
  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

const _publicPaths = {'/welcome', '/login', '/register', '/verify-email', '/forgot-password'};

final appRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: '/splash',
  refreshListenable: _AuthListenable(),
  // Never trap the user on go_router's default error page (its "Home" button
  // goes to "/", which used to have no route).
  errorBuilder: (context, state) => const _NotFoundScreen(),
  redirect: (context, state) {
    final path = state.uri.path;
    // "/" and "/auth-callback" come from Supabase e-mail links (invite,
    // confirmation): supabase_flutter has already stored the session.
    if (path == '/' || path.isEmpty || path == '/auth-callback') {
      return Supabase.instance.client.auth.currentSession != null ? '/home' : '/welcome';
    }
    if (path == '/splash' || path == '/reset-password' || path == '/about') return null;
    final loggedIn = Supabase.instance.client.auth.currentSession != null;
    if (!loggedIn && !_publicPaths.contains(path)) return '/welcome';
    if (loggedIn && _publicPaths.contains(path)) return '/home';
    return null;
  },
  routes: [
    GoRoute(path: '/splash', builder: (_, __) => const SplashScreen()),
    GoRoute(path: '/welcome', builder: (_, __) => const WelcomeScreen()),
    GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
    GoRoute(path: '/register', builder: (_, __) => const RegisterScreen()),
    GoRoute(
      path: '/verify-email',
      builder: (_, s) => EmailVerificationScreen(
        email: s.uri.queryParameters['email'] ?? '',
        phone: s.uri.queryParameters['phone'],
      ),
    ),
    GoRoute(path: '/forgot-password', builder: (_, __) => const ForgotPasswordScreen()),
    GoRoute(
      path: '/reset-password',
      builder: (_, s) => ResetPasswordScreen(invited: s.uri.queryParameters['invite'] == '1'),
    ),
    GoRoute(path: '/home', builder: (_, __) => const HomeShell()),
    GoRoute(path: '/contacts', builder: (_, __) => const ContactsScreen(standalone: true)),
    GoRoute(path: '/search', builder: (_, s) => SearchUsersScreen(initialQuery: s.uri.queryParameters['q'])),
    GoRoute(path: '/user/:id', builder: (_, s) => UserProfileScreen(userId: s.pathParameters['id']!)),
    GoRoute(path: '/call', builder: (_, __) => const CallHost()),
    GoRoute(path: '/call/incoming', builder: (_, __) => const IncomingCallScreen()),
    GoRoute(path: '/group/create', builder: (_, __) => const CreateGroupCallScreen()),
    GoRoute(path: '/group/call', builder: (_, __) => const GroupCallHost()),
    GoRoute(path: '/group/incoming', builder: (_, __) => const IncomingGroupCallScreen()),
    GoRoute(
      path: '/join',
      builder: (_, s) => JoinRoomScreen(
        initialCode: s.uri.queryParameters['code'],
        initialToken: s.uri.queryParameters['t'],
      ),
    ),
    GoRoute(path: '/history', builder: (_, __) => const CallHistoryScreen(standalone: true)),
    GoRoute(path: '/notifications', builder: (_, __) => const NotificationsScreen()),
    GoRoute(path: '/settings', builder: (_, __) => const SettingsScreen(standalone: true)),
    GoRoute(path: '/settings/profile', builder: (_, __) => const EditProfileScreen()),
    GoRoute(path: '/settings/password', builder: (_, __) => const ChangePasswordScreen()),
    GoRoute(path: '/settings/privacy', builder: (_, __) => const PrivacyScreen()),
    GoRoute(path: '/settings/blocked', builder: (_, __) => const BlockedUsersScreen()),
    GoRoute(path: '/settings/notifications', builder: (_, __) => const NotificationSettingsScreen()),
    GoRoute(path: '/chat-new', builder: (_, s) => NewChatScreen(addToConversation: s.uri.queryParameters['add'])),
    GoRoute(path: '/chat-search', builder: (_, s) => ChatSearchScreen(conversationId: s.uri.queryParameters['conv'])),
    GoRoute(path: '/chat/:id', builder: (_, s) => ChatScreen(conversationId: s.pathParameters['id']!)),
    GoRoute(path: '/chat/:id/info', builder: (_, s) => GroupInfoScreen(conversationId: s.pathParameters['id']!)),
    GoRoute(path: '/about', builder: (_, __) => const AboutScreen()),
  ],
);

class _NotFoundScreen extends StatelessWidget {
  const _NotFoundScreen();
  @override
  Widget build(BuildContext context) {
    final loggedIn = Supabase.instance.client.auth.currentSession != null;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.explore_off_outlined, size: 56),
              const SizedBox(height: 16),
              Text(context.tr('page_not_found'), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => context.go(loggedIn ? '/home' : '/welcome'),
                child: Text(context.tr('go_home')),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
