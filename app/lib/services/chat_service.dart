import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/chat_repository.dart';
import '../data/repositories.dart';

class ChatEvent {
  ChatEvent(this.type, this.record);
  final PostgresChangeEvent type;
  final Map<String, dynamic> record;
  String? get conversationId => record['conversation_id'] as String?;
}

/// One realtime subscription for all my conversations (RLS sends only the
/// rows I may read). Marks new messages as delivered, refreshes the chats
/// list and forwards events to the open chat screen.
class ChatService {
  ChatService._();
  static final instance = ChatService._();

  RealtimeChannel? _channel;
  Timer? _deliveredDebounce;
  final events = StreamController<ChatEvent>.broadcast();

  /// Conversation currently on screen (no banner for it).
  String? openConversationId;

  VoidCallback? onListChanged;
  void Function(Map<String, dynamic> message)? onIncomingMessage;

  void start({VoidCallback? onChanged, void Function(Map<String, dynamic>)? onIncoming}) {
    onListChanged = onChanged;
    onIncomingMessage = onIncoming;
    _subscribe();
    ChatRepository.instance.markAllDelivered().catchError((_) {});
  }

  Future<void> stop() async {
    await _channel?.unsubscribe();
    _channel = null;
    openConversationId = null;
  }

  /// App came back to the foreground.
  void resume() {
    if (_channel == null) _subscribe();
    ChatRepository.instance.markAllDelivered().catchError((_) {});
    onListChanged?.call();
  }

  void _subscribe() {
    if (currentUserId == null || _channel != null) return;
    _channel = sb
        .channel('chat-${currentUserId!}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'messages',
          callback: (p) {
            final rec = p.eventType == PostgresChangeEvent.delete ? p.oldRecord : p.newRecord;
            events.add(ChatEvent(p.eventType, rec));
            onListChanged?.call();
            if (p.eventType == PostgresChangeEvent.insert && rec['sender_id'] != currentUserId) {
              _markDeliveredSoon();
              if (rec['conversation_id'] != openConversationId && rec['kind'] != 'system') {
                onIncomingMessage?.call(rec);
              }
            }
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'conversation_members',
          callback: (p) => events.add(ChatEvent(p.eventType, p.newRecord)),
        )
        .subscribe();
  }

  void _markDeliveredSoon() {
    _deliveredDebounce?.cancel();
    _deliveredDebounce = Timer(const Duration(milliseconds: 800), () {
      ChatRepository.instance.markAllDelivered().catchError((e) => debugPrint('delivered: $e'));
    });
  }
}
