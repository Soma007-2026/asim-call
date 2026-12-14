/// Build-time configuration, passed with
///   flutter run --dart-define-from-file=env.json
/// Only PUBLIC values belong here. The Supabase anon key is designed to be
/// public (all access is controlled by RLS). LiveKit / Firebase-admin / APNs
/// secrets live exclusively in Supabase Edge Function secrets.
class Env {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Base of shareable invite links, e.g. asimcall://join
  static const inviteBase = String.fromEnvironment('INVITE_BASE_URL', defaultValue: 'asimcall://join');

  /// Redirect used in verification / password-reset emails.
  static const authRedirect = String.fromEnvironment('AUTH_REDIRECT_URL', defaultValue: 'asimcall://auth-callback');

  /// Store / download page shown in "Invite friends" messages (optional).
  static const appDownloadUrl = String.fromEnvironment('APP_DOWNLOAD_URL');

  static bool get isConfigured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}

class AppInfo {
  static const name = 'Asim Call';
  static const nameAr = 'عاصم كول';
  static const developer = 'Asim Yahya';
  static const credit = 'Developed by Asim Yahya';
  static const version = '1.1.0';
  static const maxGroupParticipants = 10;
}
