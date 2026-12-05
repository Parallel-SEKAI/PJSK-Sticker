import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pjsk_sticker/image_validation.dart';

/// Bytes of [length] with [prefix] written at the start.
Uint8List _bytes(List<int> prefix, {int length = 16}) {
  final result = Uint8List(length);
  for (var i = 0; i < prefix.length && i < length; i++) {
    result[i] = prefix[i];
  }
  return result;
}

void main() {
  group('isValidImageBytes', () {
    test('accepts a PNG signature', () {
      expect(
        isValidImageBytes(_bytes([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])),
        isTrue,
      );
    });

    test('accepts a JPEG signature', () {
      expect(isValidImageBytes(_bytes([0xFF, 0xD8, 0xFF, 0xE0])), isTrue);
    });

    test('accepts both GIF variants', () {
      // GIF87a
      expect(
        isValidImageBytes(_bytes([0x47, 0x49, 0x46, 0x38, 0x37, 0x61])),
        isTrue,
      );
      // GIF89a
      expect(
        isValidImageBytes(_bytes([0x47, 0x49, 0x46, 0x38, 0x39, 0x61])),
        isTrue,
      );
    });

    test('accepts a WebP container', () {
      final bytes = Uint8List(20)
        ..setRange(0, 4, [0x52, 0x49, 0x46, 0x46]) // RIFF
        ..setRange(8, 12, [0x57, 0x45, 0x42, 0x50]); // WEBP
      expect(isValidImageBytes(bytes), isTrue);
    });

    test('rejects a RIFF container that is not WebP', () {
      final bytes = Uint8List(20)
        ..setRange(0, 4, [0x52, 0x49, 0x46, 0x46])
        ..setRange(8, 12, [0x41, 0x56, 0x49, 0x20]); // AVI
      expect(isValidImageBytes(bytes), isFalse);
    });

    test('rejects data shorter than the smallest signature', () {
      for (var length = 0; length < 12; length++) {
        expect(
          isValidImageBytes(Uint8List(length)),
          isFalse,
          reason: 'length $length',
        );
      }
    });

    test('rejects an unknown format', () {
      expect(
        isValidImageBytes(_bytes([0x00, 0x01, 0x02, 0x03, 0x04, 0x05])),
        isFalse,
      );
    });

    test('rejects a text file that merely looks like an image', () {
      final text = Uint8List.fromList('PNG is not a file header'.codeUnits);
      expect(isValidImageBytes(text), isFalse);
    });

    test('rejects a truncated PNG signature', () {
      // Only the first byte of the PNG magic is present.
      expect(isValidImageBytes(_bytes([0x89], length: 16)), isFalse);
    });

    test('does not depend on trailing bytes', () {
      final long = _bytes(
        [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A],
        length: 4096,
      );
      expect(isValidImageBytes(long), isTrue);
    });
  });
}
