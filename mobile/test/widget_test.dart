import 'dart:async';
import 'dart:convert';

import 'package:daily_tasks_app/data/app_settings_store.dart';
import 'package:daily_tasks_app/data/notification_service.dart';
import 'package:daily_tasks_app/data/remote_task_datasource.dart';
import 'package:daily_tasks_app/data/sync_task_repository.dart';
import 'package:daily_tasks_app/data/web_task_datasource.dart';
import 'package:daily_tasks_app/domain/task.dart';
import 'package:daily_tasks_app/domain/task_use_cases.dart';
import 'package:daily_tasks_app/main.dart';
import 'package:daily_tasks_app/presentation/task_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopNotificationService extends NotificationService {
  @override
  Future<void> initialize(
    NotificationActionHandler onAction, {
    ReminderBannerCallback? onReminderBanner,
    ReminderFiredCallback? onReminderFired,
  }) async {}

  @override
  Future<void> scheduleTaskReminder(
    TaskItem task,
    ReminderContentConfig content,
  ) async {}

  @override
  Future<void> syncAllReminders(
    List<TaskItem> tasks,
    ReminderContentConfig content,
  ) async {}

  @override
  Future<void> showTestNotification({
    required String title,
    required String body,
    required String doneLabel,
    required String snoozeLabel,
  }) async {}

  @override
  Future<void> cancelTaskReminder(String taskId) async {}

  @override
  Future<void> cancelAll() async {}
}

TaskController _buildController({
  required Future<http.Response> Function(http.Request request) onHttpRequest,
  DateTime Function()? nowProvider,
}) {
  final store = WebTaskDatasource();
  final remote = RemoteTaskDatasource(client: MockClient(onHttpRequest));
  final repository = SyncTaskRepository(local: store, remote: remote);
  var seq = 1;
  final useCases = TaskUseCases(
    repository: repository,
    generateId: () => 't-${seq++}',
    nowProvider: nowProvider ?? () => DateTime.utc(2026, 4, 10, 9, 0),
  );
  return TaskController(
    useCases: useCases,
    settingsStore: AppSettingsStore(),
    notificationService: _NoopNotificationService(),
  );
}

void main() {
  testWidgets(
      'DailyTasksApp toggles and deletes task immediately in UI without switching tabs',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = _buildController(
      onHttpRequest: (_) async => http.Response(
        jsonEncode({
          'syncCursor': '2026-04-10T09:00:00.000Z',
          'appliedCount': 0,
          'tasks': [],
        }),
        200,
      ),
    );
    await controller.initialize();
    await controller.addTask(title: 'مراجعة الخطة');

    await tester.pumpWidget(DailyTasksApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('المهام اليومية'), findsOneWidget);
    expect(find.text('مراجعة الخطة'), findsOneWidget);
    expect(tester.widget<Checkbox>(find.byType(Checkbox).first).value, isFalse);

    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(find.byType(Checkbox).first).value, isTrue);
    expect(find.text('تنظيف المنجزة'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline_rounded).first);
    await tester.pumpAndSettle();
    expect(find.text('مراجعة الخطة'), findsNothing);
    expect(find.textContaining('تم حذف المهمة'), findsOneWidget);
    expect(find.text('تراجع'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  test('TaskController queues offline changes over HTTP failure and syncs on recovery',
      () async {
    SharedPreferences.setMockInitialValues({});
    var failNetwork = true;
    final pushedTitles = <String>[];

    final controller = _buildController(
      onHttpRequest: (request) async {
        if (failNetwork) {
          throw http.ClientException('Network unreachable', request.url);
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final changes = body['changes'] as List<dynamic>;
        for (final item in changes) {
          pushedTitles.add((item as Map<String, dynamic>)['title'] as String);
        }
        return http.Response(
          jsonEncode({
            'syncCursor': '2026-04-10T09:05:00.000Z',
            'appliedCount': changes.length,
            'tasks': const [],
          }),
          200,
        );
      },
    );

    await controller.initialize();
    await Future<void>.delayed(Duration.zero);
    await controller.addTask(title: 'مهمة أوفلاين');
    await controller.syncNow();

    expect(controller.syncState, SyncState.offline);
    expect(controller.pendingSyncCount, 1);

    failNetwork = false;
    await controller.syncNow();

    expect(controller.syncState, SyncState.synced);
    expect(controller.pendingSyncCount, 0);
    expect(pushedTitles, ['مهمة أوفلاين']);

    controller.dispose();
  });

  test('TaskController marks malformed sync payload as error rather than offline',
      () async {
    SharedPreferences.setMockInitialValues({});
    final controller = _buildController(
      onHttpRequest: (_) async => http.Response('not-valid-json', 200),
    );

    await controller.initialize();
    await Future<void>.delayed(Duration.zero);
    await controller.syncNow();

    expect(controller.syncState, SyncState.error);
    controller.dispose();
  });

  test('TaskController queues follow-up sync when task is mutated during in-flight sync',
      () async {
    SharedPreferences.setMockInitialValues({});
    final firstSyncStarted = Completer<void>();
    final releaseFirstSync = Completer<void>();
    var requestCount = 0;
    final pushedCounts = <int>[];

    final controller = _buildController(
      onHttpRequest: (request) async {
        requestCount++;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        pushedCounts.add((body['changes'] as List<dynamic>).length);
        if (requestCount == 1) {
          if (!firstSyncStarted.isCompleted) firstSyncStarted.complete();
          await releaseFirstSync.future;
        }
        return http.Response(
          jsonEncode({
            'syncCursor': '2026-04-10T09:05:0$requestCount.000Z',
            'appliedCount': pushedCounts.last,
            'tasks': const [],
          }),
          200,
        );
      },
    );

    await controller.initialize();
    await firstSyncStarted.future;

    await controller.addTask(title: 'تعديل أثناء المزامنة');
    releaseFirstSync.complete();
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(requestCount, greaterThanOrEqualTo(2));
    expect(pushedCounts.last, 1);
    expect(controller.pendingSyncCount, 0);

    controller.dispose();
  });
}
