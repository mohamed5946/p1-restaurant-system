import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';

class CompressedProductImage {
  final Uint8List bytes;
  final String mimeType;

  const CompressedProductImage({
    required this.bytes,
    required this.mimeType,
  });
}

/// SOLID Image Picker & Compressor contract for Manager Product Uploads.
/// Applies resize-first (long side <= 1200px, ratio-adjusted short side) + WebP quality 80
/// on Android, with resized `dart:ui` fallback on Windows Desktop.
abstract class ProductImageService {
  Future<CompressedProductImage?> pickAndCompressFromGallery();
}

class DefaultProductImageService implements ProductImageService {
  static const int _targetMaxLongSide = 1200;
  static const int _webpQuality = 80; // Never 100 (lossless trap), never default 95

  final ImagePicker _picker;

  DefaultProductImageService({ImagePicker? picker})
      : _picker = picker ?? ImagePicker();

  @override
  Future<CompressedProductImage?> pickAndCompressFromGallery() async {
    final picked = await _picker.pickImage(source: ImageSource.gallery);
    if (picked == null) return null;
    final rawBytes = await picked.readAsBytes();
    if (rawBytes.isEmpty) return null;
    return compressRawBytes(rawBytes);
  }

  Future<CompressedProductImage> compressRawBytes(Uint8List rawBytes) async {
    final codec = await ui.instantiateImageCodec(rawBytes);
    final frame = await codec.getNextFrame();
    final origW = frame.image.width;
    final origH = frame.image.height;
    frame.image.dispose();

    final shortSide = math.min(origW, origH);
    final longSide = math.max(origW, origH);

    // Compute ratio-adjusted short side so the LONG side lands at <= _targetMaxLongSide
    final targetLong = math.min(longSide, _targetMaxLongSide);
    final targetShort = math.max(
      64,
      (targetLong * shortSide / math.max(1, longSide)).round(),
    );

    if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
      try {
        final webpBytes = await FlutterImageCompress.compressWithList(
          rawBytes,
          minWidth: targetShort,
          minHeight: targetShort,
          quality: _webpQuality,
          format: CompressFormat.webp,
        );
        if (webpBytes.isNotEmpty) {
          return CompressedProductImage(
            bytes: webpBytes,
            mimeType: 'image/webp',
          );
        }
      } catch (_) {}

      // Fallback to JPEG quality 80 if WebP codec fails on device — never upload raw 5 MB photo!
      try {
        final jpgBytes = await FlutterImageCompress.compressWithList(
          rawBytes,
          minWidth: targetShort,
          minHeight: targetShort,
          quality: _webpQuality,
          format: CompressFormat.jpeg,
        );
        if (jpgBytes.isNotEmpty) {
          return CompressedProductImage(
            bytes: jpgBytes,
            mimeType: 'image/jpeg',
          );
        }
      } catch (_) {}
    }

    // Windows Desktop fallback: resize first via dart:ui codec so uploaded image is compact & EXIF-stripped
    final targetW = origW >= origH ? targetLong : targetShort;
    final targetH = origH > origW ? targetLong : targetShort;
    final resizedCodec = await ui.instantiateImageCodec(
      rawBytes,
      targetWidth: targetW,
      targetHeight: targetH,
    );
    final resizedFrame = await resizedCodec.getNextFrame();
    final byteData = await resizedFrame.image.toByteData(
      format: ui.ImageByteFormat.png,
    );
    resizedFrame.image.dispose();

    if (byteData != null) {
      return CompressedProductImage(
        bytes: byteData.buffer.asUint8List(),
        mimeType: 'image/png',
      );
    }

    return CompressedProductImage(bytes: rawBytes, mimeType: 'image/jpeg');
  }
}
