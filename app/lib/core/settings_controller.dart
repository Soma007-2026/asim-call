import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

late SharedPreferences prefs;

/// Language + theme, persisted on the device.
class AppSettings extends ChangeNotifier {
  AppSettings() {
    final lang = prefs.getString('lang');
    _locale = lang == null ? null : Locale(lang);
    _themeMode = ThemeMode.values[prefs.getInt('theme') ?? ThemeMode.system.index];
  }

  Locale? _locale; // null → follow the phone
  ThemeMode _themeMode = ThemeMode.system;

  Locale? get locale => _locale;
  ThemeMode get themeMode => _themeMode;

  void setLocale(Locale? l) {
    _locale = l;
    l == null ? prefs.remove('lang') : prefs.setString('lang', l.languageCode);
    notifyListeners();
  }

  void setThemeMode(ThemeMode m) {
    _themeMode = m;
    prefs.setInt('theme', m.index);
    notifyListeners();
  }

  bool get rememberMe => prefs.getBool('remember_me') ?? true;
  set rememberMe(bool v) => prefs.setBool('remember_me', v);
}

final settingsProvider = ChangeNotifierProvider<AppSettings>((ref) => AppSettings());
