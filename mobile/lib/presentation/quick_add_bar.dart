import 'package:flutter/material.dart';

import '../domain/task.dart';
import 'l10n.dart';

class TaskFormResult {
  const TaskFormResult({
    required this.title,
    required this.dueDate,
    required this.isStarred,
    required this.repeatRule,
    required this.reminderAt,
    required this.clearReminder,
  });

  final String title;
  final String dueDate;
  final bool isStarred;
  final RepeatRule repeatRule;
  final String? reminderAt;
  final bool clearReminder;
}

Future<TaskFormResult?> showTaskEditorSheet(
  BuildContext context, {
  required AppStrings strings,
  TaskItem? initialTask,
  VoidCallback? onPrepareReminder,
}) {
  return showModalBottomSheet<TaskFormResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _TaskEditorSheet(
      strings: strings,
      initialTask: initialTask,
      onPrepareReminder: onPrepareReminder,
    ),
  );
}

class _TaskEditorSheet extends StatefulWidget {
  const _TaskEditorSheet({
    required this.strings,
    this.initialTask,
    this.onPrepareReminder,
  });

  final AppStrings strings;
  final TaskItem? initialTask;
  final VoidCallback? onPrepareReminder;

  @override
  State<_TaskEditorSheet> createState() => _TaskEditorSheetState();
}

class _TaskEditorSheetState extends State<_TaskEditorSheet> {
  static const int _maxTitleLength = 300;

  late final TextEditingController _titleController;
  late String _dueDate;
  late bool _isStarred;
  late RepeatRule _repeatRule;
  TimeOfDay? _reminderTime;
  bool _clearedReminder = false;

  String get _todayStr => TaskDateMath.formatDate(DateTime.now());
  String get _tomorrowStr => TaskDateMath.addDays(_todayStr, 1);

  @override
  void initState() {
    super.initState();
    final t = widget.initialTask;
    _titleController = TextEditingController(text: t?.title ?? '');
    _dueDate = t?.dueDate ?? _todayStr;
    _isStarred = t?.isStarred ?? false;
    _repeatRule = t?.repeatRule ?? RepeatRule.none;

    if (t?.reminderAt != null) {
      final parsed = DateTime.tryParse(t!.reminderAt!)?.toLocal();
      if (parsed != null) {
        _reminderTime = TimeOfDay(hour: parsed.hour, minute: parsed.minute);
      }
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final current = TaskDateMath.parseDateUtc(_dueDate);
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2024),
      lastDate: DateTime(2035),
    );
    if (picked != null) {
      setState(() {
        _dueDate = TaskDateMath.formatDate(picked);
      });
    }
  }

  Future<void> _pickReminderTime() async {
    widget.onPrepareReminder?.call();
    final picked = await showTimePicker(
      context: context,
      initialTime: _reminderTime ?? const TimeOfDay(hour: 9, minute: 0),
    );
    if (picked != null) {
      setState(() {
        _reminderTime = picked;
        _clearedReminder = false;
      });
    }
  }

  String? _buildReminderIso() {
    if (_reminderTime == null) return null;
    final base = TaskDateMath.parseDateUtc(_dueDate);
    var localDt = DateTime(
      base.year,
      base.month,
      base.day,
      _reminderTime!.hour,
      _reminderTime!.minute,
    );
    final now = DateTime.now();
    final diffSeconds = now.difference(localDt).inSeconds;
    if (diffSeconds >= 0 && diffSeconds < 60) {
      localDt = now.add(const Duration(seconds: 5));
    }
    return localDt.toUtc().toIso8601String();
  }

  void _submit() {
    final title = _titleController.text.trim();
    if (title.isEmpty) return;

    if (_reminderTime != null) {
      widget.onPrepareReminder?.call();
    }

    Navigator.of(context).pop(
      TaskFormResult(
        title: title,
        dueDate: _dueDate,
        isStarred: _isStarred,
        repeatRule: _repeatRule,
        reminderAt: _buildReminderIso(),
        clearReminder: _clearedReminder && _reminderTime == null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, bottomInset + 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                widget.initialTask == null ? s.addTaskTitle : s.editTaskTitle,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const Spacer(),
              IconButton(
                tooltip: s.priorityStar,
                icon: Icon(
                  _isStarred ? Icons.star_rounded : Icons.star_border_rounded,
                  color: _isStarred ? Colors.amber.shade600 : null,
                ),
                onPressed: () => setState(() => _isStarred = !_isStarred),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _titleController,
            autofocus: true,
            maxLength: _maxTitleLength,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              hintText: s.addTaskHint,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: Text(s.todayChip),
                selected: _dueDate == _todayStr,
                onSelected: (_) => setState(() => _dueDate = _todayStr),
              ),
              ChoiceChip(
                label: Text(s.tomorrowChip),
                selected: _dueDate == _tomorrowStr,
                onSelected: (_) => setState(() => _dueDate = _tomorrowStr),
              ),
              ActionChip(
                avatar: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text(
                  _dueDate != _todayStr && _dueDate != _tomorrowStr
                      ? _dueDate
                      : s.pickDateChip,
                ),
                onPressed: _pickDate,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final rule in RepeatRule.values)
                ChoiceChip(
                  label: Text(s.repeatLabel(rule)),
                  selected: _repeatRule == rule,
                  onSelected: (_) => setState(() => _repeatRule = rule),
                ),
              InputChip(
                avatar: const Icon(Icons.notifications_outlined, size: 16),
                label: Text(
                  _reminderTime == null
                      ? s.reminder
                      : _reminderTime!.format(context),
                ),
                selected: _reminderTime != null,
                onPressed: _pickReminderTime,
                onDeleted: _reminderTime == null
                    ? null
                    : () => setState(() {
                          _reminderTime = null;
                          _clearedReminder = true;
                        }),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(s.cancel),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _submit,
                child: Text(s.save),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
