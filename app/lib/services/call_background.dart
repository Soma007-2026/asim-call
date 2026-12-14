import 'dart:io';
import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/l10n.dart';
import '../core/router.dart';
import '../data/models.dart';
import 'call_manager.dart';
import 'group_call_manager.dart';

/// Keeps calls alive when the app is minimised:
///  * Android: a foreground service (microphone / camera) while a call is
///    active, and picture-in-picture when the user leaves the app.
///  * iOS: audio continues through the "audio" + "voip" background modes and
///    CallKit (Info.plist); the camera is paused by the system in the
///    background, so there is no video PiP on iOS.
class CallBackground {
  CallBackground._();
  static final instance = CallBackground._();

  static const _channel = MethodChannel('asimcall/call');

  /// True while the Android activity is in picture-in-picture.
  final inPip = ValueNotifier<bool>(false);

  bool _serviceOn = false;
  String? _serviceKey;
  bool _pipOn = false;
  bool _pipVideo = false;
  bool? _pipSupported;
  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;
    if (Platform.isAndroid) {
      _channel.setMethodCallHandler((call) async {
        switch (call.method) {
          case 'pipChanged':
            inPip.value = call.arguments == true;
          case 'hangup':
            if (CallManager.instance.isActive) await CallManager.instance.hangup();
            if (GroupCallManager.instance.isActive) await GroupCallManager.instance.leave();
        }
        return null;
      });
    }
    CallManager.instance.addListener(_sync);
    GroupCallManager.instance.addListener(_sync);
    _sync();
  }

  Future<bool> pipSupported() async {
    if (!Platform.isAndroid) return false;
    try {
      return _pipSupported ??= await _channel.invokeMethod<bool>('isPipSupported') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// "Minimise" button on the call screen.
  Future<bool> enterPip() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('enterPip') ?? false;
    } catch (_) {
      return false;
    }
  }

  void _sync() {
    if (!Platform.isAndroid) return;
    final one = CallManager.instance;
    final group = GroupCallManager.instance;
    final ctx = rootNavigatorKey.currentContext;
    final strings = ctx != null && ctx.mounted
        ? L10n.of(ctx)
        : L10n(Locale(PlatformDispatcher.instance.locale.languageCode == 'en' ? 'en' : 'ar'));

    // the service runs once media is flowing (not while it is only ringing)
    final oneLive = one.phase == CallPhase.outgoingRinging || one.phase == CallPhase.connecting || one.phase == CallPhase.connected || one.phase == CallPhase.reconnecting;
    final groupLive = group.phase == GroupPhase.connecting || group.phase == GroupPhase.connected || group.phase == GroupPhase.reconnecting;
    final live = oneLive || groupLive;
    final video = oneLive
        ? (one.type == CallType.video || one.cameraEnabled)
        : group.cameraEnabled;
    final title = oneLive ? (one.peer?.fullName ?? 'Asim Call') : (group.info?.name ?? 'Asim Call');
    final text = strings.t(oneLive
        ? (video ? 'ongoing_video_call' : 'ongoing_voice_call')
        : 'ongoing_group_call');

    final key = '$title|$text|$video';
    if (live && (!_serviceOn || _serviceKey != key)) {
      _serviceOn = true;
      _serviceKey = key;
      _channel.invokeMethod('startService', {
        'title': title,
        'text': text,
        'video': video,
        'hangup': strings.t('end'),
      }).catchError((Object _) => null);
    } else if (!live && _serviceOn) {
      _serviceOn = false;
      _serviceKey = null;
      _channel.invokeMethod('stopService').catchError((Object _) => null);
    }

    final pip = live;
    if (pip != _pipOn || video != _pipVideo) {
      _pipOn = pip;
      _pipVideo = video;
      _channel.invokeMethod('setPipEnabled', {'enabled': pip, 'video': video}).catchError((Object _) => null);
    }
  }
}
