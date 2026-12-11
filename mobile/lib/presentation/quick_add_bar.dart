import 'dart:async';

import 'package:flutter/material.dart';

import '../data/voice_input_service.dart';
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
  String? todayDate,
  VoidCallback? onPrepareReminder,
  VoiceInputService? voiceInput,
  bool autoStartVoice = false,
}) {
  return showModalBottomSheet<TaskFormResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _TaskEditorSheet(
      strings: strings,
      initialTask: initialTask,
      todayDate: todayDate,
      onPrepareReminder: onPrepareReminder,
      voiceInput: voiceInput,
      autoStartVoice: autoStartVoice,
    ),
  );
}

class _TaskEditorSheet extends StatefulWidget {
  const _TaskEditorSheet({
    required this.strings,
    this.initialTask,
    this.todayDate,
    this.onPrepareReminder,
    this.voiceInput,
    this.autoStartVoice = false,
  });

  final AppStrings strings;
  final TaskItem? initialTask;
  final String? todayDate;
  final VoidCallback? onPrepareReminder;
  final VoiceInputService? voiceInput;
  final bool autoStartVoice;

  @override
  State<_TaskEditorSheet> createState() => _TaskEditorSheetState();
}

class _TaskEditorSheetState extends State<_TaskEditorSheet> {
  static const int _maxTitleLength = 2500;

  late final TextEditingController _titleController;
  late String _dueDate;
  late bool _isStarred;
  late RepeatRule _repeatRule;
  late String _voiceLangCode;
  TimeOfDay? _reminderTime;
  bool _clearedReminder = false;
  bool _isListening = false;
  String? _voiceError;
  String _baseTextBeforeVoice = '';

  String get _todayStr =>
      widget.todayDate ?? TaskDateMath.formatDate(DateTime.now());
  String get _tomorrowStr => TaskDateMath.addDays(_todayStr, 1);

  @override
  void initState() {
    super.initState();
    final t = widget.initialTask;
    _titleController = TextEditingController(text: t?.title ?? '');
    _dueDate = t?.dueDate ?? _todayStr;
    _isStarred = t?.isStarred ?? false;
    _repeatRule = t?.repeatRule ?? RepeatRule.none;
    _voiceLangCode = widget.strings.localeCode == 'en' ? 'en' : 'ar';

    if (t?.reminderAt != null) {
      final parsed = DateTime.tryParse(t!.reminderAt!)?.toLocal();
      if (parsed != null) {
        _reminderTime = TimeOfDay(hour: parsed.hour, minute: parsed.minute);
      }
    }

    if (widget.autoStartVoice && widget.voiceInput != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(_toggleVoice());
        }
      });
    }
  }

  @override
  void dispose() {
    unawaited(widget.voiceInput?.cancelListening());
    _titleController.dispose();
    super.dispose();
  }

  void _applySpokenText(String words, bool isFinal) {
    if (!mounted) return;
    final spoken = words.trim();
    if (spoken.isNotEmpty) {
      final combined = _baseTextBeforeVoice.isEmpty
          ? spoken
          : '$_baseTextBeforeVoice $spoken';
      final clipped = combined.length > _maxTitleLength
          ? combined.substring(0, _maxTitleLength)
          : combined;
      _titleController.value = TextEditingValue(
        text: clipped,
        selection: TextSelection.collapsed(offset: clipped.length),
      );
    }
    if (isFinal) {
      setState(() => _isListening = false);
    }
  }

  void _handleVoiceError(String errCode) {
    if (!mounted) return;
    final s = widget.strings;
    final isNoSpeech =
        errCode.contains('no_match') || errCode.contains('speech_timeout');
    setState(() {
      _isListening = false;
      _voiceError = isNoSpeech ? s.voiceNoSpeech : s.voiceUnavailable;
    });
  }

  Future<void> _toggleVoice() async {
    final voice = widget.voiceInput;
    if (voice == null) return;

    if (_isListening) {
      await voice.stopListening();
      if (mounted) {
        setState(() => _isListening = false);
      }
      return;
    }

    _baseTextBeforeVoice = _titleController.text.trim();
    setState(() {
      _voiceError = null;
      _isListening = true;
    });

    final started = await voice.startListening(
      preferredLangCode: _voiceLangCode,
      onResult: _applySpokenText,
      onError: _handleVoiceError,
      onListeningChanged: (listening) {
        if (mounted && _isListening != listening) {
          setState(() => _isListening = listening);
        }
      },
    );

    if (!started && mounted) {
      setState(() {
        _isListening = false;
        _voiceError = widget.strings.voiceUnavailable;
      });
    }
  }

  Future<void> _switchVoiceLanguage(String nextCode) async {
    if (_voiceLangCode == nextCode) return;
    final wasListening = _isListening;
    if (wasListening) {
      await widget.voiceInput?.stopListening();
    }
    if (!mounted) return;
    setState(() {
      _voiceLangCode = nextCode;
      _voiceError = null;
      _isListening = false;
    });
    if (wasListening) {
      await _toggleVoice();
    }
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

    unawaited(widget.voiceInput?.stopListening());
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
      child: SingleChildScrollView(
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
            autofocus: !widget.autoStartVoice,
            minLines: 1,
            maxLines: 5,
            maxLength: _maxTitleLength,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              hintText: s.addTaskHint,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              suffixIcon: widget.voiceInput == null
                  ? null
                  : IconButton(
                      tooltip: _isListening ? s.voiceStop : s.voiceTaskTooltip,
                      icon: Icon(
                        _isListening
                            ? Icons.stop_circle_rounded
                            : Icons.mic_none_rounded,
                        color: _isListening
                            ? Theme.of(context).colorScheme.error
                            : Theme.of(context).colorScheme.primary,
                      ),
                      onPressed: _toggleVoice,
                    ),
            ),
          ),
          if (widget.voiceInput != null) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  s.voiceLangSwitchHint,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
                ChoiceChip(
                  label: Text(s.voiceLangArabic),
                  selected: _voiceLangCode == 'ar',
                  onSelected: (_) => _switchVoiceLanguage('ar'),
                ),
                ChoiceChip(
                  label: Text(s.voiceLangEnglish),
                  selected: _voiceLangCode == 'en',
                  onSelected: (_) => _switchVoiceLanguage('en'),
                ),
              ],
            ),
          ],
          if (_isListening) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.graphic_eq_rounded,
                    size: 18,
                    color: Theme.of(context).colorScheme.onPrimaryContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.voiceListening,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context)
                                .colorScheme
                                .onPrimaryContainer,
                          ),
                    ),
                  ),
                  TextButton(
                    onPressed: _toggleVoice,
                    child: Text(s.voiceStop),
                  ),
                ],
              ),
            ),
          ] else if (_voiceError != null) ...[
            const SizedBox(height: 4),
            Text(
              _voiceError!,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
            ),
          ],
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
      ),
    );
  }
}
