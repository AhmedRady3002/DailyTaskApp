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

/// Local reminders service supporting WhatsApp-style heads-up Android/iOS
/// notifications with sound + quick actions, and Web Notification + audio chime.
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
  final Map<String, Timer> _webTimers = {};
  bool _initialized = false;
  ReminderBannerCallback? _onReminderBanner;

  Future<void> initialize(
    NotificationActionHandler onAction, {
    ReminderBannerCallback? onWebReminder,
  }) async {
    _onReminderBanner = onWebReminder;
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
      );

      _initialized = true;

      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin != null) {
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
        } catch (_) {}
        try {
          await androidPlugin.requestExactAlarmsPermission();
        } catch (_) {}
      }
    } catch (_) {}
  }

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
    } catch (_) {}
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
        styleInformation: BigTextStyleInformation(
          body,
          contentTitle: title,
        ),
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

  Future<void> scheduleTaskReminder(
    TaskItem task, {
    required String doneLabel,
    required String snoozeLabel,
  }) async {
    if (!_initialized) return;

    final reminderAt = task.reminderAt;
    if (reminderAt == null || task.isDone || task.isDeleted) {
      await cancelTaskReminder(task.id);
      return;
    }

    final parsed = DateTime.tryParse(reminderAt);
    if (parsed == null) return;

    final now = DateTime.now();
    var effectiveLocal = parsed.toLocal();
    final secondsPast = now.difference(effectiveLocal).inSeconds;
    if (secondsPast >= 0 && secondsPast < 60 && !task.reminderFired) {
      effectiveLocal = now.add(const Duration(seconds: 5));
    } else if (effectiveLocal.isBefore(now)) {
      await cancelTaskReminder(task.id);
      return;
    }

    if (kIsWeb) {
      _scheduleWebTimer(task, effectiveLocal.difference(now));
      return;
    }

    final id = _notificationIdFor(task.id);
    final details = _buildNotificationDetails(
      title: task.title,
      body: 'موعد المهمة: ${task.dueDate}',
      doneLabel: doneLabel,
      snoozeLabel: snoozeLabel,
    );
    final tzScheduled = tz.TZDateTime.from(effectiveLocal.toUtc(), tz.UTC);

    Future<void> scheduleWithMode(AndroidScheduleMode mode) {
      return _plugin.zonedSchedule(
        id,
        task.title,
        'موعد المهمة: ${task.dueDate}',
        tzScheduled,
        details,
        payload: task.id,
        androidScheduleMode: mode,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    }

    try {
      await scheduleWithMode(AndroidScheduleMode.alarmClock);
    } on PlatformException {
      try {
        await scheduleWithMode(AndroidScheduleMode.exactAllowWhileIdle);
      } on PlatformException {
        try {
          await scheduleWithMode(AndroidScheduleMode.inexactAllowWhileIdle);
        } catch (_) {}
      } catch (_) {}
    } catch (_) {}
  }

  void _scheduleWebTimer(TaskItem task, Duration delay) {
    _webTimers[task.id]?.cancel();
    const maxChunk = Duration(hours: 12);
    if (delay > maxChunk) {
      _webTimers[task.id] = Timer(maxChunk, () {
        _scheduleWebTimer(task, delay - maxChunk);
      });
      return;
    }

    _webTimers[task.id] = Timer(delay, () {
      _webTimers.remove(task.id);
      showWebNotification(task.title, 'موعد المهمة: ${task.dueDate}');
      _onReminderBanner?.call(task.title, task.dueDate);
    });
  }

  Future<void> syncAllReminders(
    List<TaskItem> tasks, {
    required String doneLabel,
    required String snoozeLabel,
  }) async {
    if (!_initialized) return;
    for (final task in tasks) {
      await scheduleTaskReminder(
        task,
        doneLabel: doneLabel,
        snoozeLabel: snoozeLabel,
      );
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
    } catch (_) {}
    _onReminderBanner?.call(title, body);
  }

  Future<void> cancelTaskReminder(String taskId) async {
    if (kIsWeb) {
      _webTimers.remove(taskId)?.cancel();
      return;
    }
    if (!_initialized) return;
    try {
      await _plugin.cancel(_notificationIdFor(taskId));
    } catch (_) {}
  }

  Future<void> cancelAll() async {
    if (kIsWeb) {
      for (final timer in _webTimers.values) {
        timer.cancel();
      }
      _webTimers.clear();
      return;
    }
    if (!_initialized) return;
    try {
      await _plugin.cancelAll();
    } catch (_) {}
  }
}
