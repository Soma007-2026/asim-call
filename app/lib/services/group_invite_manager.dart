import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/router.dart';
import '../data/models.dart';
import '../data/repositories.dart';
import 'call_manager.dart';
import 'callkit_service.dart';
import 'group_call_manager.dart';

/// An invitation to a group call that is ringing on this phone.
class GroupInvite {
  GroupInvite({
    required this.roomId,
    required this.roomName,
    required this.roomCode,
    required this.inviterName,
    required this.type,
  });

  final String roomId;
  final String roomName;
  final String roomCode;
  final String inviterName;
  final CallType type;

  /// People already in the call (filled in after the invite arrives).
  int? participants;

  /// From a push (`group_invite`), a CallKit "extra" map or a notification row.
  factory GroupInvite.fromMap(Map<String, dynamic> d) => GroupInvite(
        roomId: (d['room_id'] ?? '') as String,
        roomName: (d['room_name'] ?? '') as String,
        roomCode: (d['room_code'] ?? '') as String,
        inviterName: (d['inviter_name'] ?? d['caller_name'] ?? '') as String,
        type: callTypeFrom(d['call_type'] as String?),
      );

  Map<String, dynamic> toExtra() => {
        'kind': 'group',
        'room_id': roomId,
        'room_name': roomName,
        'room_code': roomCode,
        'inviter_name': inviterName,
        'call_type': type.name,
      };
}

/// Rings for group-call invitations like a normal incoming call: ringtone,
/// vibration, a full screen with the inviter, room name and how many people
/// are already in the call, and Join / Decline.
class GroupInviteManager extends ChangeNotifier {
  GroupInviteManager._();
  static final instance = GroupInviteManager._();

  GroupInvite? current;

  /// True while the app itself rings (Android, app in front). Otherwise the
  /// native call UI (CallKit / full-screen notification) does the ringing.
  bool ringInApp = false;

  Timer? _timeout;
  final _seen = <String, DateTime>{};

  bool get _busy => CallManager.instance.isActive || GroupCallManager.instance.isActive;

  void onInvite(GroupInvite inv, {bool openScreen = true}) {
    if (inv.roomId.isEmpty) return;
    // The same invite can arrive by Realtime and by push: ring once.
    final seen = _seen[inv.roomId];
    if (seen != null && DateTime.now().difference(seen).inSeconds < 90) return;
    _seen[inv.roomId] = DateTime.now();
    if (_busy || current != null) return;

    current = inv;
    final foreground = WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    ringInApp = Platform.isAndroid && foreground;
    if (!ringInApp) _showNative(inv);
    _timeout?.cancel();
    _timeout = Timer(const Duration(seconds: 45), () => _dismiss(endNative: true));
    notifyListeners();
    if (openScreen) appRouter.push('/group/incoming');
    _loadParticipants(inv);
  }

  /// The app went to the background while ringing in-app: hand the ringing
  /// to the full-screen notification so the person can still answer.
  void moveRingingToNative() {
    final inv = current;
    if (inv == null || !ringInApp) return;
    ringInApp = false;
    _showNative(inv);
    notifyListeners();
  }

  Future<void> accept() async {
    final inv = current;
    if (inv == null) return;
    _dismiss(endNative: true);
    await GroupCallManager.instance.join(inv.roomId, type: inv.type);
    final loc = appRouter.routerDelegate.currentConfiguration.uri.path;
    if (loc == '/group/incoming') {
      appRouter.pushReplacement('/group/call');
    } else {
      appRouter.push('/group/call');
    }
  }

  /// Join pressed on CallKit / the full-screen notification.
  Future<void> acceptFromNative(GroupInvite inv) async {
    if (current?.roomId != inv.roomId) {
      _seen[inv.roomId] = DateTime.now();
      current = inv;
    }
    await accept();
  }

  void decline() => _dismiss(endNative: true);

  /// Declined on the native UI.
  void onNativeDeclined(String roomId) {
    if (current?.roomId == roomId) _dismiss(endNative: false);
  }

  void _dismiss({required bool endNative}) {
    final inv = current;
    _timeout?.cancel();
    _timeout = null;
    current = null;
    ringInApp = false;
    if (inv != null && endNative) CallKitService.end(inv.roomId);
    notifyListeners();
  }

  void _showNative(GroupInvite inv) {
    CallKitService.showIncoming(
      callId: inv.roomId,
      callerName: inv.inviterName.isEmpty ? inv.roomName : '${inv.inviterName} · ${inv.roomName}',
      callerUsername: inv.roomName,
      avatar: null,
      isVideo: inv.type == CallType.video,
      extra: inv.toExtra(),
    );
  }

  Future<void> _loadParticipants(GroupInvite inv) async {
    if (inv.roomCode.isEmpty) return;
    try {
      final p = await RoomRepository().preview(inv.roomCode, null);
      if (p != null && current?.roomId == inv.roomId) {
        inv.participants = p.current;
        notifyListeners();
      }
    } catch (e) {
      debugPrint('room preview: $e');
    }
  }
}

final groupInviteProvider = ChangeNotifierProvider<GroupInviteManager>((_) => GroupInviteManager.instance);
