import 'dart:async';
import 'dart:convert';

import 'package:daily_tasks_app/data/app_settings_store.dart';
import 'package:daily_tasks_app/data/notification_service.dart';
import 'package:daily_tasks_app/data/remote_task_datasource.dart';
import 'package:daily_tasks_app/data/sync_task_repository.dart';
import 'package:daily_tasks_app/data/voice_input_service.dart';
import 'package:daily_tasks_app/data/web_task_datasource.dart';
import 'package:daily_tasks_app/domain/task.dart';
import 'package:daily_tasks_app/domain/task_use_cases.dart';
import 'package:daily_tasks_app/main.dart';
import 'package:daily_tasks_app/presentation/auth_screen.dart';
import 'package:daily_tasks_app/presentation/home_screen.dart';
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

class _FakeVoiceInputService extends VoiceInputService {
  _FakeVoiceInputService({
    this.spokenText = 'شراء مستلزمات البيت',
    this.englishSpokenText = 'buy groceries',
  });

  final String spokenText;
  final String englishSpokenText;
  final List<String> requestedLanguages = [];

  @override
  Future<bool> startListening({
    required String preferredLangCode,
    required VoiceResultCallback onResult,
    VoiceErrorCallback? onError,
    VoiceStatusCallback? onListeningChanged,
  }) async {
    requestedLanguages.add(preferredLangCode);
    onListeningChanged?.call(true);
    onResult(
      preferredLangCode == 'en' ? englishSpokenText : spokenText,
      true,
    );
    onListeningChanged?.call(false);
    return true;
  }

  @override
  Future<void> stopListening() async {}

  @override
  Future<void> cancelListening() async {}
}

Map<String, Object> _mockAuthedPrefs({
  String token = 'test-session-token',
  String userId = 'user-1',
  String username = 'ahmed',
}) =>
    {
      'app_auth_token': token,
      'app_auth_user_id': userId,
      'app_auth_username': username,
      'app_last_owner_user_id': userId,
    };

http.Response _jsonResponse(Object body, [int statusCode = 200]) {
  return http.Response(
    jsonEncode(body),
    statusCode,
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );
}

TaskController _buildController({
  required Future<http.Response> Function(http.Request request) onHttpRequest,
  DateTime Function()? nowProvider,
  VoiceInputService? voiceInputService,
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
    voiceInputService: voiceInputService ?? _FakeVoiceInputService(),
  );
}

void main() {
  testWidgets(
      'DailyTasksApp toggles and deletes task immediately in UI without switching tabs',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(_mockAuthedPrefs());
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

  testWidgets(
      'Unauthenticated app shows AuthScreen and signs in with private session',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    String? seenAuthHeader;

    final controller = _buildController(
      onHttpRequest: (request) async {
        if (request.url.path == '/api/auth/login') {
          return _jsonResponse({
            'token': 'tok-ahmed',
            'user': {'id': 'u-ahmed', 'username': 'ahmed'},
          });
        }
        seenAuthHeader = request.headers['Authorization'];
        return _jsonResponse({
          'syncCursor': '2026-04-10T09:00:00.000Z',
          'appliedCount': 0,
          'tasks': [
            {
              'id': 'cloud-1',
              'title': 'مهمة خاصة بحساب أحمد',
              'isDone': false,
              'isStarred': false,
              'dueDate': '2026-04-10',
              'originDate': '2026-04-10',
              'repeatRule': 'none',
              'reminderAt': null,
              'reminderFired': false,
              'sortOrder': 0,
              'doneAt': null,
              'createdAt': '2026-04-10T09:00:00.000Z',
              'updatedAt': '2026-04-10T09:00:00.000Z',
              'deletedAt': null,
            },
          ],
        });
      },
    );
    await controller.initialize();

    await tester.pumpWidget(DailyTasksApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.byType(AuthScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);

    await tester.enterText(find.byType(TextField).at(0), 'ahmed');
    await tester.enterText(find.byType(TextField).at(1), 'secret123');
    await tester.ensureVisible(find.byType(FilledButton));
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('مهمة خاصة بحساب أحمد'), findsOneWidget);
    expect(seenAuthHeader, 'Bearer tok-ahmed');

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  test('logout clears local private tasks so switching users never leaks data',
      () async {
    SharedPreferences.setMockInitialValues(_mockAuthedPrefs(
      token: 'tok-a',
      userId: 'user-a',
      username: 'usera',
    ));

    final controller = _buildController(
      onHttpRequest: (request) async {
        if (request.url.path == '/api/auth/logout') {
          return http.Response(jsonEncode({'ok': true}), 200);
        }
        if (request.url.path == '/api/auth/login') {
          return http.Response(
            jsonEncode({
              'token': 'tok-b',
              'user': {'id': 'user-b', 'username': 'userb'},
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'syncCursor': '2026-04-10T09:00:00.000Z',
            'appliedCount': 0,
            'tasks': [],
          }),
          200,
        );
      },
    );

    await controller.initialize();
    await controller.addTask(title: 'مهمة سرية للمستخدم الأول');
    expect(controller.tasks.length, 1);
    expect(controller.pendingSyncCount, 1);

    await controller.logout();
    expect(controller.isAuthenticated, isFalse);
    expect(controller.tasks, isEmpty);
    expect(controller.pendingSyncCount, 0);

    final ok = await controller.login(username: 'userb', password: 'password123');
    expect(ok, isTrue);
    expect(controller.currentUsername, 'userb');
    expect(controller.tasks, isEmpty);
    expect(controller.pendingSyncCount, 0);

    controller.dispose();
  });

  test('TaskController queues offline changes over HTTP failure and syncs on recovery',
      () async {
    SharedPreferences.setMockInitialValues(_mockAuthedPrefs());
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
    SharedPreferences.setMockInitialValues(_mockAuthedPrefs());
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
    SharedPreferences.setMockInitialValues(_mockAuthedPrefs());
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

  testWidgets('Voice task FAB dictates mixed Arabic and English speech into task title and saves task',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(_mockAuthedPrefs());
    final fakeVoice = _FakeVoiceInputService(
      spokenText: 'مكالمة العميل',
      englishSpokenText: 'Client Meeting',
    );
    final controller = _buildController(
      onHttpRequest: (_) async => _jsonResponse({
        'syncCursor': '2026-04-10T09:00:00.000Z',
        'appliedCount': 0,
        'tasks': [],
      }),
      voiceInputService: fakeVoice,
    );
    await controller.initialize();

    await tester.pumpWidget(DailyTasksApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.mic_rounded));
    await tester.pumpAndSettle();

    expect(find.text('مكالمة العميل'), findsOneWidget);
    expect(fakeVoice.requestedLanguages, ['ar']);

    // Switch voice language to EN and dictate English phrase appended to Arabic
    await tester.ensureVisible(find.text('EN'));
    await tester.tap(find.text('EN'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.mic_none_rounded));
    await tester.pumpAndSettle();

    expect(find.text('مكالمة العميل Client Meeting'), findsOneWidget);
    expect(fakeVoice.requestedLanguages, ['ar', 'en']);

    await tester.ensureVisible(find.text('حفظ'));
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();

    expect(find.text('مكالمة العميل Client Meeting'), findsOneWidget);
    expect(controller.tasks.length, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  test('TaskController accepts 2000+ character task titles', () async {
    SharedPreferences.setMockInitialValues(_mockAuthedPrefs());
    final controller = _buildController(
      onHttpRequest: (_) async => _jsonResponse({
        'syncCursor': '2026-04-10T09:00:00.000Z',
        'appliedCount': 0,
        'tasks': [],
      }),
    );
    await controller.initialize();
    final longTitle = 'م' * 2000;
    await controller.addTask(title: longTitle);

    expect(controller.tasks.length, 1);
    expect(controller.tasks.first.title.length, 2000);
    controller.dispose();
  });
}
