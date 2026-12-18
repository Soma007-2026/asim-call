import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/env.dart';
import 'core/l10n.dart';
import 'core/router.dart';
import 'core/settings_controller.dart';
import 'core/theme.dart';
import 'core/widgets.dart';
import 'data/chat_repository.dart';
import 'features/call/mini_call_bar.dart';
import 'data/repositories.dart';
import 'services/call_background.dart';
import 'services/call_sounds.dart';
import 'services/chat_service.dart';
import 'services/contact_sync_service.dart';
import 'services/presence_service.dart';
import 'services/push_service.dart';

class AsimCallApp extends ConsumerStatefulWidget {
  const AsimCallApp({super.key});
  @override
  ConsumerState<AsimCallApp> createState() => _AsimCallAppState();
}

/// Used for app-wide banners (e.g. "new message from …").
final appMessengerKey = GlobalKey<ScaffoldMessengerState>();

class _AsimCallAppState extends ConsumerState<AsimCallApp> with WidgetsBindingObserver {
  StreamSubscription<AuthState>? _authSub;
  StreamSubscription<Uri>? _linkSub;
  bool _sessionStarted = false;

  @override
  void initState() {
    super.initState();
    if (!Env.isConfigured) return;
    WidgetsBinding.instance.addObserver(this);
    CallBackground.instance.start();
    CallSounds.instance.start();
    _authSub = Supabase.instance.client.auth.onAuthStateChange.listen((s) {
      if (s.session != null) {
        _startSession();
      } else {
        _stopSession();
      }
    });
    if (Supabase.instance.client.auth.currentSession != null) _startSession();
    _listenDeepLinks();
  }

  Future<void> _startSession() async {
    if (_sessionStarted) return;
    _sessionStarted = true;
    PresenceService.instance.start(onChanged: () => ref.read(refreshTick.notifier).state++);
    ChatService.instance.start(
      onChanged: () => ref.read(chatTick.notifier).state++,
      onIncoming: _showMessageBanner,
    );
    ContactSyncService.instance.autoSync().then((_) {
      ref.read(refreshTick.notifier).state++;
    }).catchError((Object _) {});
    await _uploadPendingAvatar();
    await PushService.instance.start();
    await PushService.instance.handleLaunchFromCall();
  }

  /// Profile picture chosen on the Register screen.
  Future<void> _uploadPendingAvatar() async {
    final path = prefs.getString('pending_avatar');
    if (path == null) return;
    try {
      final f = File(path);
      if (await f.exists()) {
        await UserRepository().uploadAvatar(f);
        ref.read(refreshTick.notifier).state++;
      }
      await prefs.remove('pending_avatar');
    } catch (e) {
      debugPrint('avatar upload: $e');
    }
  }

  Future<void> _stopSession() async {
    if (!_sessionStarted) return;
    _sessionStarted = false;
    await PresenceService.instance.stop();
    await ChatService.instance.stop();
    ContactSyncService.instance.clear();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _sessionStarted) {
      ChatService.instance.resume();
      ContactSyncService.instance.autoSync().catchError((_) {});
    }
  }

  /// In-app banner for a message in a chat that is not on screen.
  Future<void> _showMessageBanner(Map<String, dynamic> m) async {
    final convId = m['conversation_id'] as String?;
    if (convId == null) return;
    try {
      final list = await ChatRepository.instance.conversations();
      final c = list.where((x) => x.id == convId).firstOrNull;
      if (c == null || c.muted) return;
      final ctx = rootNavigatorKey.currentContext;
      if (ctx == null || !ctx.mounted) return;
      final preview = switch (m['kind']) {
        'text' => (m['body'] ?? '') as String,
        'image' => '📷',
        'video' => '🎬',
        'audio' => '🎤',
        'location' => '📍',
        _ => '📎',
      };
      appMessengerKey.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
          content: Text('${c.title}: $preview', maxLines: 2, overflow: TextOverflow.ellipsis),
          action: SnackBarAction(label: ctx.tr('open'), onPressed: () => appRouter.push('/chat/$convId')),
        ));
    } catch (_) {}
  }

  /// asimcall://join/<ROOMCODE>?t=<invite token>, and Supabase invitation
  /// links (asimcall://auth-callback#...&type=invite): supabase_flutter stores
  /// the session itself; we only send the new person to choose a password.
  void _listenDeepLinks() {
    final links = AppLinks();
    void handle(Uri uri) {
      if (uri.scheme == 'asimcall' &&
          uri.host == 'auth-callback' &&
          '${uri.fragment}&${uri.query}'.contains('type=invite')) {
        appRouter.go('/reset-password?invite=1');
        return;
      }
      if (uri.scheme == 'asimcall' && uri.host == 'join' && uri.pathSegments.isNotEmpty) {
        final code = uri.pathSegments.first;
        final t = uri.queryParameters['t'];
        appRouter.push('/join?code=$code${t == null ? '' : '&t=$t'}');
      }
    }

    links.getInitialLink().then((u) {
      if (u != null) Future.delayed(const Duration(milliseconds: 1500), () => handle(u));
    });
    _linkSub = links.uriLinkStream.listen(handle);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authSub?.cancel();
    _linkSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    const delegates = <LocalizationsDelegate<dynamic>>[
      L10nDelegate(),
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ];

    if (!Env.isConfigured) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        localizationsDelegates: delegates,
        supportedLocales: L10n.supported,
        builder: _withCredit,
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const AppLogo(size: 96, showName: true),
                  const SizedBox(height: 24),
                  Text(ctx.tr('not_configured'), textAlign: TextAlign.center),
                ]),
              ),
            ),
          ),
        ),
      );
    }

    return MaterialApp.router(
      title: AppInfo.name,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: settings.themeMode,
      locale: settings.locale,
      supportedLocales: L10n.supported,
      localizationsDelegates: delegates,
      localeResolutionCallback: (device, supported) =>
          supported.firstWhere((l) => l.languageCode == device?.languageCode, orElse: () => const Locale('ar')),
      routerConfig: appRouter,
      scaffoldMessengerKey: appMessengerKey,
      // mini call bar / picture-in-picture view above the developer credit
      builder: (context, child) => _withCredit(context, CallOverlay(child: child ?? const SizedBox.shrink())),
    );
  }

  /// Puts "Developed by Asim Yahya" under every route, dialog and sheet.
  static Widget _withCredit(BuildContext context, Widget? child) {
    final mq = MediaQuery.of(context);
    final creditHeight = DeveloperCredit.height + mq.padding.bottom;
    return Column(children: [
      Expanded(
        child: MediaQuery(
          data: mq.copyWith(
            padding: mq.padding.copyWith(bottom: 0),
            viewPadding: mq.viewPadding.copyWith(bottom: 0),
            viewInsets: mq.viewInsets.copyWith(bottom: math.max(0, mq.viewInsets.bottom - creditHeight)),
          ),
          child: child ?? const SizedBox.shrink(),
        ),
      ),
      const DeveloperCredit(),
    ]);
  }
}
