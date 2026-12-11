import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'task_controller.dart';

Future<void> showSettingsSheet(
  BuildContext context, {
  required TaskController controller,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _SettingsSheet(controller: controller),
  );
}

class _SettingsSheet extends StatelessWidget {
  const _SettingsSheet({required this.controller});

  final TaskController controller;

  Future<void> _confirmLogout(BuildContext context) async {
    final s = controller.strings;
    final hasPending = controller.pendingSyncCount > 0;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(s.logoutConfirmTitle),
        content: Text(
          hasPending
              ? '${s.logoutConfirmBody}\n\n${s.logoutPendingWarning}'
              : s.logoutConfirmBody,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: Text(s.logoutButton),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      if (context.mounted) {
        Navigator.of(context).pop();
      }
      await controller.logout();
    }
  }

  String _formatSyncStatus(TaskController controller) {
    final s = controller.strings;
    final baseStatus = switch (controller.syncState) {
      SyncState.syncing => s.syncInProgress,
      SyncState.synced => s.syncDone,
      SyncState.offline => s.syncOfflineQueued,
      SyncState.error => controller.statusMessage ?? s.syncErrorGeneric,
      SyncState.idle => s.syncAutoActive,
    };

    final parts = <String>[baseStatus];
    if (controller.pendingSyncCount > 0) {
      parts.add('${s.syncPendingLabel}: ${controller.pendingSyncCount}');
    }
    final syncedAt = controller.lastSyncedAt;
    if (syncedAt != null && syncedAt.isNotEmpty) {
      final rawIso = syncedAt.split('|').first;
      final dt = DateTime.tryParse(rawIso)?.toLocal();
      if (dt != null) {
        final hh = dt.hour.toString().padLeft(2, '0');
        final mm = dt.minute.toString().padLeft(2, '0');
        parts.add('$hh:$mm');
      }
    }
    return parts.join(' • ');
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final settings = controller.settings;
        final strings = controller.strings;
        final bottomInset = MediaQuery.of(context).viewInsets.bottom;
        final webPerm = controller.webNotificationPermission;

        return Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, bottomInset + 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  strings.settingsTitle,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                Text(
                  strings.languageLabel,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(value: 'ar', label: Text(strings.arabicLabel)),
                    ButtonSegment(value: 'en', label: Text(strings.englishLabel)),
                  ],
                  selected: {settings.localeCode},
                  onSelectionChanged: (sel) {
                    controller.updateSettings(
                      settings.copyWith(localeCode: sel.first),
                    );
                  },
                ),
                const SizedBox(height: 16),
                Text(
                  strings.themeLabel,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                SegmentedButton<ThemeMode>(
                  segments: [
                    ButtonSegment(
                      value: ThemeMode.system,
                      label: Text(strings.themeSystem),
                    ),
                    ButtonSegment(
                      value: ThemeMode.light,
                      label: Text(strings.themeLight),
                    ),
                    ButtonSegment(
                      value: ThemeMode.dark,
                      label: Text(strings.themeDark),
                    ),
                  ],
                  selected: {settings.themeMode},
                  onSelectionChanged: (sel) {
                    controller.updateSettings(
                      settings.copyWith(themeMode: sel.first),
                    );
                  },
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(strings.remindersLabel),
                  value: settings.remindersEnabled,
                  onChanged: (enabled) {
                    controller.updateSettings(
                      settings.copyWith(remindersEnabled: enabled),
                    );
                  },
                ),
                if (settings.remindersEnabled) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => controller.sendTestNotification(),
                        icon: const Icon(Icons.notifications_active_outlined),
                        label: Text(strings.testNotification),
                      ),
                      if (!kIsWeb && !controller.canScheduleExactAlarms)
                        OutlinedButton.icon(
                          onPressed: () =>
                              controller.requestExactAlarmSettings(),
                          icon: const Icon(Icons.alarm_on_outlined),
                          label: Text(strings.exactAlarmTitle),
                        ),
                    ],
                  ),
                  if (kIsWeb && webPerm == 'denied') ...[
                    const SizedBox(height: 8),
                    Text(
                      strings.webNotifBlockedHint,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context).colorScheme.error,
                          ),
                    ),
                  ],
                ],
                const Divider(height: 24),
                Row(
                  children: [
                    Icon(
                      controller.syncState == SyncState.offline
                          ? Icons.cloud_off_outlined
                          : Icons.cloud_done_outlined,
                      size: 18,
                      color: controller.syncState == SyncState.offline
                          ? Colors.amber.shade700
                          : Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.cloudSyncTitle,
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _formatSyncStatus(controller),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (controller.currentUsername != null) ...[
                  const Divider(height: 24),
                  Row(
                    children: [
                      const Icon(Icons.person_outline, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              strings.signedInAs,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                            Text(
                              controller.currentUsername!,
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _confirmLogout(context),
                        icon: const Icon(Icons.logout_rounded, size: 18),
                        label: Text(strings.logoutButton),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
