import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/models.dart';
import '../data/repositories.dart';
import 'call_manager.dart';
import 'group_invite_manager.dart';

/// * Online / offline status (with a heartbeat so a killed app turns
///   offline on its own after 3 minutes).
/// * Incoming-call signal over Realtime while the app is open.
/// * Refreshes lists when notifications / friend requests change.
class PresenceService with WidgetsBindingObserver {
  PresenceService._();
  static final instance = PresenceService._();

  Timer? _beat;
  RealtimeChannel? _channel;
  VoidCallback? onDataChanged;

  void start({VoidCallback? onChanged}) {
    onDataChanged = onChanged;
    WidgetsBinding.instance.addObserver(this);
    _online(true);
    _subscribe();
  }

  Future<void> stop() async {
    WidgetsBinding.instance.removeObserver(this);
    _beat?.cancel();
    _beat = null;
    await _channel?.unsubscribe();
    _channel = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _online(true);
        if (_channel == null) _subscribe();
        onDataChanged?.call();
      case AppLifecycleState.paused || AppLifecycleState.detached:
        _online(false);
      default:
        break;
    }
  }

  void _online(bool v) {
    if (currentUserId == null) return;
    UserRepository().setOnline(v).catchError((_) {});
    _beat?.cancel();
    if (v) {
      _beat = Timer.periodic(const Duration(seconds: 60), (_) {
        if (currentUserId != null) UserRepository().setOnline(true).catchError((_) {});
      });
    }
  }

  void _subscribe() {
    final uid = currentUserId;
    if (uid == null) return;
    _channel = sb
        .channel('user-$uid')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'calls',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'receiver_id', value: uid),
          callback: (payload) => _onCallInserted(payload.newRecord),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'notifications',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'user_id', value: uid),
          callback: (payload) {
            onDataChanged?.call();
            if (payload.eventType == PostgresChangeEvent.insert) _onNotificationInserted(payload.newRecord);
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'friend_requests',
          callback: (_) => onDataChanged?.call(),
        )
        .subscribe();
  }

  /// Invited to a group call: ring like an incoming call (the push may
  /// deliver the same invite too; GroupInviteManager rings only once).
  void _onNotificationInserted(Map<String, dynamic> row) {
    if (row['notification_type'] != 'room_invite') return;
    final created = DateTime.tryParse('${row['created_at']}');
    if (created != null && DateTime.now().toUtc().difference(created.toUtc()).inSeconds > 45) return;
    final p = Map<String, dynamic>.from(row['payload'] as Map? ?? {});
    GroupInviteManager.instance.onInvite(GroupInvite.fromMap({...p, 'inviter_name': row['message'] ?? ''}));
  }

  Future<void> _onCallInserted(Map<String, dynamic> row) async {
    if (row['call_status'] != 'ringing') return;
    final created = DateTime.tryParse('${row['created_at']}');
    if (created != null && DateTime.now().toUtc().difference(created.toUtc()).inSeconds > 45) return;
    final caller = await UserRepository().profile(row['caller_id'] as String);
    if (caller == null) return;
    CallManager.instance.onIncoming(IncomingCall(
      callId: row['id'] as String,
      caller: caller,
      type: callTypeFrom(row['call_type'] as String?),
    ));
  }
}
