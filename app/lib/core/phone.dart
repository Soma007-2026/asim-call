import 'dart:convert';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:phone_numbers_parser/phone_numbers_parser.dart';

class Country {
  const Country(this.iso, this.dial, this.en, this.ar);
  final String iso;
  final String dial; // without "+"
  final String en;
  final String ar;

  String get flag => String.fromCharCodes(iso.toUpperCase().codeUnits.map((c) => 0x1F1E6 + c - 65));
  String name(bool arabic) => arabic ? ar : en;
}

/// Arab countries first, then common others. The phone parser validates
/// numbers for every country; this list only drives the picker.
const countries = <Country>[
  Country('SA', '966', 'Saudi Arabia', 'السعودية'),
  Country('YE', '967', 'Yemen', 'اليمن'),
  Country('AE', '971', 'United Arab Emirates', 'الإمارات'),
  Country('EG', '20', 'Egypt', 'مصر'),
  Country('JO', '962', 'Jordan', 'الأردن'),
  Country('KW', '965', 'Kuwait', 'الكويت'),
  Country('QA', '974', 'Qatar', 'قطر'),
  Country('BH', '973', 'Bahrain', 'البحرين'),
  Country('OM', '968', 'Oman', 'عُمان'),
  Country('IQ', '964', 'Iraq', 'العراق'),
  Country('SY', '963', 'Syria', 'سوريا'),
  Country('LB', '961', 'Lebanon', 'لبنان'),
  Country('PS', '970', 'Palestine', 'فلسطين'),
  Country('SD', '249', 'Sudan', 'السودان'),
  Country('LY', '218', 'Libya', 'ليبيا'),
  Country('TN', '216', 'Tunisia', 'تونس'),
  Country('DZ', '213', 'Algeria', 'الجزائر'),
  Country('MA', '212', 'Morocco', 'المغرب'),
  Country('MR', '222', 'Mauritania', 'موريتانيا'),
  Country('SO', '252', 'Somalia', 'الصومال'),
  Country('DJ', '253', 'Djibouti', 'جيبوتي'),
  Country('KM', '269', 'Comoros', 'جزر القمر'),
  Country('TR', '90', 'Türkiye', 'تركيا'),
  Country('IR', '98', 'Iran', 'إيران'),
  Country('PK', '92', 'Pakistan', 'باكستان'),
  Country('IN', '91', 'India', 'الهند'),
  Country('BD', '880', 'Bangladesh', 'بنغلاديش'),
  Country('ID', '62', 'Indonesia', 'إندونيسيا'),
  Country('MY', '60', 'Malaysia', 'ماليزيا'),
  Country('PH', '63', 'Philippines', 'الفلبين'),
  Country('ET', '251', 'Ethiopia', 'إثيوبيا'),
  Country('KE', '254', 'Kenya', 'كينيا'),
  Country('NG', '234', 'Nigeria', 'نيجيريا'),
  Country('GB', '44', 'United Kingdom', 'المملكة المتحدة'),
  Country('DE', '49', 'Germany', 'ألمانيا'),
  Country('FR', '33', 'France', 'فرنسا'),
  Country('IT', '39', 'Italy', 'إيطاليا'),
  Country('ES', '34', 'Spain', 'إسبانيا'),
  Country('NL', '31', 'Netherlands', 'هولندا'),
  Country('SE', '46', 'Sweden', 'السويد'),
  Country('US', '1', 'United States', 'الولايات المتحدة'),
  Country('CA', '1', 'Canada', 'كندا'),
  Country('BR', '55', 'Brazil', 'البرازيل'),
  Country('AU', '61', 'Australia', 'أستراليا'),
  Country('CN', '86', 'China', 'الصين'),
  Country('RU', '7', 'Russia', 'روسيا'),
];

Country countryByIso(String? iso) =>
    countries.firstWhere((c) => c.iso == iso?.toUpperCase(), orElse: () => countries.first);

IsoCode? _iso(String? iso) {
  if (iso == null || iso.isEmpty) return null;
  try {
    return IsoCode.values.byName(iso.toUpperCase());
  } catch (_) {
    return null;
  }
}

/// Country of the device (from the system locale), e.g. "SA".
String deviceCountry() {
  final c = ui.PlatformDispatcher.instance.locale.countryCode;
  return (c == null || c.isEmpty) ? 'SA' : c.toUpperCase();
}

/// Country of an E.164 number, e.g. "+9665…" → "SA".
String? countryOfE164(String? e164) {
  if (e164 == null || e164.isEmpty) return null;
  try {
    return PhoneNumber.parse(e164).isoCode.name;
  } catch (_) {
    return null;
  }
}

/// Normalises a number to E.164 ("+9665XXXXXXXX"). National numbers are
/// read in [iso]'s format. Returns null when it is not a phone number.
/// [strict] also requires the number to be valid for its country.
String? toE164(String raw, {String? iso, bool strict = true}) {
  var t = raw.trim();
  if (t.isEmpty) return null;
  if (t.startsWith('00')) t = '+${t.substring(2)}';
  try {
    final code = _iso(iso);
    final p = t.startsWith('+') ? PhoneNumber.parse(t) : PhoneNumber.parse(t, callerCountry: code, destinationCountry: code);
    if (strict && !p.isValid()) return null;
    if (p.nsn.length < 6) return null;
    final e = '+${p.countryCode}${p.nsn}';
    return RegExp(r'^\+[1-9][0-9]{6,14}$').hasMatch(e) ? e : null;
  } catch (_) {
    return null;
  }
}

/// Looks like a phone number (digits, spaces, +, -, parentheses)?
bool looksLikePhone(String s) => RegExp(r'^[+0-9][0-9 \-()]{5,}$').hasMatch(s.trim());

String sha256Hex(String s) => sha256.convert(utf8.encode(s)).toString();

String normalizeEmail(String s) => s.trim().toLowerCase();
