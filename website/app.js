document.addEventListener('DOMContentLoaded', () => {
  const translations = window.SAKAN_I18N || {};
  const supported = Object.keys(translations);
  let currentLang = 'ar';
  let currentMood = 'calm';

  // 1. Mobile Navigation Toggle
  const menuToggle = document.getElementById('menuToggle');
  const navLinks = document.getElementById('navLinks');
  if (menuToggle && navLinks) {
    menuToggle.addEventListener('click', () => {
      navLinks.classList.toggle('open');
    });
    navLinks.querySelectorAll('a').forEach((link) => {
      link.addEventListener('click', () => navLinks.classList.remove('open'));
    });
  }

  // 2. Spiritual Mood Companion updater
  const ayahText = document.getElementById('ayahText');
  const ayahRef = document.getElementById('ayahRef');
  const moodNote = document.getElementById('moodNote');

  function renderMood() {
    const dict = translations[currentLang] || translations.ar;
    const data = dict?.moods?.[currentMood];
    if (data && ayahText && ayahRef && moodNote) {
      ayahText.textContent = data.ayah;
      ayahRef.textContent = data.ref;
      moodNote.textContent = data.note;
    }
  }

  const moodPills = document.querySelectorAll('.mood-pill');
  moodPills.forEach((pill) => {
    pill.addEventListener('click', () => {
      moodPills.forEach((p) => p.classList.remove('active'));
      pill.classList.add('active');
      currentMood = pill.dataset.mood || 'calm';
      renderMood();
    });
  });

  // 3. FAQ Accordion
  document.querySelectorAll('.faq-question').forEach((btn) => {
    btn.addEventListener('click', () => {
      const item = btn.closest('.faq-item');
      if (!item) return;
      const wasOpen = item.classList.contains('open');
      document.querySelectorAll('.faq-item').forEach((el) => el.classList.remove('open'));
      if (!wasOpen) item.classList.add('open');
    });
  });

  // 4. Smart Device Detection for Store Download Highlight
  const ua = navigator.userAgent || navigator.vendor || '';
  const isIOS = /iPad|iPhone|iPod/.test(ua) && !window.MSStream;
  const isHuawei = /Huawei|Honor/i.test(ua);
  const isAndroid = /Android/i.test(ua);

  const banner = document.getElementById('deviceBanner');
  const title = document.getElementById('detectedDeviceTitle');
  const desc = document.getElementById('detectedDeviceDesc');
  const btn = document.getElementById('detectedDeviceBtn');

  const btnGoogle = document.getElementById('btnGoogle');
  const btnApple = document.getElementById('btnApple');
  const btnHuawei = document.getElementById('btnHuawei');

  function renderDeviceBanner() {
    if (!banner || !title || !desc || !btn) return;
    const dict = translations[currentLang] || translations.ar;
    if (isIOS && btnApple) {
      banner.style.display = 'flex';
      title.textContent = dict.iosTitle;
      desc.textContent = dict.iosDesc;
      btn.href = btnApple.href;
      btnApple.classList.add('recommended');
    } else if (isHuawei && btnHuawei) {
      banner.style.display = 'flex';
      title.textContent = dict.huaweiTitle;
      desc.textContent = dict.huaweiDesc;
      btn.href = btnHuawei.href;
      btnHuawei.classList.add('recommended');
    } else if (isAndroid && btnGoogle) {
      banner.style.display = 'flex';
      title.textContent = dict.androidTitle;
      desc.textContent = dict.androidDesc;
      btn.href = btnGoogle.href;
      btnGoogle.classList.add('recommended');
    }
  }

  // 5. Apply Language
  const langSelect = document.getElementById('langSelect');

  function applyLanguage(langCode) {
    const lang = supported.includes(langCode) ? langCode : 'ar';
    currentLang = lang;
    const dict = translations[lang];
    if (!dict) return;

    document.documentElement.lang = lang;
    document.documentElement.dir = dict.dir || 'rtl';
    if (dict.title) document.title = dict.title;

    document.querySelectorAll('[data-i18n]').forEach((el) => {
      const key = el.getAttribute('data-i18n');
      if (key && dict[key] !== undefined) {
        el.textContent = dict[key];
      }
    });

    if (langSelect && langSelect.value !== lang) {
      langSelect.value = lang;
    }

    try {
      localStorage.setItem('sakan_website_lang', lang);
    } catch (_) {}

    renderMood();
    renderDeviceBanner();
  }

  // Detect initial language: ?lang=xx > localStorage > navigator.language > 'ar'
  const urlLang = new URLSearchParams(window.location.search).get('lang');
  let savedLang = null;
  try {
    savedLang = localStorage.getItem('sakan_website_lang');
  } catch (_) {}
  const browserLang = (navigator.language || 'ar').slice(0, 2).toLowerCase();

  const initialLang = supported.includes(urlLang)
    ? urlLang
    : supported.includes(savedLang)
      ? savedLang
      : supported.includes(browserLang)
        ? browserLang
        : 'ar';

  if (langSelect) {
    langSelect.addEventListener('change', (e) => {
      applyLanguage(e.target.value);
    });
  }

  applyLanguage(initialLang);
});
