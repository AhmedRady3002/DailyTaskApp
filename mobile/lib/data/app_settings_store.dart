import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppSettings {
  static const String defaultSyncBaseUrl =
      'https://daily-tasks-api.a-rady3002.workers.dev';

  const AppSettings({
    this.localeCode = 'ar',
    this.themeMode = ThemeMode.system,
    this.remindersEnabled = true,
    this.syncBaseUrl = defaultSyncBaseUrl,
  });

  final String localeCode;
  final ThemeMode themeMode;
  final bool remindersEnabled;
  final String syncBaseUrl;

  AppSettings copyWith({
    String? localeCode,
    ThemeMode? themeMode,
    bool? remindersEnabled,
    String? syncBaseUrl,
  }) {
    return AppSettings(
      localeCode: localeCode ?? this.localeCode,
      themeMode: themeMode ?? this.themeMode,
      remindersEnabled: remindersEnabled ?? this.remindersEnabled,
      syncBaseUrl: syncBaseUrl ?? this.syncBaseUrl,
    );
  }
}

class AppSettingsStore {
  static const _kLocale = 'app_locale_code';
  static const _kThemeMode = 'app_theme_mode';
  static const _kReminders = 'app_reminders_enabled';

  Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final themeRaw = prefs.getString(_kThemeMode) ?? 'system';
    return AppSettings(
      localeCode: prefs.getString(_kLocale) ?? 'ar',
      themeMode: switch (themeRaw) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      remindersEnabled: prefs.getBool(_kReminders) ?? true,
      syncBaseUrl: AppSettings.defaultSyncBaseUrl,
    );
  }

  Future<void> save(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kLocale, settings.localeCode);
    await prefs.setString(
      _kThemeMode,
      switch (settings.themeMode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      },
    );
    await prefs.setBool(_kReminders, settings.remindersEnabled);
  }
}
