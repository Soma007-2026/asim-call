DateTime? _d(Object? v) => v == null ? null : DateTime.parse(v as String).toLocal();

/// One row of the chats list.
class Conversation {
  Conversation({
    required this.id,
    required this.isGroup,
    required this.title,
    this.avatar,
    this.otherUserId,
    this.otherStatus,
    this.lastKind,
    this.lastBody,
    this.lastSenderId,
    this.lastAt,
    this.lastDeleted = false,
    this.unread = 0,
    this.pinned = false,
    this.muted = false,
    this.isAdmin = false,
    this.memberCount = 0,
  });

  final String id;
  final bool isGroup;
  final String title;
  final String? avatar;
  final String? otherUserId;
  final String? otherStatus;
  final String? lastKind;
  final String? lastBody;
  final String? lastSenderId;
  final DateTime? lastAt;
  final bool lastDeleted;
  final int unread;
  final bool pinned;
  final bool muted;
  final bool isAdmin;
  final int memberCount;

  factory Conversation.fromJson(Map<String, dynamic> j) => Conversation(
        id: j['id'] as String,
        isGroup: j['kind'] == 'group',
        title: (j['title'] ?? '') as String,
        avatar: j['avatar'] as String?,
        otherUserId: j['other_user_id'] as String?,
        otherStatus: j['other_status'] as String?,
        lastKind: j['last_kind'] as String?,
        lastBody: j['last_body'] as String?,
        lastSenderId: j['last_sender_id'] as String?,
        lastAt: _d(j['last_at']),
        lastDeleted: (j['last_deleted'] ?? false) as bool,
        unread: (j['unread'] ?? 0) as int,
        pinned: j['pinned_at'] != null,
        muted: (j['muted'] ?? false) as bool,
        isAdmin: j['role'] == 'admin',
        memberCount: (j['member_count'] ?? 0) as int,
      );
}

/// Header data of an open conversation, including the read / delivered
/// cursors of the other members (used for the ✓ / ✓✓ / blue ✓✓ marks).
class ConversationInfo {
  ConversationInfo({
    required this.id,
    required this.isGroup,
    required this.title,
    this.avatar,
    this.otherUserId,
    this.otherStatus,
    this.otherLastSeen,
    this.isAdmin = false,
    this.pinned = false,
    this.muted = false,
    this.memberCount = 0,
    this.othersReadAt,
    this.othersDeliveredAt,
    this.canSend = true,
  });

  final String id;
  final bool isGroup;
  final String title;
  final String? avatar;
  final String? otherUserId;
  final String? otherStatus;
  final DateTime? otherLastSeen;
  final bool isAdmin;
  final bool pinned;
  final bool muted;
  final int memberCount;
  final DateTime? othersReadAt;
  final DateTime? othersDeliveredAt;
  final bool canSend;

  factory ConversationInfo.fromJson(Map<String, dynamic> j) => ConversationInfo(
        id: j['id'] as String,
        isGroup: j['kind'] == 'group',
        title: (j['title'] ?? '') as String,
        avatar: j['avatar'] as String?,
        otherUserId: j['other_user_id'] as String?,
        otherStatus: j['other_status'] as String?,
        otherLastSeen: _d(j['other_last_seen']),
        isAdmin: j['role'] == 'admin',
        pinned: j['pinned_at'] != null,
        muted: (j['muted'] ?? false) as bool,
        memberCount: (j['member_count'] ?? 0) as int,
        othersReadAt: _d(j['others_read_at']),
        othersDeliveredAt: _d(j['others_delivered_at']),
        canSend: (j['can_send'] ?? true) as bool,
      );
}

enum MessageStatus { sending, sent, delivered, read, failed }

class ChatMessage {
  ChatMessage({
    required this.id,
    required this.conversationId,
    this.senderId,
    this.senderName,
    required this.kind,
    this.body,
    this.mediaPath,
    this.mediaName,
    this.mediaSize,
    this.mediaMime,
    this.durationMs,
    this.latitude,
    this.longitude,
    this.replyTo,
    this.replyKind,
    this.replyBody,
    this.replySenderName,
    this.forwarded = false,
    this.deleted = false,
    required this.createdAt,
    this.localStatus,
    this.localFilePath,
  });

  final String id;
  final String conversationId;
  final String? senderId;
  final String? senderName;
  final String kind; // text image video file audio location system
  final String? body;
  final String? mediaPath;
  final String? mediaName;
  final int? mediaSize;
  final String? mediaMime;
  final int? durationMs;
  final double? latitude;
  final double? longitude;
  final String? replyTo;
  final String? replyKind;
  final String? replyBody;
  final String? replySenderName;
  final bool forwarded;
  final bool deleted;
  final DateTime createdAt;

  /// Set only for messages still being uploaded / sent from this device.
  final MessageStatus? localStatus;
  final String? localFilePath;

  bool get isMedia => kind == 'image' || kind == 'video' || kind == 'file' || kind == 'audio';

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
        id: j['id'] as String,
        conversationId: j['conversation_id'] as String,
        senderId: j['sender_id'] as String?,
        senderName: j['sender_name'] as String?,
        kind: (j['kind'] ?? 'text') as String,
        body: j['body'] as String?,
        mediaPath: j['media_path'] as String?,
        mediaName: j['media_name'] as String?,
        mediaSize: (j['media_size'] as num?)?.toInt(),
        mediaMime: j['media_mime'] as String?,
        durationMs: (j['duration_ms'] as num?)?.toInt(),
        latitude: (j['latitude'] as num?)?.toDouble(),
        longitude: (j['longitude'] as num?)?.toDouble(),
        replyTo: j['reply_to'] as String?,
        replyKind: j['reply_kind'] as String?,
        replyBody: j['reply_body'] as String?,
        replySenderName: j['reply_sender_name'] as String?,
        forwarded: (j['forwarded'] ?? false) as bool,
        deleted: (j['deleted'] ?? (j['deleted_at'] != null)) as bool,
        createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
      );

  ChatMessage copyWith({MessageStatus? localStatus}) => ChatMessage(
        id: id,
        conversationId: conversationId,
        senderId: senderId,
        senderName: senderName,
        kind: kind,
        body: body,
        mediaPath: mediaPath,
        mediaName: mediaName,
        mediaSize: mediaSize,
        mediaMime: mediaMime,
        durationMs: durationMs,
        latitude: latitude,
        longitude: longitude,
        replyTo: replyTo,
        replyKind: replyKind,
        replyBody: replyBody,
        replySenderName: replySenderName,
        forwarded: forwarded,
        deleted: deleted,
        createdAt: createdAt,
        localStatus: localStatus,
        localFilePath: localFilePath,
      );
}

class ChatMember {
  ChatMember({
    required this.userId,
    required this.fullName,
    required this.username,
    this.profileImage,
    required this.isAdmin,
    required this.status,
  });
  final String userId;
  final String fullName;
  final String username;
  final String? profileImage;
  final bool isAdmin;
  final String status;

  factory ChatMember.fromJson(Map<String, dynamic> j) => ChatMember(
        userId: j['user_id'] as String,
        fullName: (j['full_name'] ?? '') as String,
        username: (j['username'] ?? '') as String,
        profileImage: j['profile_image'] as String?,
        isAdmin: j['role'] == 'admin',
        status: (j['status'] ?? 'offline') as String,
      );
}

class MessageHit {
  MessageHit({
    required this.id,
    required this.conversationId,
    required this.conversationTitle,
    this.senderName,
    required this.body,
    required this.createdAt,
  });
  final String id;
  final String conversationId;
  final String conversationTitle;
  final String? senderName;
  final String body;
  final DateTime createdAt;

  factory MessageHit.fromJson(Map<String, dynamic> j) => MessageHit(
        id: j['id'] as String,
        conversationId: j['conversation_id'] as String,
        conversationTitle: (j['conversation_title'] ?? '') as String,
        senderName: j['sender_name'] as String?,
        body: (j['body'] ?? '') as String,
        createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
      );
}
