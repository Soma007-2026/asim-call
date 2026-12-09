import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/env.dart';
import '../core/errors.dart';
import 'models.dart';

SupabaseClient get sb => Supabase.instance.client;
String? get currentUserId => sb.auth.currentUser?.id;

// ============================================================== Auth ===
class AuthRepository {
  Future<bool> isUsernameAvailable(String username) async {
    final r = await sb.rpc('is_username_available', params: {'p_username': username});
    return r == true;
  }

  /// Creates the auth user. The `users` row is created by a DB trigger from
  /// the metadata. The avatar is uploaded after the first sign-in (storage
  /// writes need an authenticated user).
  Future<void> register({
    required String fullName,
    required String username,
    required String email,
    required String password,
  }) async {
    if (!await isUsernameAvailable(username)) throw AppException('username_taken');
    final res = await sb.auth.signUp(
      email: email,
      password: password,
      emailRedirectTo: Env.authRedirect,
      data: {'full_name': fullName, 'username': username},
    );
    // With confirmations on, Supabase returns a user with no identities when
    // the email already exists (to avoid leaking that fact).
    if (res.user != null && (res.user!.identities?.isEmpty ?? false)) {
      throw AppException('email_taken');
    }
  }

  Future<void> signIn(String email, String password) =>
      sb.auth.signInWithPassword(email: email, password: password);

  Future<void> resendVerification(String email) =>
      sb.auth.resend(type: OtpType.signup, email: email, emailRedirectTo: Env.authRedirect);

  Future<void> sendPasswordReset(String email) =>
      sb.auth.resetPasswordForEmail(email, redirectTo: Env.authRedirect);

  Future<void> setNewPassword(String password) => sb.auth.updateUser(UserAttributes(password: password));

  /// Verifies the current password by re-authenticating before changing it.
  Future<void> changePassword(String current, String next) async {
    final email = sb.auth.currentUser?.email;
    if (email == null) throw AppException('generic');
    try {
      await sb.auth.signInWithPassword(email: email, password: current);
    } on AuthException {
      throw AppException('wrong_password');
    }
    await sb.auth.updateUser(UserAttributes(password: next));
  }

  Future<void> signOut() async {
    try {
      await sb.rpc('set_online', params: {'p_online': false});
    } catch (_) {}
    await sb.auth.signOut();
  }
}

// ============================================================= Users ===
class UserRepository {
  Future<MyProfile> me() async {
    final rows = await sb.rpc('get_my_profile') as List;
    if (rows.isEmpty) throw AppException('user_not_found');
    return MyProfile.fromJson(rows.first as Map<String, dynamic>);
  }

  Future<void> updateMe(Map<String, dynamic> values) async {
    await sb.from('users').update(values).eq('id', currentUserId!);
  }

  Future<String> uploadAvatar(File file) async {
    final uid = currentUserId!;
    final ext = file.path.split('.').last.toLowerCase();
    final type = ext == 'png' ? 'image/png' : (ext == 'webp' ? 'image/webp' : 'image/jpeg');
    final path = '$uid/avatar_${DateTime.now().millisecondsSinceEpoch}.${ext == 'png' || ext == 'webp' ? ext : 'jpg'}';
    await sb.storage.from('avatars').upload(path, file, fileOptions: FileOptions(contentType: type, upsert: true));
    final url = sb.storage.from('avatars').getPublicUrl(path);
    await updateMe({'profile_image': url});
    return url;
  }

  Future<void> removeAvatar() => updateMe({'profile_image': null});

  Future<List<UserSummary>> search(String q) async {
    final rows = await sb.rpc('search_users', params: {'q': q}) as List;
    return rows.map((e) => UserSummary.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<UserProfile?> profile(String id) async {
    final rows = await sb.rpc('get_profile', params: {'target': id}) as List;
    return rows.isEmpty ? null : UserProfile.fromJson(rows.first as Map<String, dynamic>);
  }

  Future<List<UserSummary>> friends() async {
    final rows = await sb.rpc('get_friends') as List;
    return rows.map((e) => UserSummary.fromJson({...e as Map<String, dynamic>, 'is_friend': true})).toList();
  }

  Future<List<UserSummary>> contacts() async {
    final rows = await sb.rpc('get_contacts') as List;
    return rows.map((e) => UserSummary.fromJson({...e as Map<String, dynamic>, 'is_contact': true})).toList();
  }

  Future<void> addContact(String id) =>
      sb.from('contacts').insert({'user_id': currentUserId, 'contact_user_id': id});

  Future<void> removeContact(String id) =>
      sb.from('contacts').delete().eq('user_id', currentUserId!).eq('contact_user_id', id);

  Future<void> sendFriendRequest(String id) => sb.rpc('send_friend_request', params: {'target': id});
  Future<void> respondFriendRequest(String requestId, bool accept) =>
      sb.rpc('respond_friend_request', params: {'p_request_id': requestId, 'p_accept': accept});
  Future<void> removeFriend(String id) => sb.rpc('remove_friend', params: {'target': id});

  Future<void> block(String id) => sb.rpc('block_user', params: {'target': id});
  Future<void> unblock(String id) =>
      sb.from('blocked_users').delete().eq('user_id', currentUserId!).eq('blocked_user_id', id);

  Future<List<UserSummary>> blocked() async {
    final rows = await sb.rpc('get_blocked_users') as List;
    return rows.map((e) => UserSummary.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> setOnline(bool online) => sb.rpc('set_online', params: {'p_online': online});
}

// ============================================================= Calls ===
class CallRepository {
  Future<Map<String, dynamic>> _invoke(String fn, Map<String, dynamic> body) async {
    final res = await sb.functions.invoke(fn, body: body);
    return Map<String, dynamic>.from(res.data as Map);
  }

  Future<(CallRecord, JoinGrant)> start(String receiverId, CallType type) async {
    final r = await _invoke('call', {'action': 'start', 'receiver_id': receiverId, 'call_type': type.name});
    return (CallRecord.fromJson(r['call']), JoinGrant(url: r['url'], token: r['token']));
  }

  Future<(CallRecord, JoinGrant)> accept(String callId) async {
    final r = await _invoke('call', {'action': 'accept', 'call_id': callId});
    return (CallRecord.fromJson(r['call']), JoinGrant(url: r['url'], token: r['token']));
  }

  Future<void> reject(String callId) => _invoke('call', {'action': 'reject', 'call_id': callId});
  Future<void> end(String callId) => _invoke('call', {'action': 'end', 'call_id': callId});

  Future<CallRecord?> get(String callId) async {
    final r = await sb.from('calls').select().eq('id', callId).maybeSingle();
    return r == null ? null : CallRecord.fromJson(r);
  }

  Future<List<HistoryEntry>> history({int limit = 100}) async {
    final rows = await sb.rpc('get_call_history', params: {'p_limit': limit}) as List;
    return rows.map((e) => HistoryEntry.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> clearHistory() => sb.from('call_history').delete().eq('user_id', currentUserId!);
}

// ============================================================= Rooms ===
class RoomRepository {
  Future<Map<String, dynamic>> _invoke(Map<String, dynamic> body) async {
    final res = await sb.functions.invoke('room', body: body);
    return Map<String, dynamic>.from(res.data as Map);
  }

  Future<(RoomInfo, RoomInvite?)> create(String name, CallType type, List<String> invitees) async {
    final r = await _invoke({'action': 'create', 'room_name': name, 'call_type': type.name, 'invitees': invitees});
    return (
      RoomInfo.fromJson(r['room']),
      r['invite'] == null ? null : RoomInvite.fromJson(Map<String, dynamic>.from(r['invite'])),
    );
  }

  Future<(RoomInfo, JoinGrant)> join(String roomId, {String? inviteToken}) async {
    final r = await _invoke({'action': 'join', 'room_id': roomId, 'invite_token': inviteToken});
    return (RoomInfo.fromJson(r['room']), JoinGrant(url: r['url'], token: r['token']));
  }

  Future<void> leave(String roomId) => _invoke({'action': 'leave', 'room_id': roomId});
  Future<void> endForAll(String roomId) => _invoke({'action': 'end', 'room_id': roomId});
  Future<void> invite(String roomId, List<String> ids) =>
      _invoke({'action': 'invite', 'room_id': roomId, 'invitees': ids});
  Future<void> mute(String roomId, String userId) =>
      _invoke({'action': 'mute', 'room_id': roomId, 'target_id': userId});
  Future<void> remove(String roomId, String userId) =>
      _invoke({'action': 'remove', 'room_id': roomId, 'target_id': userId});

  Future<RoomInvite> resetInvite(String roomId) async {
    final r = await _invoke({'action': 'reset_invite', 'room_id': roomId});
    return RoomInvite.fromJson(Map<String, dynamic>.from(r['invite']));
  }

  Future<RoomInvite> currentInvite(String roomId) async {
    final rows = await sb.rpc('get_room_invite', params: {'p_room': roomId}) as List;
    return RoomInvite.fromJson(rows.first as Map<String, dynamic>);
  }

  Future<RoomPreview?> preview(String code, String? token) async {
    final rows = await sb.rpc('preview_room', params: {'p_code': code, 'p_token': token}) as List;
    return rows.isEmpty ? null : RoomPreview.fromJson(rows.first as Map<String, dynamic>);
  }

  Future<bool> heartbeat(String roomId) async => (await sb.rpc('room_heartbeat', params: {'p_room': roomId})) == true;

  Future<List<RoomMember>> members(String roomId) async {
    final rows = await sb.rpc('get_room_participants', params: {'p_room': roomId}) as List;
    return rows.map((e) => RoomMember.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<RoomInfo?> get(String roomId) async {
    final r = await sb
        .from('group_rooms')
        .select('id, room_name, room_code, creator_id, admin_id, call_type, max_participants, '
            'current_participants, room_status')
        .eq('id', roomId)
        .maybeSingle();
    return r == null ? null : RoomInfo.fromJson(r);
  }

  Future<List<RoomInfo>> myRooms() async {
    final rows = await sb.rpc('get_my_rooms') as List;
    return rows.map((e) => RoomInfo.fromJson(e as Map<String, dynamic>)).toList();
  }

  static String inviteLink(RoomInvite i) => '${Env.inviteBase}/${i.code}?t=${i.token}';
}

// ===================================================== Notifications ===
class NotificationRepository {
  Future<List<AppNotification>> list() async {
    final rows = await sb
        .from('notifications')
        .select()
        .eq('user_id', currentUserId!)
        .order('created_at', ascending: false)
        .limit(100);
    return rows.map((e) => AppNotification.fromJson(e)).toList();
  }

  Future<void> markRead(String id) => sb.from('notifications').update({'read_status': true}).eq('id', id);

  Future<void> markAllRead() => sb
      .from('notifications')
      .update({'read_status': true})
      .eq('user_id', currentUserId!)
      .eq('read_status', false);

  Future<void> delete(String id) => sb.from('notifications').delete().eq('id', id);
}

// ========================================================= Providers ===
final authRepo = Provider((_) => AuthRepository());
final userRepo = Provider((_) => UserRepository());
final callRepo = Provider((_) => CallRepository());
final roomRepo = Provider((_) => RoomRepository());
final notificationRepo = Provider((_) => NotificationRepository());

/// Bump to refresh lists after an action (friend added, call ended…).
final refreshTick = StateProvider<int>((_) => 0);

final myProfileProvider = FutureProvider<MyProfile>((ref) {
  ref.watch(refreshTick);
  return ref.read(userRepo).me();
});
final friendsProvider = FutureProvider<List<UserSummary>>((ref) {
  ref.watch(refreshTick);
  return ref.read(userRepo).friends();
});
final contactsProvider = FutureProvider<List<UserSummary>>((ref) {
  ref.watch(refreshTick);
  return ref.read(userRepo).contacts();
});
final historyProvider = FutureProvider<List<HistoryEntry>>((ref) {
  ref.watch(refreshTick);
  return ref.read(callRepo).history();
});
final myRoomsProvider = FutureProvider<List<RoomInfo>>((ref) {
  ref.watch(refreshTick);
  return ref.read(roomRepo).myRooms();
});
final notificationsProvider = FutureProvider<List<AppNotification>>((ref) {
  ref.watch(refreshTick);
  return ref.read(notificationRepo).list();
});
final blockedProvider = FutureProvider<List<UserSummary>>((ref) {
  ref.watch(refreshTick);
  return ref.read(userRepo).blocked();
});
