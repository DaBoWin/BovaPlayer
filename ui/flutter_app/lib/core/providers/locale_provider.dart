import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _localePrefsKey = 'app_locale';

/// 语言切换 Provider
class LocaleProvider with ChangeNotifier {
  Locale? _locale;
  static Locale? _preloadedLocale;
  static String? _currentLanguageCode;
  static bool _preloaded = false;

  Locale? get locale => _locale;
  static String? get currentLanguageCode => _currentLanguageCode;

  static const supportedLocales = [
    Locale('en'),
    Locale('zh'),
  ];

  static Future<void> preload() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final code = prefs.getString(_localePrefsKey);
      if (code != null && code.isNotEmpty) {
        _preloadedLocale = Locale(code);
        _currentLanguageCode = code;
      } else {
        _preloadedLocale = null;
        _currentLanguageCode = null;
      }
      _preloaded = true;
    } catch (_) {}
  }

  LocaleProvider() {
    if (_preloaded) {
      _locale = _preloadedLocale;
    } else {
      _loadSavedLocale();
    }
  }

  Future<void> _loadSavedLocale() async {
    final prefs = await SharedPreferences.getInstance();
    final code = prefs.getString(_localePrefsKey);
    if (code != null) {
      _locale = Locale(code);
      _preloadedLocale = _locale;
      _currentLanguageCode = code;
      _preloaded = true;
      notifyListeners();
    }
  }

  Future<void> setLocale(Locale locale) async {
    if (_locale == locale && _currentLanguageCode == locale.languageCode) return;
    _locale = locale;
    _preloadedLocale = locale;
    _currentLanguageCode = locale.languageCode;
    _preloaded = true;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_localePrefsKey, locale.languageCode);
  }

  Future<void> clearLocale() async {
    _locale = null;
    _preloadedLocale = null;
    _currentLanguageCode = null;
    _preloaded = true;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_localePrefsKey);
  }
}
