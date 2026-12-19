import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:xml/xml.dart';

/// Максимум символов текста, отправляемого в API.
const int maxTextLength = 100000;

enum ParseErrorKind { empty, noTextLayer, tooLong, unsupported }

class ParseResult {
  final String? text;
  final String? fileName;
  final int? fileSize;
  final ParseErrorKind? error;
  final String? errorMessage;
  final bool truncated;

  const ParseResult.ok(this.text,
      {this.fileName, this.fileSize, this.truncated = false})
      : error = null,
        errorMessage = null;

  const ParseResult.error(this.error, this.errorMessage)
      : text = null,
        fileName = null,
        fileSize = null,
        truncated = false;
}

class FileParser {
  static const allowedExtensions = ['txt', 'pdf', 'docx'];

  /// Выбор файла пользователем.
  static Future<ParseResult?> pickAndParse() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: allowedExtensions,
    );
    if (file == null) return null;
    final ext = (file.extension ??
            (file.name.contains('.')
                ? file.name.split('.').last
                : ''))
        .toLowerCase();
    final res = await parse(ext, file);
    if (res.text != null) {
      return ParseResult.ok(res.text!,
          fileName: res.fileName,
          fileSize: await file.length(),
          truncated: res.truncated);
    }
    return res;
  }

  static Future<ParseResult> parse(String ext, PlatformFile file) async {
    switch (ext) {
      case 'txt':
        return _parseTxt(file);
      case 'pdf':
        return _parsePdf(file);
      case 'docx':
        return _parseDocx(file);
      default:
        return ParseResult.error(ParseErrorKind.unsupported,
            'Формат .${ext.isEmpty ? "?" : ext} не поддерживается. '
                'Выберите .txt, .pdf или .docx.');
    }
  }

  static Future<Uint8List> _bytes(PlatformFile file) async {
    // На Android path часто null (content:// URI) — читаем байты через плагин.
    if (file.path != null) return File(file.path!).readAsBytes();
    return file.readAsBytes();
  }

  static Future<ParseResult> _parseTxt(PlatformFile file) async {
    try {
      String raw;
      if (file.path != null) {
        raw = await File(file.path!).readAsString(encoding: utf8);
      } else {
        raw = utf8.decode(await _bytes(file));
      }
      return _finish(raw.trim(), file.name);
    } catch (e) {
      return ParseResult.error(ParseErrorKind.empty,
          'Не удалось прочитать текстовый файл: $e');
    }
  }

  static Future<ParseResult> _parsePdf(PlatformFile file) async {
    String? path = file.path;
    // pdfrx требует файл на диске.
    String? tempPath;
    if (path == null) {
      final bytes = await _bytes(file);
      final tmp = File(
          '${Directory.systemTemp.path}/lecture_${DateTime.now().millisecondsSinceEpoch}.pdf');
      await tmp.writeAsBytes(bytes, flush: true);
      tempPath = tmp.path;
      path = tempPath;
    }
    try {
      final doc = await PdfDocument.openFile(path);
      try {
        final buffer = StringBuffer();
        for (var i = 0; i < doc.pages.length; i++) {
          final page = doc.pages[i];
          final text = await page.loadText();
          buffer.write(text?.fullText ?? '');
          buffer.writeln();
        }
        return _finish(buffer.toString().trim(), file.name);
      } finally {
        await doc.dispose();
      }
    } catch (e) {
      return const ParseResult.error(ParseErrorKind.noTextLayer,
          'Не удалось извлечь текст из PDF. Возможно, это скан без '
              'текстового слоя — распознавание OCR не поддерживается.');
    } finally {
      if (tempPath != null) {
        try {
          await File(tempPath).delete();
        } catch (_) {}
      }
    }
  }

  static Future<ParseResult> _parseDocx(PlatformFile file) async {
    try {
      final bytes = await _bytes(file);
      final archive = ZipDecoder().decodeBytes(bytes);
      final entry = archive.findFile('word/document.xml');
      if (entry == null) {
        return const ParseResult.error(ParseErrorKind.empty,
            'В файле .docx не найден текстовый документ.');
      }
      final xmlString = utf8.decode(entry.content as List<int>);
      final doc = XmlDocument.parse(xmlString);
      final paragraphs = <String>[];
      // Ищем все w:p и собираем текст из w:t внутри.
      for (final p in doc.findAllElements('w:p')) {
        final buf = StringBuffer();
        for (final t in p.findAllElements('w:t')) {
          buf.write(t.innerText);
        }
        final line = buf.toString().trim();
        if (line.isNotEmpty) paragraphs.add(line);
      }
      return _finish(paragraphs.join('\n'), file.name);
    } catch (e) {
      return ParseResult.error(ParseErrorKind.empty,
          'Не удалось прочитать .docx файл: $e');
    }
  }

  static ParseResult _finish(String text, String fileName) {
    if (text.isEmpty) {
      return const ParseResult.error(ParseErrorKind.noTextLayer,
          'В файле не найдено текста. Если это скан — нужен PDF с текстовым '
              'слоем или другой формат.');
    }
    if (text.length > maxTextLength) {
      // Обрезаем аккуратно по границе предложения.
      var cut = text.lastIndexOf('. ', maxTextLength);
      if (cut < maxTextLength ~/ 2) cut = maxTextLength;
      return ParseResult.ok(text.substring(0, cut),
          fileName: fileName, truncated: true);
    }
    return ParseResult.ok(text, fileName: fileName);
  }
}

/// Разбор ответа Gemini: снимает markdown-ограждения ```json ... ```.
String cleanJsonResponse(String raw) {
  var s = raw.trim();
  final fence = RegExp(r'^```(?:json)?\s*', caseSensitive: false);
  final endFence = RegExp(r'\s*```\s*$');
  s = s.replaceFirst(fence, '');
  s = s.replaceFirst(endFence, '');
  // Иногда модель добавляет текст до/после JSON — ищем первый { и последний }.
  final start = s.indexOf('{');
  final end = s.lastIndexOf('}');
  if (start >= 0 && end > start) {
    s = s.substring(start, end + 1);
  }
  return s.trim();
}
