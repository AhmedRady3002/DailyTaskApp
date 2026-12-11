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
  String get syncDone => isArabic ? 'متزامن تلقائياً' : 'Synced automatically';
  String get syncInProgress => isArabic ? 'جاري المزامنة...' : 'Syncing...';
  String get syncOfflineQueued => isArabic
      ? 'غير متصل — محفوظ محلياً وسيتم الترحيل تلقائياً عند عودة الإنترنت'
      : 'Offline — saved locally and will sync automatically when online';
  String get syncPendingLabel => isArabic
      ? 'بانتظار المزامنة'
      : 'Pending sync';
  String get syncAuthError => isArabic
      ? 'تعذّر التحقق من الخادم'
      : 'Server authorization error';
  String get syncErrorGeneric => isArabic
      ? 'تعذّرت المزامنة مؤقتاً'
      : 'Temporary sync issue';
  String reminderBody(String dueDate) =>
      isArabic ? 'موعد المهمة: $dueDate' : 'Due: $dueDate';
  String get testNotification => isArabic
      ? 'اختبار الإشعار والصوت'
      : 'Test notification & sound';
  String get testNotificationTitle => isArabic
      ? 'اختبار تنبيه المهام اليومية'
      : 'Daily Tasks Reminder Test';
  String get testNotificationBody => isArabic
      ? 'الإشعارات والصوت يعملان بنجاح'
      : 'Notifications and sound are working';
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

  String get accountTitle => isArabic ? 'الحساب والخصوصية' : 'Account & Privacy';
  String get loginTab => isArabic ? 'تسجيل الدخول' : 'Sign In';
  String get registerTab => isArabic ? 'حساب جديد' : 'Create Account';
  String get authSubtitle => isArabic
      ? 'مهامك محفوظة في حسابك الخاص ولا يراها أي شخص آخر'
      : 'Your tasks stay private in your personal account';
  String get usernameLabel => isArabic ? 'اسم المستخدم' : 'Username';
  String get usernameHint =>
      isArabic ? 'مثال: ahmed_1' : 'e.g. ahmed_1';
  String get passwordLabel => isArabic ? 'كلمة المرور' : 'Password';
  String get confirmPasswordLabel =>
      isArabic ? 'تأكيد كلمة المرور' : 'Confirm password';
  String get loginButton => isArabic ? 'دخول' : 'Sign In';
  String get registerButton => isArabic ? 'إنشاء الحساب' : 'Create Account';
  String get logoutButton => isArabic ? 'تسجيل الخروج' : 'Sign Out';
  String get signedInAs => isArabic ? 'مسجّل باسم' : 'Signed in as';
  String get logoutConfirmTitle =>
      isArabic ? 'تسجيل الخروج' : 'Sign out of your account?';
  String get logoutConfirmBody => isArabic
      ? 'سيتم مسح المهام المخزنة على هذا الجهاز لحماية خصوصيتك. المهام المتزامنة محفوظة في حسابك.'
      : 'Local cached tasks on this device will be cleared for privacy. Synced tasks remain safe in your account.';
  String get logoutPendingWarning => isArabic
      ? 'تنبيه: لديك تعديلات محلية لم تُرفع بعد إلى السحابة وستُفقد عند الخروج.'
      : 'Warning: you have unsynced local changes that will be lost if you sign out now.';
  String get usernameValidationError => isArabic
      ? 'اسم المستخدم يجب أن يكون بين ٣ و٣٢ حرفاً بدون مسافات'
      : 'Username must be 3–32 characters with no spaces';
  String get passwordValidationError => isArabic
      ? 'كلمة المرور يجب أن تكون ٦ أحرف على الأقل'
      : 'Password must be at least 6 characters';
  String get passwordMismatchError => isArabic
      ? 'كلمتا المرور غير متطابقتين'
      : 'Passwords do not match';
  String get usernameTakenError => isArabic
      ? 'اسم المستخدم مستخدم بالفعل — اختر اسماً آخر'
      : 'This username is already taken';
  String get invalidCredentialsError => isArabic
      ? 'اسم المستخدم أو كلمة المرور غير صحيحة'
      : 'Incorrect username or password';
  String get authNetworkError => isArabic
      ? 'تعذّر الاتصال بالخادم — تحقق من الإنترنت وحاول مجدداً'
      : 'Could not reach the server — check your connection and try again';
  String get authGenericError => isArabic
      ? 'تعذّر إتمام العملية، حاول مرة أخرى'
      : 'Something went wrong, please try again';
  String get sessionExpiredError => isArabic
      ? 'انتهت صلاحية الجلسة — سجّل الدخول مجدداً'
      : 'Session expired — please sign in again';

  String get voiceTaskTooltip =>
      isArabic ? 'إضافة مهمة بالصوت' : 'Voice task';
  String get voiceListening =>
      isArabic ? 'جاري الاستماع... تكلّم الآن' : 'Listening... speak now';
  String get voiceStop => isArabic ? 'إيقاف' : 'Stop';
  String get voiceUnavailable => isArabic
      ? 'تعذّر استخدام الميكروفون — تأكد من منح صلاحية الصوت'
      : 'Microphone unavailable — check audio permission';
  String get voiceNoSpeech => isArabic
      ? 'لم يتم التقاط صوت واضح — حاول مجدداً'
      : 'No clear speech detected — try again';
  String get voiceLangArabic => 'عربي';
  String get voiceLangEnglish => 'EN';
  String get voiceLangSwitchHint => isArabic
      ? 'لغة الصوت (اضغط للتبديل والمزج بين عربي و EN):'
      : 'Voice language (tap to mix Arabic & EN):';
}
