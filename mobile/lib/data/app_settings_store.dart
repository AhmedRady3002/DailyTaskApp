import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/task_repository.dart';

class AppSettings {
  static const String defaultSyncBaseUrl =
      'https://daily-tasks-api.a-rady3002.workers.dev';

  const AppSettings({
    this.localeCode = 'ar',
    this.themeMode = ThemeMode.system,
    this.remindersEnabled = true,
    this.syncBaseUrl = defaultSyncBaseUrl,
    this.authSession,
    this.lastOwnerUserId,
  });

  final String localeCode;
  final ThemeMode themeMode;
  final bool remindersEnabled;
  final String syncBaseUrl;
  final AuthSession? authSession;
  final String? lastOwnerUserId;

  bool get isAuthenticated =>
      authSession != null &&
      authSession!.token.isNotEmpty &&
      authSession!.userId.isNotEmpty;

  AppSettings copyWith({
    String? localeCode,
    ThemeMode? themeMode,
    bool? remindersEnabled,
    String? syncBaseUrl,
    AuthSession? authSession,
    bool clearAuthSession = false,
    String? lastOwnerUserId,
    bool clearLastOwnerUserId = false,
  }) {
    return AppSettings(
      localeCode: localeCode ?? this.localeCode,
      themeMode: themeMode ?? this.themeMode,
      remindersEnabled: remindersEnabled ?? this.remindersEnabled,
      syncBaseUrl: syncBaseUrl ?? this.syncBaseUrl,
      authSession:
          clearAuthSession ? null : (authSession ?? this.authSession),
      lastOwnerUserId: clearLastOwnerUserId
          ? null
          : (lastOwnerUserId ?? this.lastOwnerUserId),
    );
  }
}

class AppSettingsStore {
  static const _kLocale = 'app_locale_code';
  static const _kThemeMode = 'app_theme_mode';
  static const _kReminders = 'app_reminders_enabled';
  static const _kAuthToken = 'app_auth_token';
  static const _kAuthUserId = 'app_auth_user_id';
  static const _kAuthUsername = 'app_auth_username';
  static const _kLastOwnerUserId = 'app_last_owner_user_id';

  Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final themeRaw = prefs.getString(_kThemeMode) ?? 'system';
    final token = prefs.getString(_kAuthToken);
    final userId = prefs.getString(_kAuthUserId);
    final username = prefs.getString(_kAuthUsername);

    AuthSession? session;
    if (token != null &&
        token.isNotEmpty &&
        userId != null &&
        userId.isNotEmpty &&
        username != null &&
        username.isNotEmpty) {
      session = AuthSession(token: token, userId: userId, username: username);
    }

    return AppSettings(
      localeCode: prefs.getString(_kLocale) ?? 'ar',
      themeMode: switch (themeRaw) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      remindersEnabled: prefs.getBool(_kReminders) ?? true,
      syncBaseUrl: AppSettings.defaultSyncBaseUrl,
      authSession: session,
      lastOwnerUserId: prefs.getString(_kLastOwnerUserId),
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

    final session = settings.authSession;
    if (session != null) {
      await prefs.setString(_kAuthToken, session.token);
      await prefs.setString(_kAuthUserId, session.userId);
      await prefs.setString(_kAuthUsername, session.username);
    } else {
      await prefs.remove(_kAuthToken);
      await prefs.remove(_kAuthUserId);
      await prefs.remove(_kAuthUsername);
    }

    if (settings.lastOwnerUserId != null &&
        settings.lastOwnerUserId!.isNotEmpty) {
      await prefs.setString(_kLastOwnerUserId, settings.lastOwnerUserId!);
    } else {
      await prefs.remove(_kLastOwnerUserId);
    }
  }
}
