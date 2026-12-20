import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Результат сжатия изображения для отправки в API.
class CompressedImage {
  final Uint8List bytes;
  final String mimeType;

  const CompressedImage(this.bytes, this.mimeType);
}

/// «Бережное» сжатие фото перед отправкой в Gemini/прокси:
/// - длинная сторона > 1600 px → пропорциональное уменьшение до 1600 px;
/// - перекодирование в JPEG q85 (хватает для текста, формул и рукописи);
/// - EXIF-ориентация запекается в пиксели (bakeOrientation), чтобы
///   вертикальные фото с камеры не уходили набок;
/// - уже маленькие файлы (< 500 КБ и <= 1600 px) не трогаем.
class ImageCompressor {
  static const int maxSide = 1600;
  static const int skipBytes = 500 * 1024;

  static Future<CompressedImage> compress(
      Uint8List bytes, String mimeType) async {
    final original = CompressedImage(bytes, mimeType);
    try {
      var decoded = img.decodeImage(bytes);
      if (decoded == null) return original;
      decoded = img.bakeOrientation(decoded);
      final w = decoded.width;
      final h = decoded.height;
      final longSide = w > h ? w : h;
      if (bytes.length < skipBytes && longSide <= maxSide) {
        return original;
      }
      var out = decoded;
      if (longSide > maxSide) {
        final scale = maxSide / longSide;
        out = img.copyResize(decoded,
            width: (w * scale).round(),
            height: (h * scale).round(),
            interpolation: img.Interpolation.cubic);
      }
      return CompressedImage(
          Uint8List.fromList(img.encodeJpg(out, quality: 85)),
          'image/jpeg');
    } catch (_) {
      // Не смогли декодировать/пережать — отправляем как есть,
      // лучше оригинал, чем упавший разбор.
      return original;
    }
  }
}
