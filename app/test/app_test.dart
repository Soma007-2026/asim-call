import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:asimcall/core/env.dart';
import 'package:asimcall/core/errors.dart';
import 'package:asimcall/core/l10n.dart';
import 'package:asimcall/core/widgets.dart';

void main() {
  test('Arabic and English have the same keys', () {
    final en = L10n(const Locale('en'));
    final ar = L10n(const Locale('ar'));
    expect(en.t('room_full'), contains('10'));
    expect(ar.t('room_full'), 'عذراً، وصلت المكالمة إلى الحد الأقصى للمشاركين (10 أشخاص).');
    expect(ar.t('participants_count', {'n': 3, 'max': 10}), '3/10 مشاركين');
  });

  test('server error codes map to messages', () {
    expect(errorKey(AppException('room_full')), 'room_full');
    expect(errorKey(Exception('... P0001 room_full ...')), 'room_full');
    expect(errorKey(Exception('user_busy')), 'err_user_busy');
    expect(errorKey(Exception('something odd')), 'err_generic');
  });

  test('group limit is 10', () => expect(AppInfo.maxGroupParticipants, 10));

  testWidgets('developer credit text', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(bottomNavigationBar: DeveloperCredit())));
    expect(find.text('Developed by Asim Yahya'), findsOneWidget);
  });

  test('duration format', () {
    expect(formatDuration(const Duration(seconds: 65)), '01:05');
    expect(formatDuration(const Duration(hours: 1, minutes: 2, seconds: 3)), '1:02:03');
  });
}
