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
      isArabic ? 'المزامنة السحابية' : 'Cloud Sync';
  String get syncAutoActive =>
      isArabic ? 'مفعّلة تلقائياً في الخلفية' : 'Automatic background sync active';
  String get syncNow => isArabic ? 'مزامنة الآن' : 'Sync now';
  String get syncDone => isArabic ? 'متزامن تلقائياً' : 'Synced automatically';
  String get syncInProgress => isArabic ? 'جاري المزامنة...' : 'Syncing...';
  String get syncOfflineQueued => isArabic
      ? 'غير متصل — محفوظ محلياً وسيتم الترحيل تلقائياً عند عودة الإنترنت'
      : 'Offline — saved locally and will sync automatically when online';
  String get syncPendingLabel => isArabic
      ? 'بانتظار المزامنة'
      : 'Pending sync';
  String get syncUrlRequired => isArabic
      ? 'تعذّر الاتصال بالخادم'
      : 'Could not reach server';
  String get syncAuthError => isArabic
      ? 'تعذّر التحقق من الخادم'
      : 'Server authorization error';
  String get syncErrorGeneric => isArabic
      ? 'تعذّرت المزامنة مؤقتاً'
      : 'Temporary sync issue';
  String get testNotification => isArabic
      ? 'اختبار الإشعار والصوت'
      : 'Test notification & sound';
  String get testNotificationTitle => isArabic
      ? 'اختبار تنبيه المهام اليومية'
      : 'Daily Tasks Reminder Test';
  String get testNotificationBody => isArabic
      ? 'الإشعارات والصوت يعملان بنجاح'
      : 'Notifications and sound are working';
  String get testNotificationSent => isArabic
      ? 'تم إرسال إشعار تجريبي'
      : 'Test notification sent';
  String get webNotifBlockedHint => isArabic
      ? 'إشعارات المتصفح محظورة من إعدادات المتصفح — اسمح بها ليظهر التنبيه خارج الصفحة'
      : 'Browser notifications are blocked — allow them in site settings for outside-tab alerts';
  String get reminderBannerHeader => isArabic
      ? 'تذكير مهمة'
      : 'Task Reminder';
  String get exactAlarmTitle => isArabic
      ? 'تفعيل دقة التنبيهات في الخلفية'
      : 'Enable exact background alarms';

  String get notifDone => isArabic ? 'تم' : 'Done';
  String get notifSnooze => isArabic ? 'تأجيل ١٠ د' : 'Snooze 10m';
}
