import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../data/chat_repository.dart';

/// Opens (creating if needed) the 1:1 chat with [userId].
Future<void> openDirectChat(BuildContext context, String userId) async {
  try {
    final id = await ChatRepository.instance.directWith(userId);
    if (context.mounted) context.push('/chat/$id');
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

/// One-line preview of a message for lists, notifications and replies.
String messagePreview(BuildContext context, String? kind, String? body, {bool deleted = false}) {
  if (deleted) return context.tr('msg_deleted');
  switch (kind) {
    case 'image':
      return '📷 ${body?.isNotEmpty == true ? body : context.tr('msg_photo')}';
    case 'video':
      return '🎬 ${body?.isNotEmpty == true ? body : context.tr('msg_video')}';
    case 'audio':
      return '🎤 ${context.tr('msg_voice')}';
    case 'file':
      return '📎 ${context.tr('msg_file')}';
    case 'location':
      return '📍 ${context.tr('msg_location')}';
    case 'system':
      return context.tr('sys_${body ?? ''}');
    default:
      return body ?? '';
  }
}

/// "14:05", "Yesterday", or a date — for the chats list.
String chatListTime(BuildContext context, DateTime t) {
  final now = DateTime.now();
  final locale = Localizations.localeOf(context).languageCode;
  final days = DateTime(now.year, now.month, now.day).difference(DateTime(t.year, t.month, t.day)).inDays;
  if (days == 0) return DateFormat.Hm(locale).format(t);
  if (days == 1) return context.tr('yesterday');
  if (days < 7) return DateFormat.E(locale).format(t);
  return DateFormat.yMd(locale).format(t);
}

String formatBytes(int? b) {
  if (b == null) return '';
  if (b < 1024) return '$b B';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
  return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
}
