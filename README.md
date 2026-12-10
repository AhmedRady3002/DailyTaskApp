# دليل تشغيل ونشر تطبيق المهام اليومية

هذا الدليل موجّه لمطور الويب لنشر الخادم السحابي وتجهيز تطبيق الموبايل وصفحة التحميل عبر خدمات `Cloudflare`.

---

## ١. هيكل المشروع

يجب أن يكون المجلد `DailyTasksApp/` هو جذر مستودع `Git` عند الرفع إلى `GitHub` حتى يعمل مسار `.github/workflows/build-release.yml` مباشرة بالمسارات النسبية (`backend/` و`mobile/`).

- `backend/` — خادم `Cloudflare Workers` وقاعدة بيانات `Cloudflare D1`
- `mobile/` — تطبيق `Flutter` يعمل بنظام `Offline-first` (`SQLite` على الموبايل و`SharedPreferences` على الويب)
- `download-page/` — صفحة تحميل ثابتة للنشر على `Cloudflare Pages`
- `.github/workflows/build-release.yml` — مسار بناء ملف `APK` ونسخة الويب تلقائياً عبر `GitHub Actions`

---

## ٢. نشر الخادم وقاعدة البيانات (`Cloudflare Workers + D1`)

من داخل المجلد `backend/`:

```bash
npm install
npx wrangler login
npx wrangler d1 create daily-tasks-db
```

انسخ قيمة `database_id` الناتجة وضعها داخل `backend/wrangler.toml` بدلاً من `REPLACE_WITH_YOUR_D1_DATABASE_ID`.

ثم نفّذ التهجير والاختبار والنشر:

```bash
npm run db:migrate:remote
npm test
npx wrangler secret put API_TOKEN
npm run deploy
```

ملاحظة: إضافة `API_TOKEN` اختيارية؛ إذا تم ضبطها فسيفرض الخادم التحقق عبر الترويسة `Authorization: Bearer <token>` على جميع مسارات `/api/*` بمقارنة ثابتة الزمن.

---

## ٣. بناء تطبيق الموبايل (`APK` ونسخة الويب)

### أ. عبر `GitHub Actions` (الأسهل بدون تثبيت `Android SDK` محلياً)

أنشئ مستودع `Git` داخل `DailyTasksApp/` وادفعه إلى `GitHub`. عند الدفع إلى فرع `main` أو تشغيل المسار يدوياً من تبويب `Actions`، سيتم:
- تشغيل اختبارات الخادم (`node --test`)
- توليد ملفات منصة `android` و`web` مع تفعيل `coreLibraryDesugaring` اللازم للإشعارات
- تشغيل اختبارات `Flutter` (`flutter test`)
- بناء ملف `app-release.apk` ونسخة الويب وإرفاقهما للتحميل ضمن `Artifacts`

### ب. محلياً (عند توفر `Flutter SDK`)

من داخل المجلد `mobile/`:

```bash
flutter create --platforms=android,web --project-name daily_tasks_app .
flutter pub get
flutter test
flutter build apk --release
flutter build web --release
```

(عند البناء محلياً لأندرويد، فعّل `coreLibraryDesugaringEnabled true` وأضف `com.android.tools:desugar_jdk_libs:2.1.4` في `android/app/build.gradle` تماماً كما في ملف `build-release.yml`).

---

## ٤. نشر صفحة التحميل للمدير (`Cloudflare Pages + R2`)

١. ارفع ملف `app-release.apk` إلى حاوية `Cloudflare R2` عامّة وانسخ رابط التنزيل المباشر.
٢. إذا فعّلت نسخة الويب للآيفون، ارفع مخرجات `mobile/build/web` على `Cloudflare Pages`.
٣. عدّل الروابط العامة داخل `download-page/config.js`:
   - `androidApkUrl`
   - `iosTestFlightUrl`
   - `webAppUrl`
٤. انشر المجلد `download-page/` على `Cloudflare Pages`:

```bash
npx wrangler pages deploy download-page --project-name daily-tasks-download
```

أرسل رابط `Cloudflare Pages` للمدير ليتمكن من التحميل على أندرويد أو آيفون من رابط واحد.
