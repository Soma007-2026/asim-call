import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'call_manager.dart';
import 'group_call_manager.dart';
import 'group_invite_manager.dart';

/// Every sound of a call, driven only by the call state, so a sound can never
/// outlive the state it belongs to:
///
///  * incoming ringtone + vibration (Android, app in front) → native
///    CallRinger: the phone's own ringtone, silent / vibrate / Do Not
///    Disturb respected. Otherwise CallKit (iOS) or the full-screen call
///    notification (Android) rings.
///  * outgoing ringback tone → local file (assets/sounds/ringback.wav), played
///    from the moment the call is placed until it is answered, rejected,
///    cancelled or times out. It never depends on audio from the other side.
///  * group call: ringback for the person who started it until someone joins.
///  * a short "call ended" tone.
///
/// The ringback plays on the voice-call stream (earpiece, speaker or
/// Bluetooth headset, like the call itself; the call volume keys change it).
class CallSounds with WidgetsBindingObserver {
  CallSounds._();
  static final instance = CallSounds._();

  static const _channel = MethodChannel('asimcall/call');

  final _ringback = AudioPlayer(playerId: 'asimcall_ringback');
  final _effects = AudioPlayer(playerId: 'asimcall_effects');

  bool _started = false;
  bool _ringbackOn = false;
  bool _ringingOn = false;
  bool? _ringbackSpeaker;
  CallPhase _lastPhase = CallPhase.idle;
  bool _syncing = false, _again = false;

  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _ringback.setReleaseMode(ReleaseMode.loop);
    _effects.setReleaseMode(ReleaseMode.stop);
    CallManager.instance.addListener(_sync);
    GroupCallManager.instance.addListener(_sync);
    GroupInviteManager.instance.addListener(_sync);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Screen locked or app left while ringing in-app: let the full-screen
    // call notification take over so the call can still be answered.
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      CallManager.instance.moveRingingToNative();
      GroupInviteManager.instance.moveRingingToNative();
    }
  }

  /// Serialised: state changes come quickly, audio calls are async.
  Future<void> _sync() async {
    if (_syncing) {
      _again = true;
      return;
    }
    _syncing = true;
    try {
      do {
        _again = false;
        await _apply();
      } while (_again);
    } finally {
      _syncing = false;
    }
  }

  Future<void> _apply() async {
    final m = CallManager.instance;
    final g = GroupCallManager.instance;
    final inv = GroupInviteManager.instance;

    final wantRinging = (m.phase == CallPhase.incomingRinging && m.ringInApp) ||
        (inv.current != null && inv.ringInApp && !m.isActive);
    final wantRingback = (m.outgoing && m.phase == CallPhase.outgoingRinging) || g.waitingForOthers;
    final speaker = m.isActive ? m.speakerOn : g.speakerOn;

    // A call that was going on (or ringing out) just ended.
    final endedNow = m.phase == CallPhase.ended &&
        _lastPhase != CallPhase.ended &&
        (_lastPhase == CallPhase.connected ||
            _lastPhase == CallPhase.reconnecting ||
            _lastPhase == CallPhase.outgoingRinging);
    _lastPhase = m.phase;

    if (wantRinging != _ringingOn) {
      _ringingOn = wantRinging;
      await _native(wantRinging ? 'startRinging' : 'stopRinging');
    }

    if (wantRingback && (!_ringbackOn || _ringbackSpeaker != speaker)) {
      _ringbackOn = true;
      _ringbackSpeaker = speaker;
      await _play(_ringback, 'sounds/ringback.wav', speaker: speaker, volume: 0.8);
    } else if (!wantRingback && _ringbackOn) {
      _ringbackOn = false;
      _ringbackSpeaker = null;
      await _stop(_ringback);
    }

    if (endedNow) await _play(_effects, 'sounds/call_end.wav', speaker: speaker, volume: 0.7);
  }

  Future<void> _native(String method) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod(method);
    } catch (e) {
      debugPrint('$method: $e');
    }
  }

  AudioContext _context(bool speaker) => AudioContext(
        android: AudioContextAndroid(
          isSpeakerphoneOn: speaker,
          stayAwake: false,
          contentType: AndroidContentType.sonification,
          usageType: AndroidUsageType.voiceCommunicationSignalling,
          // The call (WebRTC) owns audio focus; the tones only join it.
          audioFocus: AndroidAudioFocus.none,
          audioMode: AndroidAudioMode.inCommunication,
        ),
        iOS: AudioContextIOS(
          // Same category as the call itself, so the tone and the call share
          // one audio session (earpiece / speaker / Bluetooth).
          category: AVAudioSessionCategory.playAndRecord,
          options: {
            AVAudioSessionOptions.allowBluetooth,
            AVAudioSessionOptions.allowBluetoothA2DP,
            AVAudioSessionOptions.mixWithOthers,
            if (speaker) AVAudioSessionOptions.defaultToSpeaker,
          },
        ),
      );

  Future<void> _play(AudioPlayer p, String asset, {required bool speaker, required double volume}) async {
    try {
      await p.stop();
      await p.setAudioContext(_context(speaker));
      await p.setVolume(volume);
      await p.play(AssetSource(asset));
    } catch (e) {
      debugPrint('play $asset: $e');
    }
  }

  Future<void> _stop(AudioPlayer p) async {
    try {
      await p.stop();
    } catch (e) {
      debugPrint('stop sound: $e');
    }
  }
}
