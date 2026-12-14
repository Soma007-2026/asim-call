import 'package:flutter/foundation.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/errors.dart';
import '../core/phone.dart';
import '../core/settings_controller.dart';
import '../data/models.dart';
import '../data/repositories.dart';

/// Someone from the address book who already uses Asim Call.
class MatchedContact {
  MatchedContact({required this.user, required this.localName, required this.isNew});
  final UserSummary user;
  final String localName; // name saved in the phone's contacts
  final bool isNew; // became a friend during this sync
}

/// Someone from the address book who does not use Asim Call (yet).
class InviteCandidate {
  InviteCandidate({required this.name, this.phone, this.email});
  final String name;
  final String? phone;
  final String? email;
}

/// Reads the phone's contacts, sends only SHA-256 hashes of the normalised
/// numbers / emails to the server, and gets back the matching users (who
/// are made friends automatically and mutually by the server).
class ContactSyncService extends ChangeNotifier {
  ContactSyncService._();
  static final instance = ContactSyncService._();

  static const _autoEvery = Duration(hours: 6);

  bool syncing = false;
  List<MatchedContact> matched = [];
  List<InviteCandidate> invite = [];
  DateTime? lastSync = DateTime.tryParse(prefs.getString('contacts_last_sync') ?? '');
  String? errorKey;

  Future<bool> hasPermission() async => (await Permission.contacts.status).isGranted;

  Future<bool> requestPermission() async => FlutterContacts.requestPermission(readonly: true);

  /// Called when the app opens: respects the user's "auto sync" setting,
  /// never asks for permission and runs at most every few hours.
  Future<void> autoSync() async {
    try {
      if (!await hasPermission()) return;
      final me = await UserRepository().me();
      if (!me.contactSyncEnabled || !me.contactAutoSync) return;
      if (lastSync != null && DateTime.now().difference(lastSync!) < _autoEvery && matched.isNotEmpty) return;
      await sync(me: me);
    } catch (e) {
      debugPrint('auto contact sync: $e');
    }
  }

  /// Manual refresh (asks for permission if needed). Returns false when
  /// sync is not possible (no permission / disabled in privacy settings).
  Future<bool> sync({MyProfile? me, bool askPermission = false}) async {
    if (syncing) return true;
    syncing = true;
    errorKey = null;
    notifyListeners();
    try {
      if (!await hasPermission()) {
        if (!askPermission || !await requestPermission()) {
          errorKey = 'contacts_permission_needed';
          return false;
        }
      }
      me ??= await UserRepository().me();
      if (!me.contactSyncEnabled) {
        errorKey = 'err_sync_disabled';
        return false;
      }
      final iso = countryOfE164(me.phone) ?? deviceCountry();
      final contacts = await FlutterContacts.getContacts(withProperties: true);

      // hash → contact name ;  contact → its hashes
      final nameOf = <String, String>{};
      final people = <(InviteCandidate, Set<String>)>[];
      for (final c in contacts) {
        final hashes = <String>{};
        String? firstPhone;
        String? firstEmail;
        for (final p in c.phones) {
          final raw = p.normalizedNumber.isNotEmpty ? p.normalizedNumber : p.number;
          final e = toE164(raw, iso: iso, strict: false);
          if (e == null) continue;
          firstPhone ??= e;
          hashes.add(sha256Hex(e));
        }
        for (final m in c.emails) {
          final e = normalizeEmail(m.address);
          if (!e.contains('@')) continue;
          firstEmail ??= e;
          hashes.add(sha256Hex(e));
        }
        if (hashes.isEmpty) continue;
        final name = c.displayName.trim().isEmpty ? (firstPhone ?? firstEmail ?? '') : c.displayName.trim();
        for (final h in hashes) {
          nameOf.putIfAbsent(h, () => name);
        }
        people.add((InviteCandidate(name: name, phone: firstPhone, email: firstEmail), hashes));
      }

      final all = nameOf.keys.take(10000).toList();
      final rows = await sb.rpc('sync_contacts', params: {'p_hashes': all, 'p_replace': true}) as List;
      final matchedHashes = <String>{};
      matched = rows.map((r) {
        final j = Map<String, dynamic>.from(r as Map);
        final h = j['matched_hash'] as String;
        matchedHashes.add(h);
        return MatchedContact(
          user: UserSummary.fromJson({...j, 'is_friend': true}),
          localName: nameOf[h] ?? '',
          isNew: (j['is_new'] ?? false) as bool,
        );
      }).toList();

      // Everyone whose numbers / emails matched nobody → "Invite friends".
      invite = people.where((p) => !p.$2.any(matchedHashes.contains)).map((p) => p.$1).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

      lastSync = DateTime.now();
      await prefs.setString('contacts_last_sync', lastSync!.toIso8601String());
      return true;
    } catch (e) {
      debugPrint('contact sync: $e');
      errorKey = _errKey(e);
      return false;
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  /// Forget everything on this device and on the server.
  Future<void> deleteSyncedData() async {
    await UserRepository().deleteSyncedContacts();
    matched = [];
    invite = [];
    lastSync = null;
    await prefs.remove('contacts_last_sync');
    notifyListeners();
  }

  void clear() {
    matched = [];
    invite = [];
    lastSync = null;
    notifyListeners();
  }
}

String _errKey(Object e) => errorKey(e);
