(function initPortal() {
  const config = window.DAILY_TASKS_PORTAL_CONFIG || {};

  const COPY = {
    ar: {
      dir: 'rtl',
      toggle: 'English',
      title: 'تطبيق المهام اليومية',
      subtitle:
        'نسخة بسيطة وسريعة لمتابعة مهام اليوم، الترحيل التلقائي، والتذكيرات بدون تعقيد.',
      updatedPrefix: 'آخر تحديث:',
      androidTag: 'تثبيت مباشر',
      androidDesc: 'حمّل ملف التثبيت مباشرة وافتحه على هاتف أندرويد.',
      androidBtn: 'تحميل ملف APK',
      androidMissing: 'رابط APK غير مضاف بعد في config.js',
      androidHint: 'قد يطلب الهاتف السماح بالتثبيت من المتصفح عند الفتح لأول مرة.',
      iosTag: 'TestFlight / ويب',
      iosDesc:
        'لأجهزة أبل: يمكنك التثبيت عبر دعوة TestFlight أو استخدام نسخة الويب مباشرة من سفاري.',
      testflightBtn: 'فتح دعوة TestFlight',
      testflightMissing: 'TestFlight غير مفعّل بعد',
      webAppBtn: 'فتح نسخة الويب (Safari)',
      webAppMissing: 'رابط نسخة الويب غير مضاف بعد',
      safariTitle: 'لتثبيت نسخة الويب على الآيفون:',
      step1: 'افتح رابط نسخة الويب في متصفح Safari.',
      step2: 'اضغط على زر المشاركة (Share) أسفل الشاشة.',
      step3: 'اختر «إضافة إلى الشاشة الرئيسية» (Add to Home Screen).',
    },
    en: {
      dir: 'ltr',
      toggle: 'العربية',
      title: 'Daily Tasks App',
      subtitle:
        'A clean, lightweight daily task manager with automatic rollover, reminders, and offline-first sync.',
      updatedPrefix: 'Last updated:',
      androidTag: 'Direct Install',
      androidDesc: 'Download the APK installer directly and open it on Android.',
      androidBtn: 'Download Android APK',
      androidMissing: 'APK URL not configured yet in config.js',
      androidHint:
        'Android may prompt once to allow installing apps from your browser.',
      iosTag: 'TestFlight / Web',
      iosDesc:
        'For Apple devices: install via TestFlight invite or add the Web App to your Home Screen via Safari.',
      testflightBtn: 'Open TestFlight Invite',
      testflightMissing: 'TestFlight link not configured yet',
      webAppBtn: 'Open Web App (Safari)',
      webAppMissing: 'Web App URL not configured yet',
      safariTitle: 'To install the Web App on iPhone:',
      step1: 'Open the Web App link in Safari.',
      step2: 'Tap the Share button at the bottom of the screen.',
      step3: 'Choose "Add to Home Screen".',
    },
  };

  let currentLang = 'ar';

  const el = {
    html: document.documentElement,
    versionBadge: document.getElementById('versionBadge'),
    langToggle: document.getElementById('langToggle'),
    titleText: document.getElementById('titleText'),
    subtitleText: document.getElementById('subtitleText'),
    updatedMeta: document.getElementById('updatedMeta'),
    androidTag: document.getElementById('androidTag'),
    androidDesc: document.getElementById('androidDesc'),
    androidBtn: document.getElementById('androidBtn'),
    androidHint: document.getElementById('androidHint'),
    iosTag: document.getElementById('iosTag'),
    iosDesc: document.getElementById('iosDesc'),
    testflightBtn: document.getElementById('testflightBtn'),
    webAppBtn: document.getElementById('webAppBtn'),
    safariTitle: document.getElementById('safariTitle'),
    step1: document.getElementById('step1'),
    step2: document.getElementById('step2'),
    step3: document.getElementById('step3'),
  };

  /**
   * Allows only http/https (or same-origin relative ./ and /) URLs,
   * blocking javascript:, data:, vbscript:, and protocol-relative // links.
   */
  function sanitizeUrl(rawUrl) {
    if (typeof rawUrl !== 'string') return null;
    const trimmed = rawUrl.trim();
    if (!trimmed || trimmed.startsWith('//')) return null;

    try {
      const parsed = new URL(trimmed, window.location.origin);
      if (parsed.protocol === 'http:' || parsed.protocol === 'https:') {
        return parsed.href;
      }
      return null;
    } catch {
      return null;
    }
  }

  function bindLink(anchor, url, activeText, missingText) {
    const safeHref = sanitizeUrl(url);
    if (safeHref) {
      anchor.href = safeHref;
      anchor.textContent = activeText;
      anchor.classList.remove('disabled');
      anchor.removeAttribute('aria-disabled');
    } else {
      anchor.href = '#';
      anchor.textContent = missingText;
      anchor.classList.add('disabled');
      anchor.setAttribute('aria-disabled', 'true');
    }
  }

  function render() {
    const t = COPY[currentLang];
    el.html.lang = currentLang;
    el.html.dir = t.dir;

    el.versionBadge.textContent = `v${config.appVersion || '1.0.0'}`;
    el.langToggle.textContent = t.toggle;
    el.titleText.textContent = t.title;
    el.subtitleText.textContent = t.subtitle;
    el.updatedMeta.textContent = config.releaseDate
      ? `${t.updatedPrefix} ${config.releaseDate}`
      : '';

    el.androidTag.textContent = t.androidTag;
    el.androidDesc.textContent = t.androidDesc;
    el.androidHint.textContent = t.androidHint;
    bindLink(el.androidBtn, config.androidApkUrl, t.androidBtn, t.androidMissing);

    el.iosTag.textContent = t.iosTag;
    el.iosDesc.textContent = t.iosDesc;
    bindLink(
      el.testflightBtn,
      config.iosTestFlightUrl,
      t.testflightBtn,
      t.testflightMissing
    );
    bindLink(el.webAppBtn, config.webAppUrl, t.webAppBtn, t.webAppMissing);

    el.safariTitle.textContent = t.safariTitle;
    el.step1.textContent = t.step1;
    el.step2.textContent = t.step2;
    el.step3.textContent = t.step3;
  }

  el.langToggle.addEventListener('click', () => {
    currentLang = currentLang === 'ar' ? 'en' : 'ar';
    render();
  });

  render();
})();
