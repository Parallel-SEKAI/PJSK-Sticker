import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pjsk_sticker/sticker.dart';

void main() {
  group('TextLayer.fromJson', () {
    test('reads the short keys written by toJson', () {
      final original = TextLayer(
        id: 'layer-1',
        content: 'hello',
        pos: const Offset(12, 34),
        lean: 5,
        fontSize: 42,
        edgeSize: 3,
        font: 2,
        useCustomColor: true,
        customColor: const Color(0xFF112233),
        opacity: 0.5,
        visible: false,
        locked: true,
        bendCurvature: 0.02,
        bendSpacing: 4,
      );

      final restored = TextLayer.fromJson(original.toJson());

      expect(restored.id, 'layer-1');
      expect(restored.content, 'hello');
      expect(restored.pos, const Offset(12, 34));
      expect(restored.lean, 5);
      expect(restored.fontSize, 42);
      expect(restored.edgeSize, 3);
      expect(restored.font, 2);
      expect(restored.useCustomColor, isTrue);
      expect(restored.customColor.toARGB32(), 0xFF112233);
      expect(restored.opacity, 0.5);
      expect(restored.visible, isFalse);
      expect(restored.locked, isTrue);
      expect(restored.bendCurvature, 0.02);
      expect(restored.bendSpacing, 4);
    });

    test('reads the long keys from older configs', () {
      final layer = TextLayer.fromJson({
        'id': 'old',
        'content': 'legacy',
        'pos_x': 8,
        'pos_y': 9,
        'lean': 10,
        'fontSize': 30,
        'edgeSize': 2,
        'font': 1,
        'useCustomColor': false,
        'customColor': 0xFF445566,
        'o': 0.25,
        'visible': true,
        'locked': false,
        'bendSpacing': 1.5,
      });

      expect(layer.id, 'old');
      expect(layer.content, 'legacy');
      expect(layer.pos, const Offset(8, 9));
      expect(layer.opacity, 0.25);
      expect(layer.bendSpacing, 1.5);
    });

    test('converts the legacy bend radius into curvature', () {
      final layer = TextLayer.fromJson({'br': 100.0});
      expect(layer.bendCurvature, closeTo(0.01, 1e-12));
    });

    test('a zero legacy radius means no bending', () {
      final layer = TextLayer.fromJson({'br': 0});
      expect(layer.bendCurvature, 0.0);
    });

    test('rejects a wrongly typed field instead of throwing a TypeError', () {
      expect(
        () => TextLayer.fromJson({'s': 'big'}),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => TextLayer.fromJson({'e': '4'}),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => TextLayer.fromJson({'v': 'yes'}),
        throwsA(isA<FormatException>()),
      );
    });

    test('accepts integer-valued doubles for integer fields', () {
      final layer = TextLayer.fromJson({'e': 3.0, 'f': 1.0});

      expect(layer.edgeSize, 3);
      expect(layer.font, 1);
    });
  });

  group('TextLayer.sanitized', () {
    test('clamps opacity into the paintable range', () {
      expect(TextLayer(content: 'a', opacity: 2.5).sanitized().opacity, 1.0);
      expect(TextLayer(content: 'a', opacity: -1).sanitized().opacity, 0.0);
    });

    test('replaces non-finite numbers with defaults', () {
      final layer = TextLayer(
        content: 'a',
        pos: const Offset(double.nan, 5),
        lean: double.infinity,
        fontSize: double.nan,
        bendCurvature: double.negativeInfinity,
      ).sanitized();

      expect(layer.pos, const Offset(20, 10));
      expect(layer.lean, 15);
      expect(layer.fontSize, 50);
      expect(layer.bendCurvature, 0.0);
    });

    test('rejects negative sizes and indices', () {
      final layer = TextLayer(
        content: 'a',
        fontSize: -5,
        edgeSize: -2,
        font: -1,
      ).sanitized();

      expect(layer.fontSize, 0);
      expect(layer.edgeSize, 0);
      expect(layer.font, 0);
    });

    test('leaves valid values untouched', () {
      final layer = TextLayer(
        id: 'keep',
        content: 'ok',
        pos: const Offset(1, 2),
        fontSize: 24,
        opacity: 0.75,
        bendCurvature: 0.01,
      );
      final sanitized = layer.sanitized();

      expect(sanitized.id, 'keep');
      expect(sanitized.content, 'ok');
      expect(sanitized.pos, const Offset(1, 2));
      expect(sanitized.fontSize, 24);
      expect(sanitized.opacity, 0.75);
      expect(sanitized.bendCurvature, 0.01);
    });

    test('is applied when parsing a config', () {
      final layer = TextLayer.fromJson({'o': 5.0, 's': -1});

      expect(layer.opacity, 1.0);
      expect(layer.fontSize, 0);
    });
  });
}
