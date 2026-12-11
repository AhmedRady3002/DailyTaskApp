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

typedef WebReminderCallback = void Function(String title, String body);

/// Local reminders service supporting Android/iOS scheduled notifications
/// with sound + quick Done/Snooze actions, plus Web Notification + audio chime.
class NotificationService {
  NotificationService();

  static const String actionDone = 'action_done';
  static const String actionSnooze10 = 'action_snooze_10';
  static const String _channelId = 'daily_tasks_reminders_v2';
  static const String _channelName = 'تذكيرات المهام';
  static const String _channelDescription = 'تنبيهات وتذكيرات مواعيد المهام اليومية';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final Map<String, Timer> _webTimers = {};
  bool _initialized = false;
  WebReminderCallback? _onWebReminder;

  Future<void> initialize(
    NotificationActionHandler onAction, {
    WebReminderCallback? onWebReminder,
  }) async {
    _onWebReminder = onWebReminder;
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
    } catch (_) {
      // Keep app operational even if notification plugin fails on an unsupported device.
    }
  }

  int _notificationIdFor(String taskId) => taskId.hashCode & 0x7fffffff;

  NotificationDetails _buildNotificationDetails({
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
        audioAttributesUsage: AudioAttributesUsage.notification,
        category: AndroidNotificationCategory.reminder,
        visibility: NotificationVisibility.public,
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
      await requestWebNotificationPermission();
      _scheduleWebTimer(task, effectiveLocal.difference(now));
      return;
    }

    final id = _notificationIdFor(task.id);
    final details = _buildNotificationDetails(
      doneLabel: doneLabel,
      snoozeLabel: snoozeLabel,
    );
    final tzScheduled = tz.TZDateTime.from(effectiveLocal.toUtc(), tz.UTC);

    try {
      await _plugin.zonedSchedule(
        id,
        task.title,
        task.dueDate,
        tzScheduled,
        details,
        payload: task.id,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    } on PlatformException {
      try {
        await _plugin.zonedSchedule(
          id,
          task.title,
          task.dueDate,
          tzScheduled,
          details,
          payload: task.id,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
        );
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
      showWebNotification(task.title, task.dueDate);
      _onWebReminder?.call(task.title, task.dueDate);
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
    if (kIsWeb) {
      await requestWebNotificationPermission();
      showWebNotification(title, body);
      _onWebReminder?.call(title, body);
      return;
    }

    if (!_initialized) return;

    try {
      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.requestNotificationsPermission();

      await _plugin.show(
        999999,
        title,
        body,
        _buildNotificationDetails(
          doneLabel: doneLabel,
          snoozeLabel: snoozeLabel,
        ),
      );
    } catch (_) {}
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
