import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mime/mime.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/errors.dart';
import 'chat_models.dart';
import 'repositories.dart';

const chatBucket = 'chat-media';
const maxChatFileBytes = 50 * 1024 * 1024;

String _randomId() {
  final r = Random.secure();
  return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

/// Chats: everything goes through SECURITY DEFINER functions that check
/// membership and blocking. Media is stored privately in
/// chat-media/<conversation id>/… and read through short-lived signed URLs.
class ChatRepository {
  ChatRepository._();
  static final instance = ChatRepository._();

  final _signed = <String, (String, DateTime)>{};

  Future<List<Conversation>> conversations() async {
    final rows = await sb.rpc('get_conversations') as List;
    return rows.map((e) => Conversation.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  Future<ConversationInfo?> info(String id) async {
    final rows = await sb.rpc('get_conversation', params: {'p_conv': id}) as List;
    return rows.isEmpty ? null : ConversationInfo.fromJson(Map<String, dynamic>.from(rows.first as Map));
  }

  Future<List<ChatMember>> members(String id) async {
    final rows = await sb.rpc('get_conversation_members', params: {'p_conv': id}) as List;
    return rows.map((e) => ChatMember.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  /// Newest first.
  Future<List<ChatMessage>> messages(String id, {DateTime? before, int limit = 50}) async {
    final rows = await sb.rpc('get_messages', params: {
      'p_conv': id,
      'p_before': before?.toUtc().toIso8601String(),
      'p_limit': limit,
    }) as List;
    return rows.map((e) => ChatMessage.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  Future<String> directWith(String userId) async =>
      (await sb.rpc('get_or_create_direct', params: {'target': userId})) as String;

  Future<String> createGroup(String title, List<String> members) async =>
      (await sb.rpc('create_group_chat', params: {'p_title': title, 'p_members': members})) as String;

  Future<void> addMembers(String id, List<String> users) =>
      sb.rpc('add_group_members', params: {'p_conv': id, 'p_members': users});
  Future<void> removeMember(String id, String user) =>
      sb.rpc('remove_group_member', params: {'p_conv': id, 'p_user': user});
  Future<void> leave(String id) => sb.rpc('leave_conversation', params: {'p_conv': id});
  Future<void> rename(String id, String title) => sb.rpc('rename_group', params: {'p_conv': id, 'p_title': title});
  Future<void> pin(String id, bool pin) => sb.rpc('pin_conversation', params: {'p_conv': id, 'p_pin': pin});
  Future<void> mute(String id, bool mute) => sb.rpc('mute_conversation', params: {'p_conv': id, 'p_mute': mute});
  Future<void> clear(String id) => sb.rpc('clear_conversation', params: {'p_conv': id});
  Future<void> markRead(String id) => sb.rpc('mark_conversation_read', params: {'p_conv': id});
  Future<void> markAllDelivered() => sb.rpc('mark_all_delivered');

  Future<void> delete(String messageId, {required bool forEveryone, String? mediaPath}) async {
    await sb.rpc('delete_message', params: {'p_message': messageId, 'p_for_everyone': forEveryone});
    if (forEveryone && mediaPath != null) {
      try {
        await sb.storage.from(chatBucket).remove([mediaPath]);
      } catch (_) {}
    }
  }

  Future<List<MessageHit>> search(String q, {String? conversationId}) async {
    final rows = await sb.rpc('search_messages', params: {'q': q, 'p_conv': conversationId}) as List;
    return rows.map((e) => MessageHit.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  Future<ChatMessage> _send(Map<String, dynamic> params) async {
    final r = await sb.rpc('send_message', params: params);
    final row = Map<String, dynamic>.from((r is List ? r.first : r) as Map);
    return ChatMessage.fromJson(row);
  }

  Future<ChatMessage> sendText(String conv, String text, {String? replyTo, bool forwarded = false}) =>
      _send({'p_conv': conv, 'p_kind': 'text', 'p_body': text, 'p_reply_to': replyTo, 'p_forwarded': forwarded});

  Future<ChatMessage> sendLocation(String conv, double lat, double lng, {String? replyTo}) => _send({
        'p_conv': conv,
        'p_kind': 'location',
        'p_latitude': lat,
        'p_longitude': lng,
        'p_reply_to': replyTo,
      });

  /// Uploads [file] privately and sends it as [kind] (image/video/file/audio).
  Future<ChatMessage> sendFile(
    String conv,
    File file, {
    required String kind,
    String? name,
    String? caption,
    int? durationMs,
    String? replyTo,
  }) async {
    final size = await file.length();
    if (size > maxChatFileBytes) throw AppException('file_too_large');
    final fileName = name ?? file.path.split(Platform.pathSeparator).last;
    final ext = fileName.contains('.') ? fileName.split('.').last.toLowerCase() : 'bin';
    final mimeType = lookupMimeType(file.path) ?? lookupMimeType(fileName) ?? 'application/octet-stream';
    final path = '$conv/${_randomId()}.${ext.replaceAll(RegExp(r'[^a-z0-9]'), '')}';
    await sb.storage.from(chatBucket).upload(path, file, fileOptions: FileOptions(contentType: mimeType));
    return _send({
      'p_conv': conv,
      'p_kind': kind,
      'p_body': caption,
      'p_media_path': path,
      'p_media_name': fileName,
      'p_media_size': size,
      'p_media_mime': mimeType,
      'p_duration_ms': durationMs,
      'p_reply_to': replyTo,
    });
  }

  /// Forward = copy the file into the target conversation's folder (only its
  /// members can read it) and send a new message marked "forwarded".
  Future<void> forward(ChatMessage m, String targetConv) async {
    if (m.kind == 'text') {
      await sendText(targetConv, m.body ?? '', forwarded: true);
      return;
    }
    if (m.kind == 'location') {
      await _send({
        'p_conv': targetConv,
        'p_kind': 'location',
        'p_latitude': m.latitude,
        'p_longitude': m.longitude,
        'p_forwarded': true,
      });
      return;
    }
    if (m.mediaPath == null) return;
    final ext = m.mediaPath!.contains('.') ? m.mediaPath!.split('.').last : 'bin';
    final path = '$targetConv/${_randomId()}.$ext';
    await sb.storage.from(chatBucket).copy(m.mediaPath!, path);
    await _send({
      'p_conv': targetConv,
      'p_kind': m.kind,
      'p_body': m.body,
      'p_media_path': path,
      'p_media_name': m.mediaName,
      'p_media_size': m.mediaSize,
      'p_media_mime': m.mediaMime,
      'p_duration_ms': m.durationMs,
      'p_forwarded': true,
    });
  }

  /// Signed URL valid for an hour, cached for 50 minutes.
  Future<String> mediaUrl(String path) async {
    final c = _signed[path];
    if (c != null && c.$2.isAfter(DateTime.now())) return c.$1;
    final url = await sb.storage.from(chatBucket).createSignedUrl(path, 3600);
    _signed[path] = (url, DateTime.now().add(const Duration(minutes: 50)));
    return url;
  }
}

final chatRepo = Provider((_) => ChatRepository.instance);

final conversationsProvider = FutureProvider<List<Conversation>>((ref) {
  ref.watch(refreshTick);
  ref.watch(chatTick);
  return ChatRepository.instance.conversations();
});

/// Bumped by the realtime chat listener on every new / changed message.
final chatTick = StateProvider<int>((_) => 0);

final unreadChatsProvider = Provider<int>((ref) {
  final list = ref.watch(conversationsProvider).valueOrNull ?? const <Conversation>[];
  return list.where((c) => c.unread > 0 && !c.muted).length;
});
