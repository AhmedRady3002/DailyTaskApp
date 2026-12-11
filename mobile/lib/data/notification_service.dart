import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../domain/task.dart';
import 'platform_bridge.dart';

typedef NotificationActionHandler = Future<void> Function(
  String taskId,
  String? actionId,
);

typedef ReminderBannerCallback = void Function(String title, String body);
typedef ReminderBodyFormatter = String Function(String dueDate);
typedef ReminderFiredCallback = Future<void> Function(String taskId);

/// Top-level background entry point required by `flutter_local_notifications`
/// in AOT release builds when notification action buttons are tapped.
@pragma('vm:entry-point')
void notificationTapBackground(NotificationResponse response) {}

class ReminderContentConfig {
  const ReminderContentConfig({
    required this.doneLabel,
    required this.snoozeLabel,
    required this.formatBody,
  });

  final String doneLabel;
  final String snoozeLabel;
  final ReminderBodyFormatter formatBody;
}

/// Local reminders service supporting WhatsApp-style heads-up Android/iOS
/// notifications with sound + quick actions, in-app precision timers on all
/// platforms, and Web Notification + audio chime.
class NotificationService {
  NotificationService();

  static const String actionDone = 'action_done';
  static const String actionSnooze10 = 'action_snooze_10';
  static const String _channelId = 'daily_tasks_reminders_v3';
  static const String _channelName = 'تذكيرات المهام';
  static const String _channelDescription =
      'تنبيهات وتذكيرات مواعيد المهام اليومية مع الصوت';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final Map<String, Timer> _inAppTimers = {};
  final Map<String, String> _scheduledAlarmKeys = {};
  final Set<String> _firedKeys = {};
  bool _initialized = false;
  ReminderBannerCallback? _onReminderBanner;
  ReminderFiredCallback? _onReminderFired;

  Future<void> initialize(
    NotificationActionHandler onAction, {
    ReminderBannerCallback? onReminderBanner,
    ReminderFiredCallback? onReminderFired,
  }) async {
    _onReminderBanner = onReminderBanner;
    _onReminderFired = onReminderFired;
    if (_initialized) return;

    if (kIsWeb) {
      _initialized = true;
      return;
    }

    try {
      tz_data.initializeTimeZones();

      const androidSettings =
          AndroidInitializationSettings('@mipmap/ic_launcher');
      const darwinSettings = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );

      const initSettings = InitializationSettings(
        android: androidSettings,
        iOS: darwinSettings,
      );

      await _plugin.initialize(
        initSettings,
        onDidReceiveNotificationResponse: (NotificationResponse response) {
          final taskId = response.payload;
          if (taskId != null && taskId.isNotEmpty) {
            onAction(taskId, response.actionId);
          }
        },
        onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
      );

      _initialized = true;
      await _setupAndroidChannelAndPermissions();
    } on PlatformException catch (err) {
      debugPrint('Notification initialization failed: $err');
    }
  }

  Future<void> _setupAndroidChannelAndPermissions() async {
    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin == null) return;

    const channel = AndroidNotificationChannel(
      _channelId,
      _channelName,
      description: _channelDescription,
      importance: Importance.max,
      playSound: true,
      enableVibration: true,
      showBadge: true,
      audioAttributesUsage: AudioAttributesUsage.notification,
    );
    await androidPlugin.createNotificationChannel(channel);
    try {
      await androidPlugin.requestNotificationsPermission();
    } on PlatformException catch (err) {
      debugPrint('Notification permission request failed: $err');
    }
  }

  Future<bool> hasExactAlarmPermission() async {
    if (kIsWeb || !_initialized) return true;
    try {
      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin == null) return true;
      return await androidPlugin.canScheduleExactNotifications() ?? true;
    } on PlatformException catch (err) {
      debugPrint('Failed checking exact alarm permission: $err');
      return true;
    }
  }

  Future<void> requestExactAlarmSettings() async {
    if (kIsWeb || !_initialized) return;
    try {
      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.requestExactAlarmsPermission();
    } on PlatformException catch (err) {
      debugPrint('Failed opening exact alarm settings: $err');
    }
  }

  String get webNotificationPermission =>
      kIsWeb ? getWebNotificationPermission() : 'granted';

  /// Must be called inside user click handlers on Web so browsers grant
  /// Notification permission and unlock Web Audio without autoplay blocking.
  Future<void> prepareUserGestureForReminders() async {
    if (kIsWeb) {
      unlockWebAudio();
      await requestWebNotificationPermission();
      return;
    }
    try {
      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.requestNotificationsPermission();
    } on PlatformException catch (err) {
      debugPrint('Permission gesture preparation failed: $err');
    }
  }

  int _notificationIdFor(String taskId) => taskId.hashCode & 0x7fffffff;

  NotificationDetails _buildNotificationDetails({
    required String title,
    required String body,
    required String doneLabel,
    required String snoozeLabel,
  }) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,
        importance: Importance.max,
        priority: Priority.max,
        playSound: true,
        enableVibration: true,
        ticker: title,
        channelShowBadge: true,
        audioAttributesUsage: AudioAttributesUsage.notification,
        category: AndroidNotificationCategory.reminder,
        visibility: NotificationVisibility.public,
        styleInformation: BigTextStyleInformation(body, contentTitle: title),
        actions: <AndroidNotificationAction>[
          AndroidNotificationAction(
            actionDone,
            doneLabel,
            showsUserInterface: true,
          ),
          AndroidNotificationAction(
            actionSnooze10,
            snoozeLabel,
            showsUserInterface: true,
          ),
        ],
      ),
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );
  }

  DateTime? _resolveEffectiveSchedule(TaskItem task, DateTime now) {
    final reminderAt = task.reminderAt;
    if (reminderAt == null || task.isDone || task.isDeleted) return null;

    final parsed = DateTime.tryParse(reminderAt);
    if (parsed == null) return null;

    var effectiveLocal = parsed.toLocal();
    final secondsPast = now.difference(effectiveLocal).inSeconds;
    if (secondsPast >= 0 && secondsPast < 60 && !task.reminderFired) {
      return now.add(const Duration(seconds: 5));
    }
    if (effectiveLocal.isBefore(now)) return null;
    return effectiveLocal;
  }

  Future<void> scheduleTaskReminder(
    TaskItem task,
    ReminderContentConfig content,
  ) async {
    if (!_initialized) return;

    final now = DateTime.now();
    final effectiveLocal = _resolveEffectiveSchedule(task, now);
    if (effectiveLocal == null) {
      await cancelTaskReminder(task.id);
      return;
    }

    final body = content.formatBody(task.dueDate);
    final fireKey = '${task.id}|${task.reminderAt}';
    _schedulePrecisionTimer(
      task,
      effectiveLocal.difference(now),
      fireKey: fireKey,
      body: body,
      content: content,
    );

    if (!kIsWeb) {
      final alarmKey =
          '$fireKey|${task.title}|$body|${content.doneLabel}|${content.snoozeLabel}';
      if (_scheduledAlarmKeys[task.id] != alarmKey) {
        final scheduled =
            await _schedulePlatformAlarm(task, effectiveLocal, body, content);
        if (scheduled) {
          _scheduledAlarmKeys[task.id] = alarmKey;
        }
      }
    }
  }

  Future<bool> _schedulePlatformAlarm(
    TaskItem task,
    DateTime effectiveLocal,
    String body,
    ReminderContentConfig content,
  ) async {
    final id = _notificationIdFor(task.id);
    final details = _buildNotificationDetails(
      title: task.title,
      body: body,
      doneLabel: content.doneLabel,
      snoozeLabel: content.snoozeLabel,
    );
    final tzScheduled = tz.TZDateTime.from(effectiveLocal.toUtc(), tz.UTC);

    Future<void> scheduleWithMode(AndroidScheduleMode mode) {
      return _plugin.zonedSchedule(
        id,
        task.title,
        body,
        tzScheduled,
        details,
        payload: task.id,
        androidScheduleMode: mode,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    }

    final canExact = await hasExactAlarmPermission();
    try {
      await scheduleWithMode(
        canExact
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
      );
      return true;
    } on PlatformException catch (err) {
      debugPrint('Exact schedule failed, falling back to inexact: $err');
      try {
        await scheduleWithMode(AndroidScheduleMode.inexactAllowWhileIdle);
        return true;
      } on PlatformException catch (fallbackErr) {
        debugPrint('Inexact schedule failed: $fallbackErr');
        return false;
      }
    }
  }

  void _schedulePrecisionTimer(
    TaskItem task,
    Duration delay, {
    required String fireKey,
    required String body,
    required ReminderContentConfig content,
  }) {
    _inAppTimers[task.id]?.cancel();
    if (_firedKeys.contains(fireKey)) return;

    const maxChunk = Duration(hours: 12);
    if (delay > maxChunk) {
      _inAppTimers[task.id] = Timer(maxChunk, () {
        _schedulePrecisionTimer(
          task,
          delay - maxChunk,
          fireKey: fireKey,
          body: body,
          content: content,
        );
      });
      return;
    }

    _inAppTimers[task.id] = Timer(delay, () async {
      _inAppTimers.remove(task.id);
      if (_firedKeys.contains(fireKey)) return;
      _firedKeys.add(fireKey);

      await _deliverFiredReminder(task, body, content);
    });
  }

  Future<void> _deliverFiredReminder(
    TaskItem task,
    String body,
    ReminderContentConfig content,
  ) async {
    if (kIsWeb) {
      showWebNotification(task.title, body);
    } else {
      await _cancelPlatformAlarm(task.id);
      try {
        await _plugin.show(
          _notificationIdFor(task.id),
          task.title,
          body,
          _buildNotificationDetails(
            title: task.title,
            body: body,
            doneLabel: content.doneLabel,
            snoozeLabel: content.snoozeLabel,
          ),
          payload: task.id,
        );
      } on PlatformException catch (err) {
        debugPrint('Foreground notification display failed: $err');
      }
    }

    _onReminderBanner?.call(task.title, body);
    await _onReminderFired?.call(task.id);
  }

  Future<void> syncAllReminders(
    List<TaskItem> tasks,
    ReminderContentConfig content,
  ) async {
    if (!_initialized) return;
    for (final task in tasks) {
      await scheduleTaskReminder(task, content);
    }
  }

  Future<void> showTestNotification({
    required String title,
    required String body,
    required String doneLabel,
    required String snoozeLabel,
  }) async {
    await prepareUserGestureForReminders();

    if (kIsWeb) {
      showWebNotification(title, body);
      _onReminderBanner?.call(title, body);
      return;
    }

    if (!_initialized) return;

    try {
      await _plugin.show(
        999999,
        title,
        body,
        _buildNotificationDetails(
          title: title,
          body: body,
          doneLabel: doneLabel,
          snoozeLabel: snoozeLabel,
        ),
      );
    } on PlatformException catch (err) {
      debugPrint('Test notification failed: $err');
    }
    _onReminderBanner?.call(title, body);
  }

  Future<void> _cancelPlatformAlarm(String taskId) async {
    _scheduledAlarmKeys.remove(taskId);
    if (kIsWeb || !_initialized) return;
    try {
      await _plugin.cancel(_notificationIdFor(taskId));
    } on PlatformException catch (err) {
      debugPrint('Failed cancelling reminder $taskId: $err');
    }
  }

  Future<void> cancelTaskReminder(String taskId) async {
    _inAppTimers.remove(taskId)?.cancel();
    await _cancelPlatformAlarm(taskId);
  }

  Future<void> cancelAll() async {
    disposeTimers();
    _scheduledAlarmKeys.clear();
    _firedKeys.clear();
    if (kIsWeb || !_initialized) return;
    try {
      await _plugin.cancelAll();
    } on PlatformException catch (err) {
      debugPrint('Failed cancelling all reminders: $err');
    }
  }

  void disposeTimers() {
    for (final timer in _inAppTimers.values) {
      timer.cancel();
    }
    _inAppTimers.clear();
  }
}
