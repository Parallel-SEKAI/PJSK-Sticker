import 'package:flutter_test/flutter_test.dart';
import 'package:pjsk_sticker/sticker.dart';

void main() {
  const fontsA = ['__system__', 'RoundGothic', 'ZinHaku'];
  const fontsB = ['__system__', 'ZinHaku', 'NewFont', 'RoundGothic'];

  group('TextLayer stable font references', () {
    test('toJson carries the font name alongside the index', () {
      final layer = TextLayer(
        content: 'a',
        font: 2,
        fontName: 'RoundGothic',
      );

      final json = layer.toJson();
      expect(json['f'], 2);
      expect(json['fn'], 'RoundGothic');
    });

    test('fromJson restores the stored name', () {
      final layer = TextLayer.fromJson({
        'c': 'a',
        'f': 1,
        'fn': 'RoundGothic',
      });

      expect(layer.fontName, 'RoundGothic');
      expect(layer.font, 1);
    });

    test('the name wins even after the list is reordered', () {
      // RoundGothic moved from index 1 to index 3.
      final layer = TextLayer.fromJson({'c': 'a', 'f': 1, 'fn': 'RoundGothic'});

      expect(layer.resolveFontIndex(fontsB), 3);
    });

    test('deleting an earlier font still resolves the right font', () {
      // Built against a list where a now-deleted font sat in front.
      final layer = TextLayer.fromJson({'c': 'a', 'f': 1, 'fn': 'ZinHaku'});

      // In fontsA, ZinHaku is index 2; a naive index read would pick RoundGothic.
      expect(layer.resolveFontIndex(fontsA), 2);
    });

    test('a named but missing font falls back to the system default', () {
      final layer = TextLayer.fromJson({'c': 'a', 'f': 1, 'fn': 'Uninstalled'});

      // Do not let a stale index silently pick another typeface.
      expect(layer.resolveFontIndex(fontsA), 0);
    });

    test('a legacy index-only config still resolves by position', () {
      final layer = TextLayer.fromJson({'c': 'a', 'f': 1});

      expect(layer.resolveFontIndex(fontsA), 1);
      expect(layer.fontName, isNull);
    });

    test('an out-of-range legacy index is clamped', () {
      final layer = TextLayer.fromJson({'c': 'a', 'f': 99});

      expect(layer.resolveFontIndex(fontsA), fontsA.length - 1);
    });

    test('an empty font list resolves to zero', () {
      final layer = TextLayer.fromJson({'c': 'a', 'f': 2, 'fn': 'RoundGothic'});

      expect(layer.resolveFontIndex(const []), 0);
    });

    test('the font name round-trips through preferences JSON', () {
      final original = TextLayer(
        content: 'a',
        font: 2,
        fontName: 'ZinHaku',
      );

      final restored = TextLayer.fromJson(original.toJson());

      expect(restored.fontName, 'ZinHaku');
      expect(restored.resolveFontIndex(fontsA), 2);
    });

    test('copyWith preserves the font name', () {
      final layer = TextLayer(content: 'a', fontName: 'ZinHaku');

      expect(layer.copyWith(content: 'b').fontName, 'ZinHaku');
      expect(layer.copyWith(fontName: 'RoundGothic').fontName, 'RoundGothic');
    });

    test('sanitized keeps the font name', () {
      final layer = TextLayer(content: 'a', fontName: 'ZinHaku', opacity: 5);

      expect(layer.sanitized().fontName, 'ZinHaku');
    });

    test('duplicating a layer keeps its font identity', () {
      // The duplicate flow constructs a new TextLayer from the original's
      // fields; if it forgets fontName, undoing a font change cannot restore
      // the typeface reliably.
      final original = TextLayer(
        content: 'a',
        font: 2,
        fontName: 'RoundGothic',
      );
      final copy = original.copyWith();

      expect(copy.fontName, 'RoundGothic');
      expect(copy.resolveFontIndex(fontsB), original.resolveFontIndex(fontsB));
    });
  });
}
