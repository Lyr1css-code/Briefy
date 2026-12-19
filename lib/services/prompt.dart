import '../storage.dart';
import 'file_parser.dart';

/// Стиль объяснения → инструкция для промпта.
String _styleInstruction(ExplainStyle style) {
  switch (style) {
    case ExplainStyle.simple:
      return 'Подавай материал точно и академично, но доступно: профильная '
          'терминология, строгие формулировки, короткие аналогии для '
          'иллюстрации.';
    case ExplainStyle.brief:
      return 'Будь максимально краток и точен: только факты, точные '
          'определения и суть, без воды и рассуждений.';
    case ExplainStyle.exam:
      return 'Объясняй подробно, строго и академично, как для подготовки '
          'к экзамену: точные формулировки, профильная терминология, '
          'важные нюансы и типичные ошибки.';
  }
}

/// Ориентировочное число карточек по объёму текста.
int targetCardCount(int textLength) {
  if (textLength < 8000) return 8;
  if (textLength < 20000) return 12;
  if (textLength < 45000) return 16;
  return 20;
}

/// Общий промпт для обоих провайдеров.
String buildLecturePrompt({
  required String sourceName,
  required String lectureText,
  required int quizCount,
  required ExplainStyle style,
}) {
  final truncatedNote = lectureText.length >= maxTextLength
      ? '\n\n(Текст обрезан до первых $maxTextLength символов.)'
      : '';
  final cardCount = targetCardCount(lectureText.length);
  return '''Ты — ассистент, который помогает первокурсникам быстро и точно осваивать учебный материал.

Источник: "$sourceName".$truncatedNote

Ниже — текст лекции/конспекта:
"""
$lectureText
"""

Задача:
1. Выдели САМУЮ ВАЖНУЮ теорию без воды — то, что реально нужно знать и понимать.
2. ${_styleInstruction(style)}
3. Пиши в академическом стиле: точные формулировки, профильная
   терминология (с краткими пояснениями при первом упоминании),
   строгие определения — без фактических ошибок.
4. В конце составь проверочный тест на понимание ровно из $quizCount вопросов.

Ответь СТРОГО валидным JSON без markdown и пояснений, в формате:
{
  "title": "Краткое название темы",
  "summary_cards": [
    {
      "topic": "Заголовок карточки",
      "explanation": "Понятное и интересное объяснение с примером",
      "takeaway": "Главная мысль в 1 предложении"
    }
  ],
  "quiz": [
    {
      "question": "Вопрос",
      "options": ["Вариант 1", "Вариант 2", "Вариант 3", "Вариант 4"],
      "correct_index": 0,
      "explanation": "Почему этот ответ правильный"
    }
  ]
}

Требования:
- Ориентировочно $cardCount карточек теории (допустимо ±2 в зависимости от плотности материала — для длинных лекций карточек должно быть больше).
- Каждая карточка — отдельный подтема/понятие, не смешивай разные темы в одной.
- Ровно $quizCount вопросов в quiz, у каждого ровно 4 варианта ответа.
- correct_index — целое число от 0 до 3.
- Все тексты на русском языке.''';
}
