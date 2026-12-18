import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/errors.dart';
import '../data/models.dart';
import '../data/repositories.dart';
import 'call_manager.dart' show ensureCallPermissions;

enum GroupPhase { idle, connecting, connected, reconnecting, ended }

/// One tile in the group grid (local user or a remote participant).
class GroupTile {
  GroupTile({
    required this.userId,
    required this.name,
    this.avatar,
    required this.isLocal,
    required this.micOn,
    required this.cameraOn,
    required this.speaking,
    this.video,
    required this.isAdmin,
    required this.mutedByAdmin,
  });
  final String userId;
  final String name;
  final String? avatar;
  final bool isLocal;
  final bool micOn;
  final bool cameraOn;
  final bool speaking;
  final VideoTrack? video;
  final bool isAdmin;
  final bool mutedByAdmin;
}

class GroupCallManager extends ChangeNotifier {
  GroupCallManager._();
  static final instance = GroupCallManager._();

  final _repo = RoomRepository();

  GroupPhase phase = GroupPhase.idle;
  RoomInfo? info;
  String? endReasonKey;
  String? _inviteToken;
  Room? room;
  EventsListener<RoomEvent>? _events;
  RealtimeChannel? _channel;
  Timer? _heartbeat, _ticker;
  DateTime? joinedAt;
  int _reconnects = 0;

  List<RoomMember> members = [];
  bool micEnabled = true;
  bool cameraEnabled = false;
  bool speakerOn = true;
  bool frontCamera = true;
  /// One-shot message for the UI (muted by admin, you are admin…).
  final notices = StreamController<String>.broadcast();

  bool get isActive => phase != GroupPhase.idle && phase != GroupPhase.ended;
  bool get amAdmin => info?.adminId == currentUserId;

  /// The person who started the call is alone in it, shortly after starting:
  /// they hear a ringback tone until the first invitee joins (45 s at most).
  bool get waitingForOthers {
    final r = room;
    final since = joinedAt;
    return phase == GroupPhase.connected &&
        r != null &&
        r.remoteParticipants.isEmpty &&
        info?.creatorId == currentUserId &&
        since != null &&
        DateTime.now().difference(since).inSeconds < 45;
  }
  Duration get elapsed => joinedAt == null ? Duration.zero : DateTime.now().difference(joinedAt!);
  int get participantCount => (room?.remoteParticipants.length ?? 0) + (room == null ? 0 : 1);

  List<GroupTile> get tiles {
    final r = room;
    if (r == null) return [];
    final byId = {for (final m in members) m.userId: m};
    final out = <GroupTile>[];
    final lp = r.localParticipant;
    if (lp != null) {
      out.add(GroupTile(
        userId: lp.identity,
        name: lp.name,
        avatar: _avatarOf(lp.metadata),
        isLocal: true,
        micOn: micEnabled,
        cameraOn: cameraEnabled,
        speaking: lp.isSpeaking,
        video: _videoOf(lp),
        isAdmin: info?.adminId == lp.identity,
        mutedByAdmin: byId[lp.identity]?.mutedByAdmin ?? false,
      ));
    }
    for (final p in r.remoteParticipants.values) {
      out.add(GroupTile(
        userId: p.identity,
        name: p.name.isEmpty ? (byId[p.identity]?.fullName ?? '') : p.name,
        avatar: _avatarOf(p.metadata) ?? byId[p.identity]?.profileImage,
        isLocal: false,
        micOn: !p.isMuted && p.audioTrackPublications.isNotEmpty,
        cameraOn: _videoOf(p) != null,
        speaking: p.isSpeaking,
        video: _videoOf(p),
        isAdmin: info?.adminId == p.identity,
        mutedByAdmin: byId[p.identity]?.mutedByAdmin ?? false,
      ));
    }
    return out;
  }

  static String? _avatarOf(String? metadata) {
    if (metadata == null || metadata.isEmpty) return null;
    try {
      final a = (jsonDecode(metadata) as Map)['avatar'];
      return a is String && a.isNotEmpty ? a : null;
    } catch (_) {
      return null;
    }
  }

  static VideoTrack? _videoOf(Participant p) {
    final pub = p.videoTrackPublications
        .where((t) => t.source == TrackSource.camera && !t.muted && (p is LocalParticipant || t.subscribed))
        .firstOrNull;
    return pub?.track as VideoTrack?;
  }

  // -------------------------------------------------------------- join ---
  /// Throws AppException('room_full') when the server refuses the 11th person.
  Future<void> join(String roomId, {String? inviteToken, required CallType type}) async {
    if (isActive) {
      if (info?.id == roomId) return;
      await leave();
    }
    if (!await ensureCallPermissions(type)) throw AppException('permissions');
    phase = GroupPhase.connecting;
    endReasonKey = null;
    _inviteToken = inviteToken;
    cameraEnabled = type == CallType.video;
    micEnabled = true;
    speakerOn = true;
    frontCamera = true;
    notifyListeners();
    try {
      final (room, grant) = await _repo.join(roomId, inviteToken: inviteToken);
      info = room;
      await _connect(grant);
      joinedAt = DateTime.now();
      phase = GroupPhase.connected;
      _startHeartbeat();
      _watchParticipants(roomId);
      await refreshMembers();
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) => notifyListeners());
      WakelockPlus.enable();
      notifyListeners();
    } catch (e) {
      await _teardown();
      phase = GroupPhase.idle;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> _connect(JoinGrant grant) async {
    final r = Room(
      roomOptions: RoomOptions(
        adaptiveStream: true,
        dynacast: true,
        defaultCameraCaptureOptions: const CameraCaptureOptions(
          cameraPosition: CameraPosition.front,
          params: VideoParametersPresets.h540_169,
        ),
        defaultVideoPublishOptions: const VideoPublishOptions(simulcast: true),
        defaultAudioCaptureOptions: const AudioCaptureOptions(
          noiseSuppression: true,
          echoCancellation: true,
          autoGainControl: true,
        ),
      ),
    );
    room = r;
    r.addListener(_onRoomChanged);
    _events = r.createListener()
      ..on<ParticipantConnectedEvent>((_) => refreshMembers())
      ..on<ParticipantDisconnectedEvent>((_) => refreshMembers())
      ..on<RoomReconnectingEvent>((_) {
        phase = GroupPhase.reconnecting;
        notifyListeners();
      })
      ..on<RoomReconnectedEvent>((_) {
        phase = GroupPhase.connected;
        notifyListeners();
      })
      ..on<TrackMutedEvent>((e) {
        // the server muted my microphone (admin action)
        if (e.participant is LocalParticipant && e.publication.source == TrackSource.microphone && micEnabled) {
          micEnabled = false;
          notices.add('muted_by_admin');
        }
        notifyListeners();
      })
      ..on<RoomDisconnectedEvent>((e) => _onDisconnected(e.reason));
    await r.connect(grant.url, grant.token);
    await r.localParticipant?.setMicrophoneEnabled(micEnabled);
    if (cameraEnabled) await r.localParticipant?.setCameraEnabled(true);
    try {
      await Hardware.instance.setSpeakerphoneOn(speakerOn);
    } catch (_) {}
  }

  void _onRoomChanged() => notifyListeners();

  Future<void> _onDisconnected(DisconnectReason? reason) async {
    if (!isActive) return;
    if (reason == DisconnectReason.participantRemoved) return _end('removed_by_admin', callServer: false);
    if (reason == DisconnectReason.roomDeleted) return _end('room_ended_by_admin', callServer: false);
    if (reason == DisconnectReason.clientInitiated) return;
    // network loss: rejoin through the server (seat is kept while heartbeats are fresh)
    if (_reconnects < 4 && info != null) {
      _reconnects++;
      phase = GroupPhase.reconnecting;
      notifyListeners();
      await Future<void>.delayed(Duration(seconds: 2 * _reconnects));
      if (!isActive) return;
      try {
        await _disposeRoom();
        final (room, grant) = await _repo.join(info!.id, inviteToken: _inviteToken);
        info = room;
        await _connect(grant);
        phase = GroupPhase.connected;
        _reconnects = 0;
        notifyListeners();
        return;
      } catch (e) {
        final code = toAppException(e).code;
        if (code == 'room_full' || code == 'room_ended' || code == 'removed_from_room') {
          return _end(errorKey(e), callServer: false);
        }
        return _onDisconnected(reason);
      }
    }
    await _end('connection_lost', callServer: true);
  }

  void _startHeartbeat() {
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(const Duration(seconds: 30), (_) async {
      final id = info?.id;
      if (id == null || !isActive) return;
      try {
        final stillIn = await _repo.heartbeat(id);
        if (!stillIn && isActive) await _end('removed_by_admin', callServer: false);
      } catch (e) {
        debugPrint('heartbeat: $e'); // offline: LiveKit handles reconnection
      }
    });
  }

  void _watchParticipants(String roomId) {
    _channel?.unsubscribe();
    _channel = sb
        .channel('room-$roomId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'group_participants',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'room_id', value: roomId),
          callback: (_) => refreshMembers(),
        )
        .subscribe();
  }

  Future<void> refreshMembers() async {
    final id = info?.id;
    if (id == null) return;
    try {
      final wasAdmin = amAdmin;
      members = await _repo.members(id);
      final fresh = await _repo.get(id);
      if (fresh != null) info = fresh;
      if (!wasAdmin && amAdmin) notices.add('you_are_admin');
      if (fresh?.status == 'ended' && isActive) {
        await _end('room_ended_by_admin', callServer: false);
        return;
      }
      notifyListeners();
    } catch (e) {
      debugPrint('members: $e');
    }
  }

  // ----------------------------------------------------------- controls ---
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
    try {
      await Hardware.instance.setSpeakerphoneOn(speakerOn);
    } catch (_) {}
    notifyListeners();
  }

  // admin (validated again on the server)
  Future<void> muteParticipant(String userId) => _repo.mute(info!.id, userId);
  Future<void> removeParticipant(String userId) async {
    await _repo.remove(info!.id, userId);
    await refreshMembers();
  }

  Future<void> endForAll() async {
    final id = info?.id;
    if (id == null) return;
    await _repo.endForAll(id);
    await _end('call_ended', callServer: false);
  }

  Future<void> leave() => _end('call_ended', callServer: true);

  Future<void> _end(String reasonKey, {required bool callServer}) async {
    if (phase == GroupPhase.ended || phase == GroupPhase.idle) return;
    final id = info?.id;
    endReasonKey = reasonKey;
    phase = GroupPhase.ended;
    notifyListeners();
    await _teardown();
    if (callServer && id != null) {
      try {
        await _repo.leave(id);
      } catch (e) {
        debugPrint('leave: $e');
      }
    }
    notifyListeners();
    Future<void>.delayed(const Duration(milliseconds: 1600), () {
      if (phase == GroupPhase.ended) {
        phase = GroupPhase.idle;
        info = null;
        members = [];
        notifyListeners();
      }
    });
  }

  Future<void> _teardown() async {
    _heartbeat?.cancel();
    _ticker?.cancel();
    _heartbeat = null;
    _ticker = null;
    _channel?.unsubscribe();
    _channel = null;
    joinedAt = null;
    _reconnects = 0;
    await _disposeRoom();
    WakelockPlus.disable();
  }

  Future<void> _disposeRoom() async {
    final r = room;
    room = null;
    await _events?.dispose();
    _events = null;
    if (r != null) {
      r.removeListener(_onRoomChanged);
      try {
        await r.disconnect();
      } catch (_) {}
      await r.dispose();
    }
  }
}

final groupCallProvider = ChangeNotifierProvider<GroupCallManager>((_) => GroupCallManager.instance);
