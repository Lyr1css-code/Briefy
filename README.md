# Briefy

Мобильное Android-приложение для студентов на Flutter (бывш. Lecture Tutor). Загружаете лекцию
(`.txt`, `.pdf`, `.docx`) или вставляете текст вручную — приложение через
бесплатный Gemini API разбирает материал в понятные карточки теории и в конце
предлагает интерактивный тест с разбором ошибок.

## Возможности

- Парсинг `.txt` (UTF-8), `.pdf` (извлечение текстового слоя), `.docx`
  (`word/document.xml` через archive+xml — без тяжёлых зависимостей).
- Проверка сканов PDF без текстового слоя и защита от пустых запросов в API.
- Структурированный JSON-ответ Gemini (`responseMimeType: application/json`).
- Свайпаемые карточки теории с прогресс-баром, тест по одному вопросу,
  экран результата со списком ошибок.
- Светлая/тёмная тема, выбор модели, локальная история лекций.
- API-ключ можно задать в приложении (настройки) или встроить в сборку
  через `--dart-define`.

## Сборка APK

Перед первым запуском workflow добавьте секрет `GEMINI_API_KEY`:
**Settings → Secrets and variables → Actions → New repository secret**.

Workflow `.github/workflows/build_apk.yml` на каждый push в `main`
(и вручную через `workflow_dispatch`) выполняет `flutter pub get`,
`flutter analyze`, собирает release-APK, выкладывает его как Artifact
`briefy-apk` и создаёт/обновляет GitHub Release с тегом `v<версия>`
(версия берётся из `pubspec.yaml`, `.apk` прикрепляется без zip-архива).

### Обновления внутри приложения

Приложение проверяет `releases/latest` при запуске и по кнопке
«Проверить обновления» в настройках, скачивает APK и открывает
системный установщик.

- Репозиторий публичный → токен не нужен.
- Если репозиторий приватный — добавьте секрет `GITHUB_PAT`
  (Personal Access Token с `repo` scope): он передаётся в сборку
  через `--dart-define=GITHUB_TOKEN`.
- При смене версии увеличивайте `version` в `pubspec.yaml`
  (например `1.0.0+1` → `1.0.1+2`) — тогда соберётся новый релиз
  и приложение предложит обновление.

Локальная сборка:

```bash
flutter pub get
flutter run                                  # debug
flutter build apk --release \
  --dart-define=GEMINI_API_KEY=ВАШ_КЛЮЧ       # release
```

Если ключ не передан при сборке — введите его на экране «Настройки»
в приложении (сохраняется локально).

## Структура

```
lib/
  main.dart                  — тема, навигация, MaterialApp
  models.dart                — SummaryCard, QuizQuestion, LectureResult, SavedLecture
  storage.dart               — настройки и история (shared_preferences)
  services/
    file_parser.dart         — txt/pdf/docx, лимит длины, очистка JSON
    gemini.dart              — REST generateContent, промпт, обработка ошибок
  screens/
    home_screen.dart         — история лекций
    upload_screen.dart       — загрузка файла/текста, выбор числа вопросов
    cards_screen.dart        — свайпаемые карточки теории
    quiz_screen.dart         — тест с мгновенной подсветкой
    result_screen.dart       — итог, ошибки, повтор
    settings_screen.dart     — API key, модель, тема
```
