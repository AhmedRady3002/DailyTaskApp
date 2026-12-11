# دليل تشغيل ونشر تطبيق المهام اليومية

هذا الدليل موجّه لمطور الويب لنشر الخادم السحابي وتجهيز تطبيق الموبايل وصفحة التحميل عبر خدمات `Cloudflare`.

---

## ١. هيكل المشروع

يجب أن يكون المجلد `DailyTasksApp/` هو جذر مستودع `Git` عند الرفع إلى `GitHub` حتى يعمل مسار `.github/workflows/build-release.yml` مباشرة بالمسارات النسبية (`backend/` و`mobile/` و`download-page/`).

- `backend/` — خادم `Cloudflare Workers` وقاعدة بيانات `Cloudflare D1`
- `mobile/` — تطبيق `Flutter` يعمل بنظام `Offline-first` (`SQLite` على الموبايل و`SharedPreferences` على الويب) مع مزامنة تلقائية في الخلفية
- `download-page/` — صفحة تحميل ثابتة ونسخة الويب للنشر على `Cloudflare Pages`
- `.github/workflows/build-release.yml` — مسار اختبار وبناء ونشر الخادم وملف `APK` ونسخة الويب تلقائياً إلى `Cloudflare` عبر `GitHub Actions`

---

## ٢. نشر الخادم وقاعدة البيانات (`Cloudflare Workers + D1`)

من داخل المجلد `backend/`:

```bash
npm install
npx wrangler login
npx wrangler d1 create daily-tasks-db
```

انسخ قيمة `database_id` الناتجة وضعها داخل `backend/wrangler.toml` بدلاً من معرف القاعدة الحالي عند إنشاء قاعدة جديدة.

ثم نفّذ التهجير والاختبار والنشر:

```bash
npm run db:migrate:remote
npm test
npm run deploy
```

ملاحظة: يعتمد الخادم (`backend/src/routes/taskRouter.js`) على مصادقة الحسابات الشخصية عبر نقاط الدخول `/api/auth/register` و`/api/auth/login` و`/api/auth/me` و`/api/auth/logout`، ويحفظ رموز الجلسات مشفّرةً في جدول `sessions` مع عزل جميع المهام في جدول `tasks` حسب `user_id` (`PRIMARY KEY (user_id, id)`). يرسل عميل الموبايل والويب (`mobile/lib/data/remote_task_datasource.dart`) ترويسة `Authorization: Bearer <token>` تلقائياً مع طلبات المزامنة وتسجيل الخروج.

---

## ٣. البناء والنشر التلقائي (`APK` ونسخة الويب)

### أ. عبر `GitHub Actions` (CI/CD إلى `Cloudflare`)

عند الدفع إلى فرع `main` أو تشغيل المسار يدوياً من تبويب `Actions`:

1. **اختبارات الخادم (`backend-tests`)**: تشغّل `npm test` (`node --test`).
2. **بناء التطبيق (`mobile-build`)**:
   - تولّد ملفات منصة `android` و`web` مع الحفاظ على `AndroidManifest.xml` (بما فيه تعطيل `Impeller`، وصلاحيات الإشعارات والمنبهات الدقيقة، ومستقبلات `ActionBroadcastReceiver` و`ScheduledNotificationReceiver` و`ScheduledNotificationBootReceiver`، وصلاحية الميكروفون `RECORD_AUDIO` واستعلام `RecognitionService` للإدخال الصوتي المزدوج `ar-EG`/`en-US`)، وأيقونات التطبيق المخصّصة (`android/app/src/main/res/mipmap-*` و`web/icons/*` و`web/favicon.png`)، و`android/app/proguard-rules.pro` (لحماية `flutter_local_notifications` و`Gson` و`TypeToken`)، و`web/index.html`، و`web/manifest.json`، وتفعيل `coreLibraryDesugaring` (`com.android.tools:desugar_jdk_libs:2.1.4`).
   - تشغّل اختبارات `Flutter` (`flutter test`).
   - تبني ملف `app-release.apk` ونسخة الويب بالأمر `flutter build web --release --base-href /web/ --pwa-strategy=none` وترفعهما ضمن `Artifacts`.
3. **النشر التلقائي (`deploy-cloudflare`)**: عند الدفع إلى `main` وتوفر السريّن `CLOUDFLARE_API_TOKEN` و`CLOUDFLARE_ACCOUNT_ID` في إعدادات `GitHub Actions Secrets`، تطبّق الهجرات على قاعدة `D1` (`npx wrangler d1 migrations apply daily-tasks-db --remote`) ثم تنشر الخادم (`npx wrangler deploy`) وتنسخ مخرجات الـ `APK` والويب إلى `download-page/` وترفعها إلى `Cloudflare Pages` (`daily-tasks-download`).

### ب. محلياً (عند توفر `Flutter SDK`)

من داخل المجلد `mobile/` (مع الحفاظ على `AndroidManifest.xml` و`proguard-rules.pro` و`web/index.html` و`web/manifest.json` عند تشغيل `flutter create`):

```bash
flutter pub get
flutter test
flutter build apk --release
flutter build web --release --base-href /web/ --pwa-strategy=none
```

عند البناء محلياً لأندرويد، فعّل `coreLibraryDesugaring` (`com.android.tools:desugar_jdk_libs:2.1.4`) وأضف `proguardFiles` إلى إعداد `release` تماماً كما في `.github/workflows/build-release.yml`.

---

## ٤. صفحة التحميل (`Cloudflare Pages` وخيار `R2`)

١. في الوضع التلقائي الحالي، تُنشر صفحة التحميل مع ملف `app-release.apk` (`./app-release.apk`) ونسخة الويب (`./web/`) مباشرة على `Cloudflare Pages` باستخدام المسارات النسبية في `download-page/config.js`.
٢. إذا تجاوز حجم `app-release.apk` مستقبلاً حد `25 MiB` للملف الواحد في `Cloudflare Pages`، فعّل `Cloudflare R2` وارفع الملف إلى حاوية عامّة ثم ضع رابطه المباشر في `androidApkUrl` داخل `download-page/config.js`.
٣. للنشر اليدوي من جذر المشروع عند الحاجة:

```bash
npx wrangler pages deploy download-page --project-name daily-tasks-download
```

أرسل رابط `Cloudflare Pages` للمستخدمين للتحميل على أندرويد أو فتح نسخة الويب على آيفون من رابط واحد.
