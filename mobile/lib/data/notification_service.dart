import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../domain/task.dart';

typedef NotificationActionHandler = Future<void> Function(
  String taskId,
  String? actionId,
);

/// Local reminders service supporting quick Done / Snooze notification actions
/// and graceful Android 14+ exact-alarm fallback.
class NotificationService {
  NotificationService();

  static const String actionDone = 'action_done';
  static const String actionSnooze10 = 'action_snooze_10';
  static const String _channelId = 'daily_tasks_reminders';
  static const String _channelName = 'تذكيرات المهام';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> initialize(NotificationActionHandler onAction) async {
    if (kIsWeb || _initialized) return;

    tz_data.initializeTimeZones();

    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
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

    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.requestNotificationsPermission();
    await androidPlugin?.requestExactAlarmsPermission();

    _initialized = true;
  }

  int _notificationIdFor(String taskId) => taskId.hashCode & 0x7fffffff;

  Future<void> scheduleTaskReminder(
    TaskItem task, {
    required String doneLabel,
    required String snoozeLabel,
  }) async {
    if (kIsWeb || !_initialized) return;
    final id = _notificationIdFor(task.id);

    final reminderAt = task.reminderAt;
    if (reminderAt == null || task.isDone || task.isDeleted) {
      await _plugin.cancel(id);
      return;
    }

    final scheduled = DateTime.tryParse(reminderAt);
    if (scheduled == null || scheduled.isBefore(DateTime.now())) {
      return;
    }

    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        importance: Importance.high,
        priority: Priority.high,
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
      iOS: const DarwinNotificationDetails(),
    );

    final tzScheduled = tz.TZDateTime.from(scheduled.toUtc(), tz.UTC);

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
      // Android 14+ may deny exact alarms; fall back cleanly to inexact scheduling.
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
    }
  }

  Future<void> cancelTaskReminder(String taskId) async {
    if (kIsWeb || !_initialized) return;
    await _plugin.cancel(_notificationIdFor(taskId));
  }

  Future<void> cancelAll() async {
    if (kIsWeb || !_initialized) return;
    await _plugin.cancelAll();
  }
}
