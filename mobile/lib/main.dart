import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:uuid/uuid.dart';

import 'data/app_settings_store.dart';
import 'data/local_task_datasource.dart';
import 'data/local_task_store.dart';
import 'data/notification_service.dart';
import 'data/remote_task_datasource.dart';
import 'data/sync_task_repository.dart';
import 'data/web_task_datasource.dart';
import 'domain/task_use_cases.dart';
import 'presentation/home_screen.dart';
import 'presentation/task_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  const uuid = Uuid();
  final LocalTaskStore localDatasource =
      kIsWeb ? WebTaskDatasource() : SqliteTaskDatasource();
  final remoteDatasource = RemoteTaskDatasource();
  final repository = SyncTaskRepository(
    local: localDatasource,
    remote: remoteDatasource,
  );
  final useCases = TaskUseCases(
    repository: repository,
    generateId: uuid.v4,
  );
  final controller = TaskController(
    useCases: useCases,
    settingsStore: AppSettingsStore(),
    notificationService: NotificationService(),
  )..initialize();

  runApp(DailyTasksApp(controller: controller));
}

class DailyTasksApp extends StatelessWidget {
  const DailyTasksApp({super.key, required this.controller});

  final TaskController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final settings = controller.settings;

        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: controller.strings.appTitle,
          locale: Locale(settings.localeCode),
          supportedLocales: const [
            Locale('ar'),
            Locale('en'),
          ],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          themeMode: settings.themeMode,
          theme: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: const Color(0xFF0F766E),
            brightness: Brightness.light,
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: const Color(0xFF14B8A6),
            brightness: Brightness.dark,
          ),
          home: HomeScreen(controller: controller),
        );
      },
    );
  }
}
