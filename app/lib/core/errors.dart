import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'l10n.dart';

/// An error code coming from our SQL functions / Edge Functions
/// (room_full, user_busy, …) or a generic failure.
class AppException implements Exception {
  AppException(this.code, [this.detail]);
  final String code;
  final Object? detail;
  @override
  String toString() => 'AppException($code, $detail)';
}

const _knownCodes = [
  'room_full', 'user_busy', 'calls_not_allowed', 'blocked', 'email_not_verified', 'call_expired',
  'call_not_ringing', 'call_not_found', 'not_authorized_for_room', 'room_ended', 'room_not_found',
  'removed_from_room', 'not_room_admin', 'not_room_member', 'user_not_found',
  'too_many_attempts', 'email_not_confirmed', 'invalid_login', 'invalid_phone', 'phone_taken',
  'contact_sync_disabled', 'too_many_contacts', 'not_conversation_member', 'not_group_admin',
  'message_not_found', 'cannot_delete', 'too_many_members', 'too_many_reports', 'too_many_invitees',
  'file_too_large',
];

AppException toAppException(Object e) {
  if (e is AppException) return e;
  if (e is SocketException || e is TimeoutException) return AppException('network', e);
  if (e is AuthException) {
    final m = e.message.toLowerCase();
    if (m.contains('invalid login')) return AppException('invalid_login', e);
    if (m.contains('not confirmed')) return AppException('email_not_confirmed', e);
    // Supabase caps confirmation e-mails per hour (429 / over_email_send_rate_limit).
    if (e.statusCode == '429' || m.contains('rate limit') || m.contains('over_email_send')) {
      return AppException('email_rate_limit', e);
    }
    if (m.contains('weak') || m.contains('password should')) return AppException('weak_password', e);
    if (m.contains('already registered') || m.contains('already been registered')) {
      return AppException('email_taken', e);
    }
    return AppException('generic', e);
  }
  final text = e is FunctionException
      ? '${e.details}'
      : e is PostgrestException
          ? '${e.message} ${e.details}'
          : '$e';
  for (final c in _knownCodes) {
    if (text.contains(c)) return AppException(c, e);
  }
  if (text.contains('SocketException') || text.contains('Failed host lookup')) {
    return AppException('network', e);
  }
  return AppException('generic', e);
}

String errorText(BuildContext context, Object e) => context.tr(errorKey(e));

/// Localization key for an error (usable without a BuildContext).
String errorKey(Object e) {
  final code = toAppException(e).code;
  return switch (code) {
    'room_full' => 'room_full',
    'network' => 'err_network',
    'invalid_login' => 'err_invalid_login',
    'email_not_confirmed' => 'err_email_not_confirmed',
    'email_taken' => 'err_email_taken',
    'username_taken' => 'err_username_taken',
    'wrong_password' => 'err_wrong_password',
    'permissions' => 'err_permissions',
    'user_busy' => 'err_user_busy',
    'calls_not_allowed' => 'err_calls_not_allowed',
    'blocked' => 'err_blocked',
    'email_not_verified' => 'err_email_not_verified',
    'call_expired' || 'call_not_ringing' || 'call_not_found' => 'err_call_expired',
    'not_authorized_for_room' => 'err_not_authorized_for_room',
    'room_ended' => 'err_room_ended',
    'room_not_found' => 'err_room_not_found',
    'removed_from_room' => 'err_removed_from_room',
    'not_room_admin' => 'err_not_room_admin',
    'too_many_attempts' => 'err_too_many_attempts',
    'invalid_phone' => 'err_phone',
    'phone_taken' => 'err_phone_taken',
    'contact_sync_disabled' => 'err_sync_disabled',
    'not_conversation_member' || 'not_group_admin' => 'err_not_allowed',
    'cannot_delete' => 'err_cannot_delete',
    'too_many_members' || 'too_many_invitees' => 'err_too_many_members',
    'too_many_reports' => 'err_too_many_reports',
    'file_too_large' => 'err_file_too_large',
    'email_rate_limit' => 'err_email_rate_limit',
    'weak_password' => 'err_weak_password',
    _ => 'err_generic',
  };
}

void showError(BuildContext context, Object e) {
  debugPrint('Error: $e');
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(errorText(context, e))));
}

void showInfo(BuildContext context, String text) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

Future<bool> confirmDialog(BuildContext context, String message, {String? confirmLabel, bool danger = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.tr('cancel'))),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: danger ? TextButton.styleFrom(foregroundColor: Theme.of(ctx).colorScheme.error) : null,
          child: Text(confirmLabel ?? ctx.tr('confirm')),
        ),
      ],
    ),
  );
  return r ?? false;
}
