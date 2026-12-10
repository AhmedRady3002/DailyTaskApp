import '../domain/task.dart';

class AppStrings {
  AppStrings(this.localeCode);

  final String localeCode;
  bool get isArabic => localeCode == 'ar';

  String get appTitle => isArabic ? 'المهام اليومية' : 'Daily Tasks';
  String get todayTab => isArabic ? 'اليوم' : 'Today';
  String get upcomingTab => isArabic ? 'القادمة' : 'Upcoming';
  String get addTaskHint => isArabic ? 'أضف مهمة جديدة...' : 'Add a new task...';
  String get addTaskTitle => isArabic ? 'مهمة جديدة' : 'New Task';
  String get editTaskTitle => isArabic ? 'تعديل المهمة' : 'Edit Task';
  String get save => isArabic ? 'حفظ' : 'Save';
  String get cancel => isArabic ? 'إلغاء' : 'Cancel';
  String get delete => isArabic ? 'حذف' : 'Delete';
  String get undo => isArabic ? 'تراجع' : 'Undo';
  String get deletedMessage => isArabic ? 'تم حذف المهمة' : 'Task deleted';
  String get clearCompleted => isArabic ? 'تنظيف المنجزة' : 'Clear done';
  String get emptyToday =>
      isArabic ? 'لا توجد مهام لليوم بعد' : 'No tasks for today yet';
  String get emptyUpcoming =>
      isArabic ? 'لا توجد مهام مستقبلية مجدولة' : 'No upcoming tasks scheduled';

  String get todayChip => isArabic ? 'اليوم' : 'Today';
  String get tomorrowChip => isArabic ? 'غداً' : 'Tomorrow';
  String get pickDateChip => isArabic ? 'تاريخ محدد' : 'Pick date';

  String get repeatNone => isArabic ? 'بدون تكرار' : 'No repeat';
  String get repeatDaily => isArabic ? 'يومي' : 'Daily';
  String get repeatWeekdays => isArabic ? 'أيام العمل' : 'Weekdays';

  String repeatLabel(RepeatRule rule) => switch (rule) {
        RepeatRule.none => repeatNone,
        RepeatRule.daily => repeatDaily,
        RepeatRule.weekdays => repeatWeekdays,
      };

  String get reminder => isArabic ? 'تذكير' : 'Reminder';
  String get clearReminder => isArabic ? 'إزالة التذكير' : 'Remove reminder';
  String get rolledOverBadge => isArabic ? 'مرحّلة' : 'Rolled over';
  String get priorityStar => isArabic ? 'أولوية' : 'Priority';

  String get settingsTitle => isArabic ? 'الإعدادات' : 'Settings';
  String get languageLabel => isArabic ? 'اللغة' : 'Language';
  String get arabicLabel => 'العربية';
  String get englishLabel => 'English';
  String get themeLabel => isArabic ? 'المظهر' : 'Theme';
  String get themeSystem => isArabic ? 'تلقائي' : 'System';
  String get themeLight => isArabic ? 'فاتح' : 'Light';
  String get themeDark => isArabic ? 'داكن' : 'Dark';
  String get remindersLabel => isArabic ? 'التذكيرات' : 'Reminders';
  String get cloudSyncTitle =>
      isArabic ? 'المزامنة السحابية (اختياري)' : 'Cloud Sync (Optional)';
  String get serverUrlHint =>
      isArabic ? 'رابط الخادم (Cloudflare Worker)' : 'Worker API URL';
  String get apiTokenHint => isArabic ? 'رمز الوصول (اختياري)' : 'API Token (optional)';
  String get syncNow => isArabic ? 'مزامنة الآن' : 'Sync now';
  String get syncDone => isArabic ? 'تمت المزامنة' : 'Synced';

  String get notifDone => isArabic ? 'تم' : 'Done';
  String get notifSnooze => isArabic ? 'تأجيل ١٠ د' : 'Snooze 10m';
}
