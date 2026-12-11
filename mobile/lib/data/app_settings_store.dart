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
    this.syncApiToken = '',
  });

  final String localeCode;
  final ThemeMode themeMode;
  final bool remindersEnabled;
  final String syncBaseUrl;
  final String syncApiToken;

  bool get hasSyncConfigured => syncBaseUrl.trim().isNotEmpty;

  AppSettings copyWith({
    String? localeCode,
    ThemeMode? themeMode,
    bool? remindersEnabled,
    String? syncBaseUrl,
    String? syncApiToken,
  }) {
    return AppSettings(
      localeCode: localeCode ?? this.localeCode,
      themeMode: themeMode ?? this.themeMode,
      remindersEnabled: remindersEnabled ?? this.remindersEnabled,
      syncBaseUrl: syncBaseUrl ?? this.syncBaseUrl,
      syncApiToken: syncApiToken ?? this.syncApiToken,
    );
  }
}

class AppSettingsStore {
  static const _kLocale = 'app_locale_code';
  static const _kThemeMode = 'app_theme_mode';
  static const _kReminders = 'app_reminders_enabled';
  static const _kSyncUrl = 'app_sync_base_url';
  static const _kSyncToken = 'app_sync_api_token';

  Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final themeRaw = prefs.getString(_kThemeMode) ?? 'system';
    final savedUrl = prefs.getString(_kSyncUrl);
    final resolvedUrl = (savedUrl == null || savedUrl.trim().isEmpty)
        ? AppSettings.defaultSyncBaseUrl
        : savedUrl.trim();
    return AppSettings(
      localeCode: prefs.getString(_kLocale) ?? 'ar',
      themeMode: switch (themeRaw) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      remindersEnabled: prefs.getBool(_kReminders) ?? true,
      syncBaseUrl: resolvedUrl,
      syncApiToken: prefs.getString(_kSyncToken) ?? '',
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
    await prefs.setString(_kSyncUrl, settings.syncBaseUrl);
    await prefs.setString(_kSyncToken, settings.syncApiToken);
  }
}
