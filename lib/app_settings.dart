import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppSettings extends ChangeNotifier {
  AppSettings({required this.themeMode, required this.highContrast});

  static const _themeKey = 'appearance.themeMode';
  static const _contrastKey = 'appearance.highContrast';

  ThemeMode themeMode;
  bool highContrast;

  static Future<AppSettings> load() async {
    final preferences = await SharedPreferences.getInstance();
    final themeName = preferences.getString(_themeKey);
    final themeMode = ThemeMode.values.firstWhere(
      (mode) => mode.name == themeName,
      orElse: () => ThemeMode.system,
    );
    return AppSettings(
      themeMode: themeMode,
      highContrast: preferences.getBool(_contrastKey) ?? false,
    );
  }

  Future<void> setThemeMode(ThemeMode value) async {
    themeMode = value;
    notifyListeners();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_themeKey, value.name);
  }

  Future<void> setHighContrast(bool value) async {
    highContrast = value;
    notifyListeners();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_contrastKey, value);
  }
}