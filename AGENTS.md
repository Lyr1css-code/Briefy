# Памятка для агентов/разработчиков (Briefy -> Konsvy)

AI-ассистент для учёбы: Flutter (web + Android APK) + Cloudflare Worker (`worker/index.js`) на базе Gemini API (Groq удалён).

## Текущие задачи

1. **Починить ошибки продакшена (HTTP 503 и «Gemini вернул ответ в неожиданном формате»):**
   - В `worker/index.js`: добавить retry (до 2 повторов с паузой 1–2 с) при 503/429/UNAVAILABLE от Gemini API, fallback на `gemini-2.5-flash-lite`, проверку `candidates[0].content.parts[0].text` и возврат понятного JSON с реальной ошибкой.
   - В Flutter (`lib/`): очищать markdown-обёртку ` ```json ... ``` ` перед `jsonDecode`, показывать реальную ошибку от воркера вместо общего «неожиданного формата», проверить отсутствие старых полей `groq`.
2. **Переименовать проект с Briefy на Konsvy:**
   - Обновить отображаемое имя в UI (`lib/`), `web/index.html`, `web/manifest.json`, `android:label` в `AndroidManifest.xml`, `README.md` и `--base-href "/Konsvy/"` в `.github/workflows/web.yml`.

## Жёсткие ограничения (НЕ нарушать)

- **НЕ менять** Android `applicationId` / `namespace` и ключи `SharedPreferences` — APK должен обновляться поверх старого Briefy с сохранением данных пользователей.
- **НЕ коммитить секреты** (`GEMINI_API_KEY` хранится только в Cloudflare Secrets).

## Обновление версии

Версия задаётся в формате SemVer `MAJOR.MINOR.PATCH+BUILD`
(например, `1.1.0+11`) в `pubspec.yaml`. GitHub Actions берёт
версию сборки оттуда — **не указывайте версию в workflow руками**.

При **каждом** обновлении версии синхронно обновляйте три места:

1. `pubspec.yaml` — поле `version` (новый `MAJOR.MINOR.PATCH+BUILD`;
   `BUILD` должен строго расти).
2. `lib/data/changelog.dart` — добавьте `ReleaseNote` для новой версии
   в начало списка (список отсортирован от новых к старым). Окно
   «Что нового» показывается автоматически по этому списку.
3. `README.md` — обновите список «Основные возможности»: добавьте новые
   фичи версии и уберите/переформулируйте устаревшие описания.
   Бейдж версии в шапке динамический (GitHub Releases) — его трогать
   не нужно.

## Проверки перед коммитом (ограничение по ОЗУ: 4 ГБ DDR3 в одноканале)

- Запускать строго по очереди, **не параллельно**:
  1. `flutter analyze` — без ошибок.
  2. `flutter test --concurrency=1 --no-pub` — все тесты проходят.
- Не запускать эмуляторы/браузеры локально; тяжёлые релизные сборки web/APK отдавать в GitHub Actions.
