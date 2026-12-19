import '../storage.dart';
import 'file_parser.dart';

/// Стиль объяснения → инструкция для промпта.
String _styleInstruction(ExplainStyle style) {
  switch (style) {
    case ExplainStyle.simple:
      return 'Подавай материал просто и с аналогиями: бытовые примеры, '
          'живой тон, минимум терминов без пояснения.';
    case ExplainStyle.brief:
      return 'Будь максимально краток: только факты, определения и суть, '
          'без лишних примеров и рассуждений.';
    case ExplainStyle.exam:
      return 'Объясняй подробно, как для подготовки к экзамену: '
          'точные формулировки, важные нюансы и типичные ошибки.';
  }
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
  return '''Ты — ассистент, который помогает первокурсникам быстро и интересно осваивать учебный материал.

Источник: "$sourceName".$truncatedNote

Ниже — текст лекции/конспекта:
"""
$lectureText
"""

Задача:
1. Выдели САМУЮ ВАЖНУЮ теорию без воды — то, что реально нужно знать и понимать.
2. ${_styleInstruction(style)}
3. Пиши для студента 1 курса на русском языке, без фактических ошибок.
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
- 4–10 карточек теории.
- Ровно $quizCount вопросов в quiz, у каждого ровно 4 варианта ответа.
- correct_index — целое число от 0 до 3.
- Все тексты на русском языке.''';
}
