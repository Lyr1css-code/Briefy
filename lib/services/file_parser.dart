import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:xml/xml.dart';

import 'image_compress.dart';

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

  /// Байты изображения (jpg/png/webp) — для фото-конспектов,
  /// текст из них извлекает Gemini (OCR), а не парсер.
  final Uint8List? imageBytes;
  final String? imageMimeType;

  bool get isImage => imageBytes != null;

  const ParseResult.ok(this.text,
      {this.fileName,
      this.fileSize,
      this.truncated = false,
      this.imageBytes,
      this.imageMimeType})
      : error = null,
        errorMessage = null;

  const ParseResult.error(this.error, this.errorMessage)
      : text = null,
        fileName = null,
        fileSize = null,
        truncated = false,
        imageBytes = null,
        imageMimeType = null;
}

class FileParser {
  static const allowedExtensions = [
    'txt', 'pdf', 'docx', 'jpg', 'jpeg', 'png', 'webp'
  ];
  static const _imageExtensions = {'jpg', 'jpeg', 'png', 'webp'};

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
    if (res.text != null || res.isImage) {
      return ParseResult.ok(res.text ?? '',
          fileName: res.fileName,
          fileSize: await file.length(),
          truncated: res.truncated,
          imageBytes: res.imageBytes,
          imageMimeType: res.imageMimeType);
    }
    return res;
  }

  /// Множественный выбор фото (jpg/png/webp) — страницы лекции.
  /// Порядок в результате = порядок выбора в системном диалоге;
  /// UI позволяет менять его вручную перед отправкой.
  static Future<List<ParseResult>> pickImages() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: _imageExtensions.toList(),
    );
    final results = <ParseResult>[];
    for (final file in files) {
      final ext = (file.extension ??
              (file.name.contains('.')
                  ? file.name.split('.').last
                  : ''))
          .toLowerCase();
      if (!_imageExtensions.contains(ext)) continue;
      final res = await parse(ext, file);
      if (res.isImage) {
        results.add(ParseResult.ok('',
            fileName: res.fileName,
            fileSize: await file.length(),
            imageBytes: res.imageBytes,
            imageMimeType: res.imageMimeType));
      }
    }
    return results;
  }

  static Future<ParseResult> parse(String ext, PlatformFile file) async {
    switch (ext) {
      case 'txt':
        return _parseTxt(file);
      case 'pdf':
        return _parsePdf(file);
      case 'docx':
        return _parseDocx(file);
      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'webp':
        return _parseImage(file, ext);
      default:
        return ParseResult.error(ParseErrorKind.unsupported,
            'Формат .${ext.isEmpty ? "?" : ext} не поддерживается. '
                'Выберите .txt, .pdf, .docx или фото (jpg, png, webp).');
    }
  }

  static Future<Uint8List> _bytes(PlatformFile file) async {
    // Единый путь для всех платформ: на Android path может быть null
    // (content://), на Web uri — blob: URL; readAsBytes работает везде
    // (file_picker 13.x читает файл по требованию).
    return file.readAsBytes();
  }

  static Future<ParseResult> _parseTxt(PlatformFile file) async {
    try {
      final raw = utf8.decode(await _bytes(file));
      return _finish(raw.trim(), file.name);
    } catch (e) {
      return ParseResult.error(ParseErrorKind.empty,
          'Не удалось прочитать текстовый файл: $e');
    }
  }

  static Future<ParseResult> _parsePdf(PlatformFile file) async {
    try {
      // Открываем из байтов — на Android file.path часто null (content://).
      final bytes = await _bytes(file);
      final doc = await PdfDocument.openData(bytes,
          sourceName: file.name);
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

  /// Фото конспекта/слайдов: текст не извлекаем локально —
  /// байты уходят в Gemini как inline_data, OCR делает модель.
  static Future<ParseResult> _parseImage(PlatformFile file, String ext) async {
    try {
      final bytes = await _bytes(file);
      if (bytes.isEmpty) {
        return const ParseResult.error(ParseErrorKind.empty,
            'Файл изображения пуст — выберите другой.');
      }
      final mime = switch (ext) {
        'png' => 'image/png',
        'webp' => 'image/webp',
        _ => 'image/jpeg',
      };
      // Камерные фото весят мегабайты и ломают лимит payload у прокси —
      // перед отправкой бережно сжимаем (EXIF-ориентация запекается).
      final compressed = await ImageCompressor.compress(bytes, mime);
      return ParseResult.ok('',
          fileName: file.name,
          imageBytes: compressed.bytes,
          imageMimeType: compressed.mimeType);
    } catch (e) {
      return ParseResult.error(ParseErrorKind.empty,
          'Не удалось прочитать изображение: $e');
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
  // Забор может стоять отдельными строками (в т.ч. с языком: ```JSON)
  // или слипаться с JSON: ```json{...}```.
  s = s.replaceAll(
      RegExp(r'^[ \t]*```[A-Za-z0-9_-]*[ \t]*$', multiLine: true), '');
  s = s.replaceFirst(RegExp(r'^```[A-Za-z0-9_-]*[ \t]*'), '');
  // Иногда модель добавляет текст до/после JSON — ищем первый { и последний }.
  final start = s.indexOf('{');
  final end = s.lastIndexOf('}');
  if (start >= 0 && end > start) {
    s = s.substring(start, end + 1);
  }
  return s.trim();
}
