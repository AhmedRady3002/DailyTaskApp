import 'dart:async';

import 'package:flutter/material.dart';

import '../data/app_settings_store.dart';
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

class _SettingsSheet extends StatefulWidget {
  const _SettingsSheet({required this.controller});

  final TaskController controller;

  @override
  State<_SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<_SettingsSheet> {
  late TextEditingController _urlController;
  late TextEditingController _tokenController;

  @override
  void initState() {
    super.initState();
    final s = widget.controller.settings;
    _urlController = TextEditingController(
      text: s.syncBaseUrl.isEmpty
          ? AppSettings.defaultSyncBaseUrl
          : s.syncBaseUrl,
    );
    _tokenController = TextEditingController(text: s.syncApiToken);
  }

  @override
  void dispose() {
    final nextUrl = _urlController.text.trim();
    final nextToken = _tokenController.text.trim();
    final current = widget.controller.settings;
    final tokenChanged = nextToken != current.syncApiToken;
    final urlChanged =
        current.syncBaseUrl.isNotEmpty && nextUrl != current.syncBaseUrl;
    if (tokenChanged || urlChanged) {
      unawaited(
        widget.controller.updateSettings(
          current.copyWith(
            syncBaseUrl: nextUrl,
            syncApiToken: nextToken,
          ),
        ),
      );
    }
    _urlController.dispose();
    _tokenController.dispose();
    super.dispose();
  }

  Future<void> _saveAndSync() async {
    final nextUrl = _urlController.text.trim();
    final nextToken = _tokenController.text.trim();
    final current = widget.controller.settings;

    final changed =
        nextUrl != current.syncBaseUrl || nextToken != current.syncApiToken;
    if (changed) {
      await widget.controller.updateSettings(
        current.copyWith(
          syncBaseUrl: nextUrl,
          syncApiToken: nextToken,
        ),
      );
    } else {
      await widget.controller.syncNow();
    }
  }

  String _formatSyncStatus(TaskController controller) {
    final s = controller.strings;
    final baseStatus = switch (controller.syncState) {
      SyncState.syncing => s.syncInProgress,
      SyncState.synced => s.syncDone,
      SyncState.offline => s.syncOfflineQueued,
      SyncState.error => controller.statusMessage ?? s.syncErrorGeneric,
      SyncState.idle => controller.statusMessage ?? '',
    };

    final parts = <String>[];
    if (baseStatus.isNotEmpty) {
      parts.add(baseStatus);
    }
    if (controller.pendingSyncCount > 0) {
      parts.add('${s.syncPendingLabel}: ${controller.pendingSyncCount}');
    }
    final syncedAt = controller.lastSyncedAt;
    if (syncedAt != null && syncedAt.isNotEmpty) {
      final dt = DateTime.tryParse(syncedAt)?.toLocal();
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
      animation: widget.controller,
      builder: (context, _) {
        final settings = widget.controller.settings;
        final strings = widget.controller.strings;
        final bottomInset = MediaQuery.of(context).viewInsets.bottom;
        final statusText = _formatSyncStatus(widget.controller);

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
                    widget.controller.updateSettings(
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
                    widget.controller.updateSettings(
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
                    widget.controller.updateSettings(
                      settings.copyWith(remindersEnabled: enabled),
                    );
                  },
                ),
                if (settings.remindersEnabled) ...[
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        await widget.controller.sendTestNotification();
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            SnackBar(content: Text(strings.testNotificationSent)),
                          );
                      },
                      icon: const Icon(Icons.notifications_active_outlined),
                      label: Text(strings.testNotification),
                    ),
                  ),
                ],
                const Divider(height: 24),
                Text(
                  strings.cloudSyncTitle,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _urlController,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    hintText: strings.serverUrlHint,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _tokenController,
                  obscureText: true,
                  decoration: InputDecoration(
                    hintText: strings.apiTokenHint,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.tonalIcon(
                  onPressed: widget.controller.isSyncing ? null : _saveAndSync,
                  icon: widget.controller.isSyncing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync_rounded),
                  label: Text(strings.syncNow),
                ),
                if (statusText.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    statusText,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: widget.controller.syncState == SyncState.error
                              ? Theme.of(context).colorScheme.error
                              : null,
                        ),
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
