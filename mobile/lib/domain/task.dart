enum RepeatRule {
  none('none'),
  daily('daily'),
  weekdays('weekdays');

  const RepeatRule(this.wireValue);
  final String wireValue;

  static RepeatRule fromWire(String? value) {
    for (final rule in RepeatRule.values) {
      if (rule.wireValue == value) return rule;
    }
    return RepeatRule.none;
  }
}

enum TaskScope {
  today,
  upcoming,
}

class TaskItem {
  const TaskItem({
    required this.id,
    required this.title,
    this.isDone = false,
    this.isStarred = false,
    required this.dueDate,
    required this.originDate,
    this.repeatRule = RepeatRule.none,
    this.reminderAt,
    this.reminderFired = false,
    this.sortOrder = 0,
    this.doneAt,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final String title;
  final bool isDone;
  final bool isStarred;
  final String dueDate; // YYYY-MM-DD
  final String originDate; // YYYY-MM-DD
  final RepeatRule repeatRule;
  final String? reminderAt; // ISO 8601
  final bool reminderFired;
  final int sortOrder;
  final String? doneAt;
  final String createdAt;
  final String updatedAt;
  final String? deletedAt;

  bool get isRolledOver =>
      originDate != dueDate && originDate.compareTo(dueDate) < 0;
  bool get isDeleted => deletedAt != null;

  TaskItem copyWith({
    String? id,
    String? title,
    bool? isDone,
    bool? isStarred,
    String? dueDate,
    String? originDate,
    RepeatRule? repeatRule,
    String? reminderAt,
    bool clearReminder = false,
    bool? reminderFired,
    int? sortOrder,
    String? doneAt,
    bool clearDoneAt = false,
    String? createdAt,
    String? updatedAt,
    String? deletedAt,
    bool clearDeletedAt = false,
  }) {
    return TaskItem(
      id: id ?? this.id,
      title: title ?? this.title,
      isDone: isDone ?? this.isDone,
      isStarred: isStarred ?? this.isStarred,
      dueDate: dueDate ?? this.dueDate,
      originDate: originDate ?? this.originDate,
      repeatRule: repeatRule ?? this.repeatRule,
      reminderAt: clearReminder ? null : (reminderAt ?? this.reminderAt),
      reminderFired: reminderFired ?? this.reminderFired,
      sortOrder: sortOrder ?? this.sortOrder,
      doneAt: clearDoneAt ? null : (doneAt ?? this.doneAt),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'isDone': isDone,
      'isStarred': isStarred,
      'dueDate': dueDate,
      'originDate': originDate,
      'repeatRule': repeatRule.wireValue,
      'reminderAt': reminderAt,
      'reminderFired': reminderFired,
      'sortOrder': sortOrder,
      'doneAt': doneAt,
      'createdAt': createdAt,
      'updatedAt': updatedAt,
      'deletedAt': deletedAt,
    };
  }

  factory TaskItem.fromJson(Map<String, dynamic> json) {
    return TaskItem(
      id: json['id'] as String,
      title: json['title'] as String,
      isDone: json['isDone'] == true || json['isDone'] == 1,
      isStarred: json['isStarred'] == true || json['isStarred'] == 1,
      dueDate: json['dueDate'] as String,
      originDate: (json['originDate'] as String?) ?? (json['dueDate'] as String),
      repeatRule: RepeatRule.fromWire(json['repeatRule'] as String?),
      reminderAt: json['reminderAt'] as String?,
      reminderFired: json['reminderFired'] == true || json['reminderFired'] == 1,
      sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
      doneAt: json['doneAt'] as String?,
      createdAt: json['createdAt'] as String,
      updatedAt: json['updatedAt'] as String,
      deletedAt: json['deletedAt'] as String?,
    );
  }
}

/// Pure calendar YYYY-MM-DD helpers with zero Flutter/platform dependencies.
class TaskDateMath {
  static String formatDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static DateTime parseDateUtc(String dateStr) {
    final parts = dateStr.split('-');
    if (parts.length != 3) {
      throw FormatException('Invalid YYYY-MM-DD date: $dateStr');
    }
    return DateTime.utc(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    );
  }

  static String addDays(String dateStr, int days) {
    final dt = parseDateUtc(dateStr).add(Duration(days: days));
    return formatDate(dt);
  }

  /// Computes next due date for daily or weekdays (Mon-Fri) recurring tasks.
  static String? computeNextRepeatDate(
    String currentDueDate,
    RepeatRule rule, {
    String? referenceToday,
  }) {
    if (rule == RepeatRule.none) return null;

    final baseDate = (referenceToday != null &&
            currentDueDate.compareTo(referenceToday) < 0)
        ? referenceToday
        : currentDueDate;

    if (rule == RepeatRule.daily) {
      return addDays(baseDate, 1);
    }

    // RepeatRule.weekdays -> Monday (1) through Friday (5)
    var candidate = addDays(baseDate, 1);
    while (true) {
      final weekday = parseDateUtc(candidate).weekday;
      if (weekday != DateTime.saturday && weekday != DateTime.sunday) {
        return candidate;
      }
      candidate = addDays(candidate, 1);
    }
  }

  /// Shifts an ISO reminder timestamp by the exact day delta between
  /// currentDueDate and targetDate so local times near UTC midnight never skip a day.
  static String? shiftReminderToDate(
    String? reminderAt,
    String currentDueDate,
    String targetDate,
  ) {
    if (reminderAt == null || reminderAt.isEmpty) return null;
    final parsed = DateTime.tryParse(reminderAt);
    if (parsed == null) return null;

    final deltaDays =
        parseDateUtc(targetDate).difference(parseDateUtc(currentDueDate)).inDays;
    return parsed.toUtc().add(Duration(days: deltaDays)).toIso8601String();
  }
}
