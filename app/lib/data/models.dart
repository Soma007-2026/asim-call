enum CallType { audio, video }

CallType callTypeFrom(String? s) => s == 'video' ? CallType.video : CallType.audio;

DateTime? _date(Object? v) => v == null ? null : DateTime.parse(v as String).toLocal();

String _statusFrom(Map<String, dynamic> j) =>
    (j['status'] as String?) ?? ((j['online_status'] ?? false) == true ? 'online' : 'offline');

/// Public view of another user (email / phone never included).
class UserSummary {
  UserSummary({
    required this.id,
    required this.fullName,
    required this.username,
    this.profileImage,
    this.online = false,
    this.isFriend = false,
    this.isContact = false,
    this.requestStatus,
    this.requestOutgoing = false,
    this.status = 'offline',
    this.lastSeen,
  });

  final String id;
  final String fullName;
  final String username;
  final String? profileImage;
  final bool online;
  final bool isFriend;
  final bool isContact;
  final String? requestStatus; // pending / accepted / declined
  final bool requestOutgoing;

  /// online / offline / busy / in_call — as the server lets me see it.
  final String status;
  final DateTime? lastSeen;

  factory UserSummary.fromJson(Map<String, dynamic> j) => UserSummary(
        id: j['id'] as String,
        fullName: (j['full_name'] ?? '') as String,
        username: (j['username'] ?? '') as String,
        profileImage: j['profile_image'] as String?,
        online: (j['online_status'] ?? false) as bool,
        isFriend: (j['is_friend'] ?? false) as bool,
        isContact: (j['is_contact'] ?? false) as bool,
        requestStatus: j['request_status'] as String?,
        requestOutgoing: (j['request_outgoing'] ?? false) as bool,
        status: _statusFrom(j),
        lastSeen: _date(j['last_seen']),
      );
}

class UserProfile extends UserSummary {
  UserProfile({
    required super.id,
    required super.fullName,
    required super.username,
    super.profileImage,
    super.online,
    super.isFriend,
    super.isContact,
    super.requestStatus,
    super.requestOutgoing,
    super.status,
    super.lastSeen,
    this.isBlocked = false,
    this.requestId,
    this.phone,
    this.email,
  });
  final bool isBlocked;
  final String? requestId;

  /// Only present when the owner's privacy settings allow me to see them.
  final String? phone;
  final String? email;

  factory UserProfile.fromJson(Map<String, dynamic> j) => UserProfile(
        id: j['id'] as String,
        fullName: (j['full_name'] ?? '') as String,
        username: (j['username'] ?? '') as String,
        profileImage: j['profile_image'] as String?,
        online: (j['online_status'] ?? false) as bool,
        isFriend: (j['is_friend'] ?? false) as bool,
        isContact: (j['is_contact'] ?? false) as bool,
        requestStatus: j['request_status'] as String?,
        requestOutgoing: (j['request_outgoing'] ?? false) as bool,
        status: _statusFrom(j),
        lastSeen: _date(j['last_seen']),
        isBlocked: (j['is_blocked'] ?? false) as bool,
        requestId: j['request_id'] as String?,
        phone: j['phone'] as String?,
        email: j['email'] as String?,
      );
}

/// The signed-in user's own full row.
class MyProfile {
  MyProfile({
    required this.id,
    required this.fullName,
    required this.username,
    required this.email,
    this.profileImage,
    this.phone,
    required this.showOnlineStatus,
    required this.whoCanCall,
    required this.allowEmailSearch,
    required this.notifyCalls,
    required this.notifySocial,
    this.busy = false,
    this.showLastSeen = 'everyone',
    this.whoSeesAvatar = 'everyone',
    this.showPhone = 'friends',
    this.showEmail = 'nobody',
    this.allowPhoneSearch = true,
    this.contactSyncEnabled = true,
    this.contactAutoSync = true,
  });
  final String id;
  final String fullName;
  final String username;
  final String email;
  final String? profileImage;
  final String? phone;
  final String showOnlineStatus;
  final String whoCanCall;
  final bool allowEmailSearch;
  final bool notifyCalls;
  final bool notifySocial;
  final bool busy;
  final String showLastSeen;
  final String whoSeesAvatar;
  final String showPhone;
  final String showEmail;
  final bool allowPhoneSearch;
  final bool contactSyncEnabled;
  final bool contactAutoSync;

  UserSummary get summary => UserSummary(
      id: id, fullName: fullName, username: username, profileImage: profileImage, online: true, status: busy ? 'busy' : 'online');

  factory MyProfile.fromJson(Map<String, dynamic> j) => MyProfile(
        id: j['id'] as String,
        fullName: j['full_name'] as String,
        username: j['username'] as String,
        email: j['email'] as String,
        profileImage: j['profile_image'] as String?,
        phone: j['phone'] as String?,
        showOnlineStatus: j['show_online_status'] as String,
        whoCanCall: j['who_can_call'] as String,
        allowEmailSearch: j['allow_email_search'] as bool,
        notifyCalls: j['notify_calls'] as bool,
        notifySocial: j['notify_social'] as bool,
        busy: (j['busy'] ?? false) as bool,
        showLastSeen: (j['show_last_seen'] ?? 'everyone') as String,
        whoSeesAvatar: (j['who_sees_avatar'] ?? 'everyone') as String,
        showPhone: (j['show_phone'] ?? 'friends') as String,
        showEmail: (j['show_email'] ?? 'nobody') as String,
        allowPhoneSearch: (j['allow_phone_search'] ?? true) as bool,
        contactSyncEnabled: (j['contact_sync_enabled'] ?? true) as bool,
        contactAutoSync: (j['contact_auto_sync'] ?? true) as bool,
      );
}

class CallRecord {
  CallRecord({
    required this.id,
    required this.callerId,
    required this.receiverId,
    required this.type,
    required this.status,
  });
  final String id;
  final String callerId;
  final String receiverId;
  final CallType type;
  final String status;

  factory CallRecord.fromJson(Map<String, dynamic> j) => CallRecord(
        id: j['id'] as String,
        callerId: j['caller_id'] as String,
        receiverId: j['receiver_id'] as String,
        type: callTypeFrom(j['call_type'] as String?),
        status: j['call_status'] as String,
      );
}

/// What the Edge Function returns when a LiveKit connection is allowed.
class JoinGrant {
  JoinGrant({required this.url, required this.token});
  final String url;
  final String token;
}

class HistoryEntry {
  HistoryEntry({
    required this.id,
    this.callId,
    this.roomId,
    this.roomName,
    required this.direction,
    required this.type,
    required this.result,
    required this.duration,
    required this.createdAt,
    this.peer,
  });
  final String id;
  final String? callId;
  final String? roomId;
  final String? roomName;
  final String direction; // incoming / outgoing / group
  final CallType type;
  final String result; // answered / missed / rejected / cancelled / failed
  final Duration duration;
  final DateTime createdAt;
  final UserSummary? peer;

  factory HistoryEntry.fromJson(Map<String, dynamic> j) => HistoryEntry(
        id: j['id'] as String,
        callId: j['call_id'] as String?,
        roomId: j['room_id'] as String?,
        roomName: j['room_name'] as String?,
        direction: j['direction'] as String,
        type: callTypeFrom(j['call_type'] as String?),
        result: j['call_result'] as String,
        duration: Duration(seconds: (j['duration'] ?? 0) as int),
        createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
        peer: j['peer_id'] == null
            ? null
            : UserSummary(
                id: j['peer_id'] as String,
                fullName: (j['peer_name'] ?? '') as String,
                username: (j['peer_username'] ?? '') as String,
                profileImage: j['peer_image'] as String?,
              ),
      );
}

class RoomInfo {
  RoomInfo({
    required this.id,
    required this.name,
    required this.code,
    required this.type,
    required this.currentParticipants,
    this.maxParticipants = 10,
    this.adminId,
    this.creatorId,
    this.status = 'active',
    this.isAdmin = false,
  });
  final String id;
  final String name;
  final String code;
  final CallType type;
  final int currentParticipants;
  final int maxParticipants;
  final String? adminId;
  final String? creatorId;
  final String status;
  final bool isAdmin;

  factory RoomInfo.fromJson(Map<String, dynamic> j) => RoomInfo(
        id: j['id'] as String,
        name: (j['room_name'] ?? '') as String,
        code: (j['room_code'] ?? '') as String,
        type: callTypeFrom(j['call_type'] as String?),
        currentParticipants: (j['current_participants'] ?? 0) as int,
        maxParticipants: (j['max_participants'] ?? 10) as int,
        adminId: j['admin_id'] as String?,
        creatorId: j['creator_id'] as String?,
        status: (j['room_status'] ?? 'active') as String,
        isAdmin: (j['is_admin'] ?? false) as bool,
      );
}

class RoomInvite {
  RoomInvite({required this.code, required this.token, required this.expiresAt});
  final String code;
  final String token;
  final DateTime expiresAt;

  factory RoomInvite.fromJson(Map<String, dynamic> j) => RoomInvite(
        code: j['room_code'] as String,
        token: j['invite_token'] as String,
        expiresAt: DateTime.parse(j['invite_expires_at'] as String).toLocal(),
      );
}

class RoomPreview {
  RoomPreview({
    required this.id,
    required this.name,
    required this.type,
    required this.current,
    required this.max,
    required this.status,
    required this.creatorName,
    required this.authorized,
  });
  final String id;
  final String name;
  final CallType type;
  final int current;
  final int max;
  final String status;
  final String creatorName;
  final bool authorized;

  factory RoomPreview.fromJson(Map<String, dynamic> j) => RoomPreview(
        id: j['id'] as String,
        name: j['room_name'] as String,
        type: callTypeFrom(j['call_type'] as String?),
        current: (j['current_participants'] ?? 0) as int,
        max: (j['max_participants'] ?? 10) as int,
        status: j['room_status'] as String,
        creatorName: (j['creator_name'] ?? '') as String,
        authorized: (j['authorized'] ?? false) as bool,
      );
}

class RoomMember {
  RoomMember({
    required this.userId,
    required this.fullName,
    required this.username,
    this.profileImage,
    required this.mutedByAdmin,
    required this.isAdmin,
  });
  final String userId;
  final String fullName;
  final String username;
  final String? profileImage;
  final bool mutedByAdmin;
  final bool isAdmin;

  factory RoomMember.fromJson(Map<String, dynamic> j) => RoomMember(
        userId: j['user_id'] as String,
        fullName: (j['full_name'] ?? '') as String,
        username: (j['username'] ?? '') as String,
        profileImage: j['profile_image'] as String?,
        mutedByAdmin: (j['muted_by_admin'] ?? false) as bool,
        isAdmin: (j['is_admin'] ?? false) as bool,
      );
}

class AppNotification {
  AppNotification({
    required this.id,
    required this.type,
    required this.message,
    this.actorId,
    required this.payload,
    required this.read,
    required this.createdAt,
  });
  final String id;
  final String type;
  final String message; // actor's name
  final String? actorId;
  final Map<String, dynamic> payload;
  final bool read;
  final DateTime createdAt;

  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
        id: j['id'] as String,
        type: j['notification_type'] as String,
        message: (j['message'] ?? '') as String,
        actorId: j['actor_id'] as String?,
        payload: Map<String, dynamic>.from((j['payload'] ?? {}) as Map),
        read: (j['read_status'] ?? false) as bool,
        createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
      );
}
