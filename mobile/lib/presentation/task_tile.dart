import 'package:flutter/material.dart';

import '../domain/task.dart';
import 'l10n.dart';

class TaskTile extends StatelessWidget {
  const TaskTile({
    super.key,
    required this.task,
    required this.strings,
    required this.showDueDate,
    this.dragIndex,
    required this.onToggleDone,
    required this.onToggleStar,
    required this.onEdit,
    required this.onDelete,
  });

  final TaskItem task;
  final AppStrings strings;
  final bool showDueDate;
  final int? dragIndex;
  final VoidCallback onToggleDone;
  final VoidCallback onToggleStar;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  String? _formatReminderTime() {
    final reminderAt = task.reminderAt;
    if (reminderAt == null) return null;
    final dt = DateTime.tryParse(reminderAt)?.toLocal();
    if (dt == null) return null;
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reminderTime = _formatReminderTime();

    return Dismissible(
      key: ValueKey('dismiss-${task.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: BoxDecoration(
          color: theme.colorScheme.errorContainer,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(
          Icons.delete_outline,
          color: theme.colorScheme.onErrorContainer,
        ),
      ),
      onDismissed: (_) => onDelete(),
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
        child: ListTile(
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          onTap: onEdit,
          leading: Checkbox(
            value: task.isDone,
            onChanged: (_) => onToggleDone(),
            shape: const CircleBorder(),
          ),
          title: Text(
            task.title,
            style: theme.textTheme.bodyLarge?.copyWith(
              decoration: task.isDone ? TextDecoration.lineThrough : null,
              color: task.isDone
                  ? theme.colorScheme.onSurface.withValues(alpha: 0.5)
                  : null,
              fontWeight: task.isStarred ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
          subtitle: _buildSubtitle(theme, reminderTime),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: strings.priorityStar,
                icon: Icon(
                  task.isStarred
                      ? Icons.star_rounded
                      : Icons.star_border_rounded,
                  color: task.isStarred ? Colors.amber.shade600 : null,
                ),
                onPressed: onToggleStar,
              ),
              IconButton(
                tooltip: strings.delete,
                icon: Icon(
                  Icons.delete_outline_rounded,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                onPressed: onDelete,
              ),
              if (dragIndex != null)
                ReorderableDragStartListener(
                  index: dragIndex!,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Icon(
                      Icons.drag_indicator_rounded,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget? _buildSubtitle(ThemeData theme, String? reminderTime) {
    final chips = <Widget>[];

    if (showDueDate) {
      chips.add(_MetaChip(icon: Icons.event_outlined, label: task.dueDate));
    }
    if (task.isRolledOver) {
      chips.add(
        _MetaChip(
          icon: Icons.redo_rounded,
          label: strings.rolledOverBadge,
          color: theme.colorScheme.tertiary,
        ),
      );
    }
    if (task.repeatRule != RepeatRule.none) {
      chips.add(
        _MetaChip(
          icon: Icons.repeat_rounded,
          label: strings.repeatLabel(task.repeatRule),
        ),
      );
    }
    if (reminderTime != null) {
      chips.add(
        _MetaChip(
          icon: Icons.notifications_active_outlined,
          label: reminderTime,
        ),
      );
    }

    if (chips.isEmpty) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(spacing: 8, runSpacing: 4, children: chips),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({
    required this.icon,
    required this.label,
    this.color,
  });

  final IconData icon;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final effectiveColor =
        color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: effectiveColor),
        const SizedBox(width: 3),
        Text(
          label,
          style: Theme.of(context)
              .textTheme
              .labelSmall
              ?.copyWith(color: effectiveColor),
        ),
      ],
    );
  }
}
