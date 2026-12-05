import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pjsk_sticker/editor/sticker_selection.dart';
import 'package:pjsk_sticker/sticker_catalog.dart';

void main() {
  group('StickerSelectionResolver', () {
    test('resolves an explicit sticker to its legacy selector', () {
      final resolver = StickerSelectionResolver(random: Random(1));
      final selection = resolver.asset('emu', 3);

      expect(selection.asset.character.id, 'emu');
      expect(selection.asset.number, 3);
      expect(selection.legacySelector, 'emu3');
    });

    test('falls back to the first sticker for an unknown number', () {
      final resolver = StickerSelectionResolver(random: Random(1));
      final selection = resolver.asset('emu', 9999);

      expect(selection.asset.number, 1);
    });

    test('falls back to the default sticker for an unknown character', () {
      final resolver = StickerSelectionResolver(random: Random(1));
      final selection = resolver.asset('not-a-character', 3);

      expect(selection.asset.character.id, StickerCatalog.defaultSticker.character.id);
      expect(selection.asset.number, StickerCatalog.defaultSticker.number);
    });

    test('a global random pick is always a real character asset', () {
      final resolver = StickerSelectionResolver(random: Random(7));
      final selection = resolver.random();

      expect(selection.scope, isNull);
      expect(selection.asset.character.id, isNotEmpty);
      expect(selection.asset.number, greaterThanOrEqualTo(1));
      expect(selection.asset.number, lessThanOrEqualTo(selection.asset.character.stickerCount));
      expect(selection.legacySelector, '${selection.asset.character.id}${selection.asset.number}');
    });

    test('a character-scoped random pick stays inside that character', () {
      final resolver = StickerSelectionResolver(random: Random(3));
      for (var i = 0; i < 20; i++) {
        final selection = resolver.random(scope: 'emu');
        expect(selection.asset.character.id, 'emu');
      }
    });

    test('a group-scoped random pick stays inside the group', () {
      const group = 'Leo/need';
      final members = StickerCatalog.charactersInGroup(group)!
          .map((character) => character.id)
          .toSet();
      final resolver = StickerSelectionResolver(random: Random(11));

      for (var i = 0; i < 20; i++) {
        final selection = resolver.random(scope: group);
        expect(members, contains(selection.asset.character.id));
      }
    });

    test('an unknown scope is rejected rather than silently accepted', () {
      final resolver = StickerSelectionResolver(random: Random(1));

      expect(() => resolver.random(scope: 'nope'), throwsArgumentError);
    });

    test('the same seeded resolver is deterministic', () {
      final first = StickerSelectionResolver(random: Random(42)).random();
      final second = StickerSelectionResolver(random: Random(42)).random();

      expect(first.legacySelector, second.legacySelector);
    });
  });
}
