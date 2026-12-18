import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/errors.dart';
import '../core/router.dart';
import '../data/models.dart';
import '../data/repositories.dart';
import 'callkit_service.dart';
import 'group_call_manager.dart';

enum CallPhase { idle, outgoingRinging, incomingRinging, connecting, connected, reconnecting, ended }

/// One name for every state a call goes through, shared by the screens and
/// the sounds. The server row (calls.call_status) is the source of truth;
/// this is the phone's view of it.
enum CallState { idle, calling, ringing, connecting, connected, rejected, cancelled, missed, ended, timeout }

class IncomingCall {
  IncomingCall({required this.callId, required this.caller, required this.type});
  final String callId;
  final UserSummary caller;
  final CallType type;

  factory IncomingCall.fromPush(Map<String, dynamic> d) => IncomingCall(
        callId: d['call_id'] as String,
        type: callTypeFrom(d['call_type'] as String?),
        caller: UserSummary(
          id: d['caller_id'] as String,
          fullName: (d['caller_name'] ?? '') as String,
          username: (d['caller_username'] ?? '') as String,
          profileImage: (d['caller_avatar'] as String?)?.isEmpty == true ? null : d['caller_avatar'] as String?,
        ),
      );
}

Future<bool> ensureCallPermissions(CallType type) async {
  final perms = [Permission.microphone, if (type == CallType.video) Permission.camera];
  final res = await perms.request();
  return res.values.every((s) => s.isGranted || s.isLimited);
}

/// Owns the single active 1:1 call: signalling through Supabase
/// (Edge Function + Realtime) and media through LiveKit (WebRTC).
class CallManager extends ChangeNotifier {
  CallManager._();
  static final instance = CallManager._();

  final _repo = CallRepository();

  CallPhase phase = CallPhase.idle;
  String? callId;
  UserSummary? peer;
  CallType type = CallType.audio;
  bool outgoing = false;
  String? endReasonKey;

  /// Android with the app in front: the app rings itself (CallRinger). Else
  /// the native call UI (CallKit / full-screen notification) rings.
  bool ringInApp = false;

  Room? room;
  EventsListener<RoomEvent>? _events;
  JoinGrant? _grant;
  RealtimeChannel? _callChannel;
  DateTime? connectedAt;
  Timer? _ticker, _ringTimeout, _peerGoneTimer;
  int _reconnectAttempts = 0;

  bool micEnabled = true;
  bool cameraEnabled = false;
  bool speakerOn = false;
  bool frontCamera = true;

  bool get isActive => phase != CallPhase.idle && phase != CallPhase.ended;

  CallState get state => switch (phase) {
        CallPhase.idle => CallState.idle,
        CallPhase.outgoingRinging => callId == null ? CallState.calling : CallState.ringing,
        CallPhase.incomingRinging => CallState.ringing,
        CallPhase.connecting => CallState.connecting,
        CallPhase.connected || CallPhase.reconnecting => CallState.connected,
        CallPhase.ended => switch (endReasonKey) {
            'call_rejected' => CallState.rejected,
            'call_cancelled' => CallState.cancelled,
            'missed' => CallState.missed,
            'no_answer' => CallState.timeout,
            _ => CallState.ended,
          },
      };
  Duration get elapsed => connectedAt == null ? Duration.zero : DateTime.now().difference(connectedAt!);

  RemoteParticipant? get remote => room?.remoteParticipants.values.firstOrNull;

  VideoTrack? get remoteVideo {
    final pub = remote?.videoTrackPublications
        .where((p) => p.source == TrackSource.camera && p.subscribed && !p.muted)
        .firstOrNull;
    return pub?.track as VideoTrack?;
  }

  VideoTrack? get localVideo {
    final pub = room?.localParticipant?.videoTrackPublications
        .where((p) => p.source == TrackSource.camera && !p.muted)
        .firstOrNull;
    return pub?.track as VideoTrack?;
  }

  bool get remoteMicMuted => remote?.isMuted ?? false;

  // ---------------------------------------------------------- outgoing ---
  Future<void> startCall(UserSummary to, CallType callType) async {
    if (isActive) return;
    if (!await ensureCallPermissions(callType)) throw AppException('permissions');
    _resetState();
    peer = to;
    type = callType;
    outgoing = true;
    phase = CallPhase.outgoingRinging;
    _setDefaults();
    notifyListeners();
    appRouter.push('/call');
    try {
      final (call, grant) = await _repo.start(to.id, callType);
      callId = call.id;
      _watchCallRow(call.id);
      _ringTimeout = Timer(const Duration(seconds: 45), () {
        if (phase == CallPhase.outgoingRinging) hangup(reasonKey: 'no_answer');
      });
      await _connect(grant);
    } catch (e) {
      _finish(errorKey(e));
    }
  }

  // ---------------------------------------------------------- incoming ---
  /// From Realtime (app open), FCM (Android) or CallKit/PushKit (iOS).
  void onIncoming(IncomingCall c, {bool showNative = true, bool openScreen = true}) {
    if (callId == c.callId && isActive) return; // duplicate signal
    if (isActive) return; // already in a call (server also marks busy)
    _resetState();
    callId = c.callId;
    peer = c.caller;
    type = c.type;
    outgoing = false;
    phase = CallPhase.incomingRinging;
    _setDefaults();
    _watchCallRow(c.callId);
    _ringTimeout = Timer(const Duration(seconds: 50), () {
      if (phase == CallPhase.incomingRinging) _finish('missed');
    });
    // Android, app in front: our own screen + CallRinger (one ringtone, not
    // two). Otherwise CallKit (iOS) / the full-screen notification (Android)
    // shows the call and rings with the system's ringtone and vibration.
    final foreground = WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    ringInApp = showNative && Platform.isAndroid && foreground;
    if (showNative && !ringInApp) _showNative(c);
    notifyListeners();
    if (openScreen) appRouter.push('/call/incoming');
  }

  void _showNative(IncomingCall c) {
    CallKitService.showIncoming(
      callId: c.callId,
      callerName: c.caller.fullName,
      callerUsername: c.caller.username,
      avatar: c.caller.profileImage,
      isVideo: c.type == CallType.video,
      extra: {
        'call_id': c.callId,
        'caller_id': c.caller.id,
        'caller_name': c.caller.fullName,
        'caller_username': c.caller.username,
        'caller_avatar': c.caller.profileImage ?? '',
        'call_type': c.type.name,
      },
    );
  }

  /// The app went to the background (or the screen locked) while ringing
  /// in-app: hand the ringing to the full-screen call notification.
  void moveRingingToNative() {
    final id = callId;
    final p = peer;
    if (!ringInApp || phase != CallPhase.incomingRinging || id == null || p == null) return;
    ringInApp = false;
    _showNative(IncomingCall(callId: id, caller: p, type: type));
    notifyListeners();
  }

  Future<void> accept() async {
    final id = callId;
    if (id == null || phase != CallPhase.incomingRinging) return;
    _ringTimeout?.cancel();
    phase = CallPhase.connecting;
    notifyListeners();
    if (!await ensureCallPermissions(type)) {
      await reject();
      throw AppException('permissions');
    }
    try {
      final (_, grant) = await _repo.accept(id);
      await CallKitService.setConnected(id);
      await _connect(grant);
    } catch (e) {
      await CallKitService.end(id);
      _finish(errorKey(e));
    }
  }

  /// Accept pressed on the native UI (possibly while the app was closed).
  Future<void> acceptFromNative(IncomingCall c) async {
    if (callId != c.callId || !isActive) {
      onIncoming(c, showNative: false, openScreen: false);
    }
    _navigateToCall();
    await accept();
  }

  Future<void> reject() async {
    final id = callId;
    if (id == null) return;
    _finish('call_rejected');
    try {
      await _repo.reject(id);
    } catch (e) {
      debugPrint('reject: $e');
    }
  }

  Future<void> hangup({String reasonKey = 'call_ended'}) async {
    final id = callId;
    _finish(reasonKey);
    if (id != null) {
      try {
        await _repo.end(id);
      } catch (e) {
        debugPrint('end: $e');
      }
    }
  }

  /// "call_ended" push / native decline.
  void onRemoteEnded(String id, String reason) {
    if (id != callId || !isActive) {
      CallKitService.end(id);
      return;
    }
    if (phase == CallPhase.connected || phase == CallPhase.reconnecting) {
      // the push may beat the realtime update when the call became a group call
      sb.from('calls').select('upgraded_room_id').eq('id', id).maybeSingle().then((row) {
        final upgraded = row?['upgraded_room_id'] as String?;
        if (upgraded != null) {
          _switchToGroup(upgraded);
        } else if (callId == id) {
          _finish(_reasonKeyFor(reason));
        }
      }).catchError((Object _) {
        if (callId == id) _finish(_reasonKeyFor(reason));
      });
      return;
    }
    _finish(_reasonKeyFor(reason));
  }

  // ---------------------------------------------------------- controls ---
  Future<void> toggleMic() async {
    micEnabled = !micEnabled;
    await room?.localParticipant?.setMicrophoneEnabled(micEnabled);
    notifyListeners();
  }

  Future<void> toggleCamera() async {
    if (!cameraEnabled && !await Permission.camera.request().isGranted) return;
    cameraEnabled = !cameraEnabled;
    await room?.localParticipant?.setCameraEnabled(cameraEnabled,
        cameraCaptureOptions: CameraCaptureOptions(
            cameraPosition: frontCamera ? CameraPosition.front : CameraPosition.back));
    notifyListeners();
  }

  Future<void> flipCamera() async {
    final track = room?.localParticipant?.videoTrackPublications.firstOrNull?.track;
    if (track is LocalVideoTrack) {
      frontCamera = !frontCamera;
      await track.setCameraPosition(frontCamera ? CameraPosition.front : CameraPosition.back);
      notifyListeners();
    }
  }

  Future<void> toggleSpeaker() => setSpeaker(!speakerOn);

  Future<void> setSpeaker(bool on) async {
    speakerOn = on;
    await _applySpeaker();
    notifyListeners();
  }

  // ------------------------------------------------ add participants ---
  bool _switching = false;

  /// Turns this 1:1 call into a group call: the server creates a room with
  /// both of us plus [userIds] invited, ends the 1:1 call and records which
  /// room replaced it, so the other side follows automatically.
  Future<void> addParticipants(List<String> userIds, {required String name}) async {
    final id = callId;
    if (id == null || phase != CallPhase.connected) return;
    final r = await sb.rpc('upgrade_call', params: {'p_call_id': id, 'p_name': name, 'p_invitees': userIds});
    final row = Map<String, dynamic>.from((r is List ? r.first : r) as Map);
    await _switchToGroup(row['id'] as String);
  }

  Future<void> _switchToGroup(String roomId) async {
    if (_switching) return;
    _switching = true;
    final groupType = (type == CallType.video || cameraEnabled) ? CallType.video : CallType.audio;
    final id = callId;
    try {
      if (id != null) CallKitService.end(id);
      _ringTimeout?.cancel();
      _peerGoneTimer?.cancel();
      _ticker?.cancel();
      _ticker = null;
      await _callChannel?.unsubscribe();
      _callChannel = null;
      await _disposeRoom();
      WakelockPlus.disable();
      _resetState(); // the 1:1 call screen closes itself, without an "ended" page
      notifyListeners();
      await GroupCallManager.instance.join(roomId, type: groupType);
      appRouter.push('/group/call');
    } catch (e) {
      debugPrint('switch to group: $e');
    } finally {
      _switching = false;
    }
  }

  // ----------------------------------------------------------- internals ---
  void _setDefaults() {
    micEnabled = true;
    cameraEnabled = type == CallType.video;
    speakerOn = type == CallType.video;
    frontCamera = true;
  }

  Future<void> _applySpeaker() async {
    try {
      await Hardware.instance.setSpeakerphoneOn(speakerOn);
    } catch (e) {
      debugPrint('speaker: $e');
    }
  }

  void _watchCallRow(String id) {
    _callChannel?.unsubscribe();
    _callChannel = sb
        .channel('call-$id')
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'calls',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'id', value: id),
          callback: (payload) {
            final status = payload.newRecord['call_status'] as String?;
            if (status == null || callId != id) return;
            final upgraded = payload.newRecord['upgraded_room_id'] as String?;
            if (upgraded != null) {
              _switchToGroup(upgraded);
              return;
            }
            switch (status) {
              case 'accepted':
                if (outgoing && phase == CallPhase.outgoingRinging) {
                  _ringTimeout?.cancel();
                  phase = CallPhase.connecting;
                  if (room?.remoteParticipants.isNotEmpty ?? false) _markConnected();
                  notifyListeners();
                } else if (!outgoing && phase == CallPhase.incomingRinging) {
                  // answered on another device of mine
                  _finish('call_ended');
                }
              case 'rejected' || 'missed' || 'cancelled' || 'ended' || 'failed':
                if (isActive) _finish(_reasonKeyFor(status));
            }
          },
        )
        .subscribe();
  }

  String _reasonKeyFor(String status) => switch (status) {
        'rejected' => outgoing ? 'call_rejected' : 'call_ended',
        'missed' => outgoing ? 'no_answer' : 'missed',
        'cancelled' => 'call_cancelled',
        'answered_elsewhere' => 'call_ended',
        _ => 'call_ended',
      };

  Future<void> _connect(JoinGrant grant) async {
    _grant = grant;
    final r = Room(
      roomOptions: RoomOptions(
        adaptiveStream: true,
        dynacast: true,
        defaultCameraCaptureOptions: CameraCaptureOptions(
          cameraPosition: CameraPosition.front,
          params: VideoParametersPresets.h720_169,
        ),
        defaultAudioCaptureOptions: const AudioCaptureOptions(
          noiseSuppression: true,
          echoCancellation: true,
          autoGainControl: true,
        ),
      ),
    );
    room = r;
    _events = r.createListener()
      ..on<ParticipantConnectedEvent>((_) {
        _peerGoneTimer?.cancel();
        // the callee only joins the LiveKit room after accepting
        if (phase == CallPhase.connecting || phase == CallPhase.outgoingRinging) _markConnected();
        notifyListeners();
      })
      ..on<ParticipantDisconnectedEvent>((_) {
        // give the peer time to come back (network switch, tunnel…)
        _peerGoneTimer?.cancel();
        _peerGoneTimer = Timer(const Duration(seconds: 20), () {
          if (isActive && (room?.remoteParticipants.isEmpty ?? true)) hangup(reasonKey: 'peer_left');
        });
        notifyListeners();
      })
      ..on<RoomReconnectingEvent>((_) {
        if (phase == CallPhase.connected) phase = CallPhase.reconnecting;
        notifyListeners();
      })
      ..on<RoomReconnectedEvent>((_) {
        if (phase == CallPhase.reconnecting) phase = CallPhase.connected;
        notifyListeners();
      })
      ..on<RoomDisconnectedEvent>((e) => _onDisconnected(e.reason))
      ..on<TrackSubscribedEvent>((_) => notifyListeners())
      ..on<TrackUnsubscribedEvent>((_) => notifyListeners())
      ..on<TrackMutedEvent>((_) => notifyListeners())
      ..on<TrackUnmutedEvent>((_) => notifyListeners())
      ..on<LocalTrackPublishedEvent>((_) => notifyListeners());

    await r.connect(grant.url, grant.token);
    await r.localParticipant?.setMicrophoneEnabled(micEnabled);
    if (cameraEnabled) await r.localParticipant?.setCameraEnabled(true);
    await _applySpeaker();
    WakelockPlus.enable();
    if (!outgoing && phase == CallPhase.connecting && r.remoteParticipants.isNotEmpty) _markConnected();
    notifyListeners();
  }

  Future<void> _onDisconnected(DisconnectReason? reason) async {
    if (!isActive) return;
    // Lost the connection for good (not a hang-up): rejoin a few times.
    if (_grant != null && _reconnectAttempts < 3 &&
        reason != DisconnectReason.clientInitiated &&
        reason != DisconnectReason.roomDeleted &&
        reason != DisconnectReason.participantRemoved) {
      _reconnectAttempts++;
      phase = CallPhase.reconnecting;
      notifyListeners();
      await Future<void>.delayed(Duration(seconds: 2 * _reconnectAttempts));
      if (!isActive) return;
      try {
        await _disposeRoom();
        await _connect(_grant!);
        phase = (room?.remoteParticipants.isNotEmpty ?? false) ? CallPhase.connected : CallPhase.connecting;
        notifyListeners();
        return;
      } catch (e) {
        debugPrint('rejoin failed: $e');
        return _onDisconnected(reason);
      }
    }
    hangup(reasonKey: reason == DisconnectReason.roomDeleted ? 'call_ended' : 'connection_lost');
  }

  void _markConnected() {
    _ringTimeout?.cancel();
    phase = CallPhase.connected;
    connectedAt ??= DateTime.now();
    _reconnectAttempts = 0;
    _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) => notifyListeners());
    if (callId != null) CallKitService.setConnected(callId!);
  }

  void _navigateToCall() {
    final ctx = rootNavigatorKey.currentContext;
    if (ctx == null) return;
    final loc = appRouter.routerDelegate.currentConfiguration.uri.path;
    if (loc == '/call/incoming') {
      appRouter.pushReplacement('/call');
    } else if (loc != '/call') {
      appRouter.push('/call');
    }
  }

  void _finish(String reasonKey) {
    if (phase == CallPhase.ended || phase == CallPhase.idle) {
      if (callId != null) CallKitService.end(callId!);
      return;
    }
    endReasonKey = reasonKey;
    phase = CallPhase.ended;
    final id = callId;
    if (id != null) CallKitService.end(id);
    _ringTimeout?.cancel();
    _peerGoneTimer?.cancel();
    _ticker?.cancel();
    _ticker = null;
    _callChannel?.unsubscribe();
    _callChannel = null;
    _disposeRoom();
    WakelockPlus.disable();
    notifyListeners();
    // Screen shows the reason briefly, then closes.
    Future<void>.delayed(const Duration(milliseconds: 1600), () {
      if (phase == CallPhase.ended && callId == id) {
        _resetState();
        notifyListeners();
      }
    });
  }

  Future<void> _disposeRoom() async {
    final r = room;
    room = null;
    await _events?.dispose();
    _events = null;
    if (r != null) {
      try {
        await r.disconnect();
      } catch (_) {}
      await r.dispose();
    }
  }

  void _resetState() {
    phase = CallPhase.idle;
    ringInApp = false;
    callId = null;
    peer = null;
    endReasonKey = null;
    connectedAt = null;
    _grant = null;
    _reconnectAttempts = 0;
  }
}

final callManagerProvider = ChangeNotifierProvider<CallManager>((_) => CallManager.instance);

/// Widget helper so screens can close themselves when the call is over.
void popWhenIdle(BuildContext context, CallManager m) {
  if (m.phase == CallPhase.idle && context.mounted && Navigator.of(context).canPop()) {
    Navigator.of(context).pop();
  }
}
