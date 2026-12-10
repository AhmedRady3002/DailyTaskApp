import 'package:flutter/material.dart';

import '../domain/task.dart';
import 'quick_add_bar.dart';
import 'settings_sheet.dart';
import 'task_controller.dart';
import 'task_tile.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.controller});

  final TaskController controller;

  Future<void> _openCreate(BuildContext context) async {
    final result = await showTaskEditorSheet(
      context,
      strings: controller.strings,
    );
    if (result == null) return;

    await controller.addTask(
      title: result.title,
      dueDate: result.dueDate,
      isStarred: result.isStarred,
      repeatRule: result.repeatRule,
      reminderAt: result.reminderAt,
    );
  }

  Future<void> _openEdit(BuildContext context, TaskItem task) async {
    final result = await showTaskEditorSheet(
      context,
      strings: controller.strings,
      initialTask: task,
    );
    if (result == null) return;

    await controller.editTask(
      task,
      title: result.title,
      dueDate: result.dueDate,
      isStarred: result.isStarred,
      repeatRule: result.repeatRule,
      reminderAt: result.reminderAt,
      clearReminder: result.clearReminder,
    );
  }

  Future<void> _deleteWithUndo(BuildContext context, TaskItem task) async {
    final strings = controller.strings;
    await controller.deleteTask(task);
    if (!context.mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 5),
          content: Text('${strings.deletedMessage}: ${task.title}'),
          action: SnackBarAction(
            label: strings.undo,
            onPressed: () => controller.restoreTask(task.id),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final s = controller.strings;
        final tasks = controller.tasks;

        return Scaffold(
          appBar: AppBar(
            title: Text(s.appTitle),
            actions: [
              if (controller.hasCompletedTasks)
                TextButton.icon(
                  onPressed: controller.clearCompleted,
                  icon: const Icon(Icons.cleaning_services_outlined, size: 18),
                  label: Text(s.clearCompleted),
                ),
              if (controller.settings.hasSyncConfigured)
                IconButton(
                  tooltip: s.syncNow,
                  onPressed:
                      controller.isSyncing ? null : () => controller.syncNow(),
                  icon: controller.isSyncing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.cloud_sync_outlined),
                ),
              IconButton(
                tooltip: s.settingsTitle,
                icon: const Icon(Icons.settings_outlined),
                onPressed: () =>
                    showSettingsSheet(context, controller: controller),
              ),
            ],
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<TaskScope>(
                    segments: [
                      ButtonSegment(
                        value: TaskScope.today,
                        label: Text(s.todayTab),
                        icon: const Icon(Icons.today_outlined),
                      ),
                      ButtonSegment(
                        value: TaskScope.upcoming,
                        label: Text(s.upcomingTab),
                        icon: const Icon(Icons.upcoming_outlined),
                      ),
                    ],
                    selected: {controller.scope},
                    onSelectionChanged: (sel) =>
                        controller.setScope(sel.first),
                  ),
                ),
              ),
              Expanded(
                child: controller.isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : tasks.isEmpty
                        ? Center(
                            child: Text(
                              controller.scope == TaskScope.today
                                  ? s.emptyToday
                                  : s.emptyUpcoming,
                              style: Theme.of(context).textTheme.bodyLarge,
                            ),
                          )
                        : controller.scope == TaskScope.today
                            ? ReorderableListView.builder(
                                buildDefaultDragHandles: false,
                                padding: const EdgeInsets.only(bottom: 88),
                                itemCount: tasks.length,
                                onReorder: controller.reorderTasks,
                                itemBuilder: (ctx, idx) {
                                  final task = tasks[idx];
                                  return KeyedSubtree(
                                    key: ValueKey(task.id),
                                    child: TaskTile(
                                      task: task,
                                      strings: s,
                                      showDueDate: false,
                                      dragIndex: task.isDone ? null : idx,
                                      onToggleDone: () =>
                                          controller.toggleDone(task),
                                      onToggleStar: () =>
                                          controller.toggleStar(task),
                                      onEdit: () => _openEdit(ctx, task),
                                      onDelete: () =>
                                          _deleteWithUndo(ctx, task),
                                    ),
                                  );
                                },
                              )
                            : ListView.builder(
                                padding: const EdgeInsets.only(bottom: 88),
                                itemCount: tasks.length,
                                itemBuilder: (ctx, idx) {
                                  final task = tasks[idx];
                                  return TaskTile(
                                    task: task,
                                    strings: s,
                                    showDueDate: true,
                                    onToggleDone: () =>
                                        controller.toggleDone(task),
                                    onToggleStar: () =>
                                        controller.toggleStar(task),
                                    onEdit: () => _openEdit(ctx, task),
                                    onDelete: () => _deleteWithUndo(ctx, task),
                                  );
                                },
                              ),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _openCreate(context),
            icon: const Icon(Icons.add_rounded),
            label: Text(s.addTaskTitle),
          ),
        );
      },
    );
  }
}
