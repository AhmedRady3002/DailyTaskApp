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

  final messengerKey = GlobalKey<ScaffoldMessengerState>();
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
    onWebReminder: (title, body) {
      messengerKey.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 6),
            content: Text('$title • $body'),
          ),
        );
    },
  )..initialize();

  runApp(
    _AppLifecycleHost(
      controller: controller,
      messengerKey: messengerKey,
    ),
  );
}

class _AppLifecycleHost extends StatefulWidget {
  const _AppLifecycleHost({
    required this.controller,
    required this.messengerKey,
  });

  final TaskController controller;
  final GlobalKey<ScaffoldMessengerState> messengerKey;

  @override
  State<_AppLifecycleHost> createState() => _AppLifecycleHostState();
}

class _AppLifecycleHostState extends State<_AppLifecycleHost>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.controller.onAppResumed();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DailyTasksApp(
      controller: widget.controller,
      scaffoldMessengerKey: widget.messengerKey,
    );
  }
}

class DailyTasksApp extends StatelessWidget {
  const DailyTasksApp({
    super.key,
    required this.controller,
    this.scaffoldMessengerKey,
  });

  final TaskController controller;
  final GlobalKey<ScaffoldMessengerState>? scaffoldMessengerKey;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final settings = controller.settings;

        return MaterialApp(
          debugShowCheckedModeBanner: false,
          scaffoldMessengerKey: scaffoldMessengerKey,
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
