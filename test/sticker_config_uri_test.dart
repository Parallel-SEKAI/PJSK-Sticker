import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pjsk_sticker/editor/sticker_config_payload.dart';
import 'package:pjsk_sticker/editor/sticker_config_uri.dart';
import 'package:pjsk_sticker/sticker.dart';

StickerConfigPayload _parse(Map<String, dynamic> query) {
  return parseStickerConfigUri(
    Uri.parse('https://api.parallel-sekai.org/pjsk-sticker').replace(
      queryParameters: query,
    ),
    fallbackCharacter: 'emu',
    fallbackSelectedSticker: 12,
    fonts: const ['__system__', 'MyFont'],
  );
}

void main() {
  group('parseStickerConfigUri', () {
    test('parses the layers payload', () {
      final layers = jsonEncode([
        TextLayer(id: 'a', content: 'one').toJson(),
        TextLayer(id: 'b', content: 'two').toJson(),
      ]);

      final payload = _parse({
        'character': 'rin',
        'character_index': '7',
        'layers_json': layers,
      });

      expect(payload.character, 'rin');
      expect(payload.selectedSticker, 7);
      expect(payload.layers.map((layer) => layer.content), ['one', 'two']);
    });

    test('falls back to the current state when the URI omits fields', () {
      final payload = _parse({
        'layers_json': jsonEncode([TextLayer(content: 'x').toJson()]),
      });

      expect(payload.character, 'emu');
      expect(payload.selectedSticker, 12);
    });

    test('parses the legacy single-layer parameters', () {
      final payload = _parse({
        'text': 'legacy',
        'font_size': '33',
        'stroke_width': '2',
        'rotation_angle': '5',
        'position': ['7', '9'],
        'font_path': 'MyFont',
        'text_color': ['1', '2', '3'],
      });

      final layer = payload.layers.single;
      expect(layer.content, 'legacy');
      expect(layer.fontSize, 33);
      expect(layer.edgeSize, 2);
      expect(layer.lean, 5);
      expect(layer.font, 1);
      expect(layer.useCustomColor, isTrue);
      expect(layer.customColor.toARGB32(), 0xFF010203);
    });

    test('rejects an empty layers list', () {
      expect(
        () => _parse({'layers_json': '[]'}),
        throwsA(isA<ConfigParseException>()),
      );
    });

    test('rejects malformed JSON', () {
      expect(
        () => _parse({'layers_json': '{not json'}),
        throwsA(isA<ConfigParseException>()),
      );
    });

    test('rejects a layer that is not an object', () {
      expect(
        () => _parse({'layers_json': '["text"]'}),
        throwsA(isA<ConfigParseException>()),
      );
    });

    test('rejects a layer with a wrongly typed field', () {
      expect(
        () => _parse({
          'layers_json': jsonEncode([
            {'c': 'x', 's': 'big'},
          ]),
        }),
        throwsA(isA<ConfigParseException>()),
      );
    });

    test('sanitizes out-of-range values from a config', () {
      final payload = _parse({
        'layers_json': jsonEncode([
          {'c': 'x', 'o': 9.0, 's': -3},
        ]),
      });

      expect(payload.layers.single.opacity, 1.0);
      expect(payload.layers.single.fontSize, 0);
    });
  });
}
