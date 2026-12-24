import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lecture_tutor/services/file_parser.dart';
import 'package:lecture_tutor/services/gemini.dart';

const _lectureJson = '{"title":"Лекция","summary_cards":'
    '[{"topic":"Тема","explanation":"Объяснение","takeaway":"Вывод"}],'
    '"quiz":[]}';

String _body(
  List<Object?> parts, {
  String? finishReason,
  Map<String, dynamic>? promptFeedback,
}) =>
    jsonEncode({
      'candidates': [
        {
          'content': {'parts': parts},
          if (finishReason != null) 'finishReason': finishReason,
        },
      ],
      if (promptFeedback != null) 'promptFeedback': promptFeedback,
    });

void main() {
  group('parseResponseBody', () {
    test('снимает markdown-обёртку ```json … ```', () {
      final result =
          GeminiService.parseResponseBody(_body([{'text': '```json\n'
              '$_lectureJson\n```'}]));
      expect(result.title, 'Лекция');
      expect(result.cards.single.topic, 'Тема');
    });

    test('склеивает все непустые текстовые части', () {
      final result = GeminiService.parseResponseBody(_body([
        {'text': ''},
        {'text': '```json\n{"title":"A",'},
        {'text': '"summary_cards":[{"topic":"T",'},
        {'text': '"explanation":"E","takeaway":"K"}],"quiz":[]}\n```'},
      ]));
      expect(result.title, 'A');
      expect(result.cards.single.explanation, 'E');
    });

    test('пустые части → сообщение с finishReason', () {
      expect(
        () => GeminiService.parseResponseBody(
            _body([{'text': ''}], finishReason: 'MAX_TOKENS')),
        throwsA(isA<GeminiException>().having(
            (e) => e.message, 'message', contains('MAX_TOKENS'))),
      );
    });

    test('blockReason попадает в сообщение', () {
      expect(
        () => GeminiService.parseResponseBody(jsonEncode({
          'promptFeedback': {'blockReason': 'SAFETY'},
        })),
        throwsA(isA<GeminiException>().having(
            (e) => e.message, 'message', contains('SAFETY'))),
      );
    });

    test('ошибка сервера показывается как есть', () {
      expect(
        () => GeminiService.parseResponseBody(jsonEncode({
          'error': {
            'message': 'The model is overloaded',
            'status': 'UNAVAILABLE',
          },
        })),
        throwsA(isA<GeminiException>().having(
            (e) => e.message, 'message', contains('overloaded'))),
      );
    });

    test('не-JSON ответ → понятная ошибка формата', () {
      expect(
        () => GeminiService.parseResponseBody(
            _body([{'text': 'Привет! Вот твои карточки.'}])),
        throwsA(isA<GeminiException>().having(
            (e) => e.message, 'message', contains('неожиданном формате'))),
      );
    });
  });

  group('cleanJsonResponse', () {
    test('слипшийся забор ```json{...}```', () {
      expect(cleanJsonResponse('```json{"a":1}```'), '{"a":1}');
    });

    test('забор отдельными строками и текст вокруг', () {
      expect(
        cleanJsonResponse('Вот результат:\n```JSON\n{"a":1}\n```\nГотово'),
        '{"a":1}',
      );
    });

    test('чистый JSON не меняется', () {
      expect(cleanJsonResponse(' {"a":1} '), '{"a":1}');
    });
  });
}
