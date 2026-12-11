import 'dart:async';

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
import 'presentation/auth_screen.dart';
import 'presentation/home_screen.dart';
import 'presentation/task_controller.dart';

class HeadsUpReminderData {
  const HeadsUpReminderData({
    required this.title,
    required this.body,
  });

  final String title;
  final String body;
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  FlutterError.onError = (details) {
    FlutterError.presentError(details);
  };
  WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
    debugPrint('Unhandled async error: $error');
    return true;
  };

  final bannerNotifier = ValueNotifier<HeadsUpReminderData?>(null);
  Timer? bannerTimer;

  void showHeadsUpBanner(String title, String body) {
    bannerTimer?.cancel();
    bannerNotifier.value = HeadsUpReminderData(title: title, body: body);
    bannerTimer = Timer(const Duration(seconds: 6), () {
      bannerNotifier.value = null;
    });
  }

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
    onReminderBanner: showHeadsUpBanner,
  )..initialize();

  runApp(
    _AppLifecycleHost(
      controller: controller,
      bannerNotifier: bannerNotifier,
      onDisposeTimer: () {
        bannerTimer?.cancel();
        bannerNotifier.dispose();
      },
    ),
  );
}

class _AppLifecycleHost extends StatefulWidget {
  const _AppLifecycleHost({
    required this.controller,
    required this.bannerNotifier,
    required this.onDisposeTimer,
  });

  final TaskController controller;
  final ValueNotifier<HeadsUpReminderData?> bannerNotifier;
  final VoidCallback onDisposeTimer;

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
    widget.onDisposeTimer();
    widget.controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DailyTasksApp(
      controller: widget.controller,
      bannerNotifier: widget.bannerNotifier,
    );
  }
}

class DailyTasksApp extends StatelessWidget {
  const DailyTasksApp({
    super.key,
    required this.controller,
    this.bannerNotifier,
  });

  final TaskController controller;
  final ValueNotifier<HeadsUpReminderData?>? bannerNotifier;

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
          builder: (context, child) {
            if (bannerNotifier == null) {
              return child ?? const SizedBox.shrink();
            }
            return Stack(
              children: [
                if (child != null) child,
                _HeadsUpReminderOverlay(
                  bannerNotifier: bannerNotifier!,
                  headerText: controller.strings.reminderBannerHeader,
                ),
              ],
            );
          },
          home: controller.isLoading
              ? const Scaffold(
                  body: Center(child: CircularProgressIndicator()),
                )
              : controller.isAuthenticated
                  ? HomeScreen(controller: controller)
                  : AuthScreen(controller: controller),
        );
      },
    );
  }
}

class _HeadsUpReminderOverlay extends StatelessWidget {
  const _HeadsUpReminderOverlay({
    required this.bannerNotifier,
    required this.headerText,
  });

  final ValueNotifier<HeadsUpReminderData?> bannerNotifier;
  final String headerText;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<HeadsUpReminderData?>(
      valueListenable: bannerNotifier,
      builder: (context, data, _) {
        if (data == null) return const SizedBox.shrink();

        return Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Material(
                elevation: 10,
                borderRadius: BorderRadius.circular(16),
                color: Theme.of(context).colorScheme.primary,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => bannerNotifier.value = null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.2),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.notifications_active_rounded,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                headerText,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                data.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (data.body.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  data.body,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.close_rounded,
                            color: Colors.white,
                          ),
                          onPressed: () => bannerNotifier.value = null,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
