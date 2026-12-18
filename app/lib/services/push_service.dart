import 'dart:async';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';

import '../core/router.dart';
import '../core/settings_controller.dart';
import '../data/models.dart';
import '../data/repositories.dart';
import 'call_manager.dart';
import 'callkit_service.dart';
import 'group_invite_manager.dart';

bool firebaseReady = false;

/// Runs in a background isolate when a data message arrives and the app is
/// in the background or closed (Android). Shows the native ringing UI.
@pragma('vm:entry-point')
Future<void> firebaseBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  final d = message.data;
  switch (d['type']) {
    case 'incoming_call':
      await CallKitService.showIncoming(
        callId: d['call_id'] as String,
        callerName: (d['caller_name'] ?? '') as String,
        callerUsername: (d['caller_username'] ?? '') as String,
        avatar: d['caller_avatar'] as String?,
        isVideo: d['call_type'] == 'video',
        extra: Map<String, dynamic>.from(d),
      );
    case 'group_invite':
      final inv = GroupInvite.fromMap(Map<String, dynamic>.from(d));
      await CallKitService.showIncoming(
        callId: inv.roomId,
        callerName: inv.inviterName.isEmpty ? inv.roomName : '${inv.inviterName} · ${inv.roomName}',
        callerUsername: inv.roomName,
        avatar: null,
        isVideo: inv.type == CallType.video,
        extra: inv.toExtra(),
      );
    case 'call_ended':
      await CallKitService.end(d['call_id'] as String);
  }
}

class PushService {
  PushService._();
  static final instance = PushService._();

  StreamSubscription? _tokenSub, _msgSub, _openSub, _callkitSub;
  String? _fcmToken;
  String? _voipToken;

  /// Call once after sign-in.
  Future<void> start() async {
    _listenCallKit();
    final lang = prefs.getString('lang') ?? PlatformDispatcher.instance.locale.languageCode;
    await CallKitService.requestPermissions(
      arabic: lang == 'ar',
      askFullScreen: !(prefs.getBool('fsi_asked') ?? false),
    );
    await prefs.setBool('fsi_asked', true);
    await _registerVoip();
    if (!firebaseReady) {
      debugPrint('Firebase not configured — FCM disabled (see README).');
      return;
    }
    final fm = FirebaseMessaging.instance;
    await fm.requestPermission(alert: true, badge: true, sound: true);
    await fm.setForegroundNotificationPresentationOptions(alert: true, badge: true, sound: true);
    try {
      _fcmToken = await fm.getToken();
    } catch (e) {
      debugPrint('FCM token: $e');
    }
    await _register();
    _tokenSub ??= fm.onTokenRefresh.listen((t) {
      _fcmToken = t;
      _register();
    });
    _msgSub ??= FirebaseMessaging.onMessage.listen((m) => _onForegroundMessage(m.data));
    _openSub ??= FirebaseMessaging.onMessageOpenedApp.listen((m) => _openFromNotification(m.data));
    final initial = await fm.getInitialMessage();
    if (initial != null) _openFromNotification(initial.data);
  }

  Future<void> _registerVoip() async {
    _voipToken = await CallKitService.voipToken();
    if (_voipToken != null) await _register();
  }

  Future<void> _register() async {
    if (currentUserId == null || (_fcmToken == null && _voipToken == null)) return;
    try {
      await sb.rpc('register_device', params: {
        'p_platform': Platform.isIOS ? 'ios' : 'android',
        'p_fcm': _fcmToken,
        'p_voip': _voipToken,
      });
    } catch (e) {
      debugPrint('register_device: $e');
    }
  }

  /// Call before sign-out so this phone stops receiving the user's calls.
  Future<void> stop() async {
    try {
      await sb.rpc('unregister_device', params: {'p_fcm': _fcmToken, 'p_voip': _voipToken});
    } catch (_) {}
    await _tokenSub?.cancel();
    await _msgSub?.cancel();
    await _openSub?.cancel();
    _tokenSub = _msgSub = _openSub = null;
    await CallKitService.endAll();
  }

  void _onForegroundMessage(Map<String, dynamic> d) {
    switch (d['type']) {
      case 'incoming_call':
        CallManager.instance.onIncoming(IncomingCall.fromPush(d));
      case 'group_invite':
        GroupInviteManager.instance.onInvite(GroupInvite.fromMap(d));
      case 'call_ended':
        CallManager.instance.onRemoteEnded(d['call_id'] as String, (d['reason'] ?? 'ended') as String);
    }
  }

  void _openFromNotification(Map<String, dynamic> d) {
    switch (d['type']) {
      case 'room_invite':
        appRouter.push('/join?code=${d['room_code']}');
      case 'missed_call':
        appRouter.push('/history');
      case 'friend_request' || 'friend_accepted':
        appRouter.push('/notifications');
    }
  }

  /// Native call UI events (accept / decline pressed on CallKit or the
  /// Android full-screen notification).
  void _listenCallKit() {
    _callkitSub ??= CallKitService.events.listen((event) {
      if (event == null) return;
      final body = Map<String, dynamic>.from(event.body as Map? ?? {});
      final extra = Map<String, dynamic>.from(body['extra'] as Map? ?? {});
      final id = (body['id'] ?? extra['call_id']) as String?;
      switch (event.event) {
        case Event.actionCallAccept:
          if (id == null) return;
          if (extra['kind'] == 'group') {
            GroupInviteManager.instance.acceptFromNative(GroupInvite.fromMap(extra));
            return;
          }
          CallManager.instance.acceptFromNative(_incomingFrom(id, body, extra));
        case Event.actionCallDecline:
          if (id == null) return;
          if (extra['kind'] == 'group') {
            GroupInviteManager.instance.onNativeDeclined(id);
            return;
          }
          if (CallManager.instance.callId == id) {
            CallManager.instance.reject();
          } else {
            CallRepository().reject(id).catchError((_) {});
          }
        case Event.actionCallEnded:
          if (id != null && CallManager.instance.callId == id && CallManager.instance.isActive) {
            CallManager.instance.hangup();
          }
        case Event.actionDidUpdateDevicePushTokenVoip:
          _registerVoip();
        default:
          break;
      }
    });
  }

  /// App was launched by pressing "Accept" while it was closed.
  Future<void> handleLaunchFromCall() async {
    for (final c in await CallKitService.activeCalls()) {
      final accepted = c['accepted'] == true || c['isAccepted'] == true;
      final extra = Map<String, dynamic>.from(c['extra'] as Map? ?? {});
      final id = (c['id'] ?? extra['call_id']) as String?;
      if (accepted && id != null) {
        if (extra['kind'] == 'group') {
          await GroupInviteManager.instance.acceptFromNative(GroupInvite.fromMap(extra));
          return;
        }
        await CallManager.instance.acceptFromNative(_incomingFrom(id, c, extra));
        return;
      }
    }
  }

  IncomingCall _incomingFrom(String id, Map<String, dynamic> body, Map<String, dynamic> extra) => IncomingCall(
        callId: id,
        type: (extra['call_type'] == 'video' || body['type'] == 1) ? CallType.video : CallType.audio,
        caller: UserSummary(
          id: (extra['caller_id'] ?? '') as String,
          fullName: (extra['caller_name'] ?? body['nameCaller'] ?? '') as String,
          username: (extra['caller_username'] ?? '') as String,
          profileImage: (extra['caller_avatar'] as String?)?.isEmpty == true ? null : extra['caller_avatar'] as String?,
        ),
      );
}
