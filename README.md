<div align="center">

# 📚 Briefy (Lecture Tutor)

**AI-помощник, который превращает лекции и фото рукописных конспектов в структурированные карточки для учёбы.**

Загружаешь текст, `.docx` или серию фото страниц — получаешь ясные карточки теории, интерактивный тест и прогресс по каждой лекции. Доступен как Android-приложение и Web PWA (в т.ч. для iPhone).

[![Flutter](https://img.shields.io/badge/Flutter-Dart-02569B?style=flat-square&logo=flutter)](pubspec.yaml)
[![Platform](https://img.shields.io/badge/Platform-Android%20%2F%20Web%20PWA-3DDC84?style=flat-square&logo=android&logoColor=white)](#-быстрые-ссылки)
[![Release](https://img.shields.io/github/v/release/Lyr1css-code/lecture-tutor?label=Release&color=blue&logo=github)](https://github.com/Lyr1css-code/lecture-tutor/releases/latest)
[![Cloudflare Workers](https://img.shields.io/badge/Proxy-Cloudflare%20Workers-F38020?style=flat-square&logo=cloudflare)](worker/)
[![Gemini API](https://img.shields.io/badge/AI-Gemini%20API-8E75B2?style=flat-square&logo=googlegemini)](https://ai.google.dev)

</div>

---

## 🚀 Быстрые ссылки

<table>
  <tr>
    <td width="50%">
      <a href="https://lyr1css-code.github.io/lecture-tutor/">🌐 <b>Web PWA (iPhone / браузер)</b></a><br>
      <sub>На iPhone: в Safari «Поделиться» → «На экран "Домой"» — и приложение появится как обычное.</sub>
    </td>
    <td width="50%">
      <a href="https://github.com/Lyr1css-code/lecture-tutor/releases/latest">📱 <b>Android APK</b></a><br>
      <sub>Скачай последний релиз и установи — внутри приложения есть автообновления.</sub>
    </td>
  </tr>
</table>

---

## ✨ Основные возможности

- 📄 **Любые конспекты** — разбор текста, `.docx` и **многостраничных фото** рукописных записей: порядок страниц сохраняется, нечитаемые места помечаются `[?]`
- 🖼️ **Бережное авто-сжатие фото** — прямо на устройстве (`1600 px`, JPEG `85%`, `bakeOrientation`): можно отправлять по 9+ страниц за раз без потери читаемости текста и ошибок размера
- 🔎 **Сверка фактов с интернетом (Google Search Grounding)** — опциональный переключатель: пометки расхождений `⚠️ Проверка: …`, блок «Источники проверки», автоматический фолбэк без `tools`, если поиск недоступен
- ⏳ **Понятные лимиты** — время до сброса лимита: в секундах или до полуночи `00:00 PT`
- 🔄 **Автообновления по воздуху (Android)** — приложение само проверяет GitHub Releases и предлагает установку
- 🤖 **Выбор ИИ в настройках** — **Gemini** и **OpenRouter** (фото + текст) или **Groq** (только текст, очень быстро): работают через бесплатный прокси Cloudflare Workers или со своим ключом, отдельным для каждой ИИ
- 🔀 **Переключение ИИ при лимитах** — если у модели закончились лимиты (HTTP 429), приложение предложит другую ИИ и само повторит запрос; при отправке фото в текстовую модель подскажет Vision-модель
- 🏷️ **Подпись модели** — под карточками видно, какая ИИ подготовила разбор
- 🎴 **Карточки и тесты** — ИИ выделяет главное простым языком, в конце проверяет понимание интерактивным тестом
- 📊 **Трекер прогресса** — история лекций, баллы, список ошибок для повторения
- 📚 **Шпаргалка «Как это работает»** — мини-обучение: открывается при первом запуске и всегда доступна по иконке `?` в AppBar
- 🆕 **Окно «Что нового»** — показывается один раз после каждого обновления версии со списком изменений
- 🌙 **Светлая и тёмная тема**, настройка размера шрифта

---

## 🏗 Архитектура

```
┌─────────────────────┐      ┌──────────────────────────┐      ┌─────────────────┐
│ Flutter (Android +  │ ───► │ Cloudflare Worker        │ ───► │ Gemini /        │
│ Web PWA)            │ HTTP │ briefy-proxy             │      │ OpenRouter /    │
│                     │      │ (подстановка ключей,     │      │ Groq            │
│ worker/index.js     │      │  проброс заголовков)     │      └─────────────────┘
└─────────────────────┘      └──────────────────────────┘
```

- **Клиент** — Flutter-приложение (`lib/`), работает на Android и как Web PWA (`web/`)
- **Прокси** — Cloudflare Worker (`worker/`), подставляет серверные ключи Gemini / OpenRouter / Groq, возвращает `provider_used` и при 429 — `RATE_LIMIT` со списком альтернатив; альтернативно можно указать свой ключ прямо в приложении
- **Сборки и деплой** — автоматизированы через GitHub Actions: release-APK публикуется в GitHub Releases, PWA-деплой обновляет GitHub Pages

---

## ▶️ Как использовать / Запустить локально

**Конечному пользователю всё уже готово:**

- 📱 **Android** — скачай APK из [Releases](https://github.com/Lyr1css-code/lecture-tutor/releases/latest)
- 🌐 **iPhone / браузер** — открой [Web PWA](https://lyr1css-code.github.io/lecture-tutor/) и добавь на экран «Домой» через «Поделиться» в Safari

Дальше просто загрузите конспект (текст, `.docx` или фото страниц) и получите карточки и тест.

**Разработчикам** (при желании):

```bash
flutter pub get
flutter run                 # локальный запуск (Android / Chrome для web/)

# worker/ — Cloudflare Worker-прокси (см. worker/README.md)
cd worker && wrangler deploy
```

Сборка release-APK и публикация релизов автоматизированы через GitHub Actions (версия берётся из `pubspec.yaml`).

---

## 📸 Скриншоты

<!-- TODO: добавить скриншоты приложения. Пример:
<div align="center">
  <img src="docs/screenshots/01-main.png" width="30%" />
  <img src="docs/screenshots/02-cards.png" width="30%" />
  <img src="docs/screenshots/03-test.png" width="30%" />
</div>
-->

<sub>Скриншоты появятся здесь — пока секция-заглушка.</sub>

---

## 🔑 Свои API-ключи (опционально)

Приложение работает «из коробки» через встроенный прокси-воркер. Если хочешь использовать **свои** ключи — выбери ИИ в **Настройки → ИИ-модель** и укажи ключ в поле ниже (ключ хранится отдельно для каждой ИИ):

- **Gemini** — бесплатный ключ на [aistudio.google.com](https://aistudio.google.com)
- **OpenRouter** — ключ на [openrouter.ai](https://openrouter.ai) (через Base URL подойдёт любой OpenAI-совместимый API, например DeepSeek)
- **Groq** — ключ на [console.groq.com](https://console.groq.com)

Свой ключ всегда имеет приоритет над встроенным сервером.

---

## 📄 Лицензия

MIT
