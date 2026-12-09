import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';

/// Native incoming-call UI:
///  * iOS: CallKit (lock screen / background). Calls arriving while the app
///    is closed are reported from PushKit in AppDelegate.swift.
///  * Android: full-screen incoming-call notification with ringtone, shown
///    from the FCM background handler even when the app is closed.
class CallKitService {
  static Future<void> showIncoming({
    required String callId,
    required String callerName,
    required String callerUsername,
    required String? avatar,
    required bool isVideo,
    required Map<String, dynamic> extra,
    bool arabic = false,
  }) async {
    final params = CallKitParams(
      id: callId,
      nameCaller: callerName,
      appName: 'Asim Call',
      avatar: (avatar ?? '').isEmpty ? null : avatar,
      handle: '@$callerUsername',
      type: isVideo ? 1 : 0,
      duration: 45000,
      textAccept: arabic ? 'قبول' : 'Accept',
      textDecline: arabic ? 'رفض' : 'Decline',
      missedCallNotification: NotificationParams(
        showNotification: true,
        isShowCallback: false,
        subtitle: arabic ? 'مكالمة فائتة' : 'Missed call',
      ),
      extra: extra,
      android: const AndroidParams(
        isCustomNotification: true,
        isShowLogo: false,
        ringtonePath: 'system_ringtone_default',
        backgroundColor: '#1E5BFF',
        actionColor: '#22C55E',
        textColor: '#FFFFFF',
        incomingCallNotificationChannelName: 'Incoming calls',
        missedCallNotificationChannelName: 'Missed calls',
        isShowFullLockedScreen: true,
      ),
      ios: IOSParams(
        iconName: 'CallKitLogo',
        handleType: 'generic',
        supportsVideo: true,
        maximumCallGroups: 1,
        maximumCallsPerCallGroup: 1,
        audioSessionMode: 'default',
        audioSessionActive: true,
        audioSessionPreferredSampleRate: 44100.0,
        audioSessionPreferredIOBufferDuration: 0.005,
        supportsDTMF: false,
        supportsHolding: false,
        supportsGrouping: false,
        supportsUngrouping: false,
        ringtonePath: 'system_ringtone_default',
      ),
    );
    await FlutterCallkitIncoming.showCallkitIncoming(params);
  }

  static Future<void> setConnected(String id) async {
    try {
      await FlutterCallkitIncoming.setCallConnected(id);
    } catch (e) {
      debugPrint('setCallConnected: $e');
    }
  }

  static Future<void> end(String id) async {
    try {
      await FlutterCallkitIncoming.endCall(id);
    } catch (e) {
      debugPrint('endCall: $e');
    }
  }

  static Future<void> endAll() async {
    try {
      await FlutterCallkitIncoming.endAllCalls();
    } catch (_) {}
  }

  static Future<List<Map<String, dynamic>>> activeCalls() async {
    try {
      final list = await FlutterCallkitIncoming.activeCalls();
      if (list is List) {
        return list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      }
    } catch (e) {
      debugPrint('activeCalls: $e');
    }
    return [];
  }

  /// PushKit token (iOS only). Registered by AppDelegate on launch.
  static Future<String?> voipToken() async {
    if (!Platform.isIOS) return null;
    try {
      final t = await FlutterCallkitIncoming.getDevicePushTokenVoIP();
      return (t is String && t.isNotEmpty) ? t : null;
    } catch (_) {
      return null;
    }
  }

  static Stream<CallEvent?> get events => FlutterCallkitIncoming.onEvent;
}
