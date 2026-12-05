import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pjsk_sticker/sticker_catalog.dart';

void main() {
  group('StickerCatalog metadata', () {
    test('describes 26 characters across 6 groups', () {
      expect(StickerCatalog.characters.length, 26);
      expect(StickerCatalog.groups.length, 6);
    });

    test('every character belongs to exactly one group', () {
      var counted = 0;
      for (final group in StickerCatalog.groups) {
        final members = StickerCatalog.charactersInGroup(group);
        expect(members, isNotNull, reason: group);
        counted += members!.length;
      }
      expect(counted, StickerCatalog.characters.length);
    });

    test('character ids are unique and lowercase', () {
      final ids = StickerCatalog.characters.map((c) => c.id).toList();
      expect(ids.toSet().length, ids.length);
      for (final id in ids) {
        expect(id, matches(RegExp(r'^[a-z]+$')), reason: id);
      }
    });

    test('display names are unique and non-empty', () {
      final names = StickerCatalog.characters.map((c) => c.displayName).toList();
      expect(names.toSet().length, names.length);
      for (final name in names) {
        expect(name.trim(), isNotEmpty);
      }
    });

    test('every group has a distinct colour', () {
      final colours = StickerCatalog.groups
          .map((g) => StickerCatalog.groupColors[g]!.toARGB32())
          .toList();
      expect(colours.toSet().length, colours.length);
    });

    test('characters are ordered by id', () {
      final ids = StickerCatalog.characters.map((c) => c.id).toList();
      final sorted = [...ids]..sort();
      expect(ids, sorted);
    });

    test('the default sticker is Miku number 1', () {
      expect(StickerCatalog.defaultSticker.character.id, 'miku');
      expect(StickerCatalog.defaultSticker.number, 1);
    });

    test('every character has at least one sticker', () {
      for (final character in StickerCatalog.characters) {
        expect(character.stickerCount, greaterThan(0), reason: character.id);
        expect(character.firstSticker.number, 1);
      }
    });
  });

  group('StickerAsset paths', () {
    test('file name and asset path follow the bundled layout', () {
      final asset = StickerCatalog.character('emu')!.sticker(3)!;

      expect(asset.fileName, 'emu3.png');
      expect(asset.assetPath, 'assets/characters/emu/emu3.png');
      expect(asset.color, StickerCatalog.character('emu')!.color);
    });

    test('out-of-range sticker numbers resolve to nothing', () {
      final character = StickerCatalog.character('emu')!;

      expect(character.sticker(0), isNull);
      expect(character.sticker(-1), isNull);
      expect(character.sticker(character.stickerCount + 1), isNull);
      expect(character.sticker(1), isNotNull);
      expect(character.sticker(character.stickerCount), isNotNull);
    });
  });

  group('StickerCatalog lookup', () {
    test('resolves by internal id and by display name', () {
      expect(StickerCatalog.character('emu')?.id, 'emu');
      expect(StickerCatalog.character('鳳えむ')?.id, 'emu');
    });

    test('returns null for a key it does not know', () {
      expect(StickerCatalog.character('nobody'), isNull);
      expect(StickerCatalog.charactersInGroup('no-such-group'), isNull);
    });
  });

  group('resolveLegacy', () {
    test('splits a combined character and number', () {
      final asset = StickerCatalog.resolveLegacy('emu12');

      expect(asset.character.id, 'emu');
      expect(asset.number, 12);
    });

    test('defaults the number to 1 when it is absent', () {
      expect(StickerCatalog.resolveLegacy('emu').number, 1);
    });

    test('falls back to the default character for an unknown id', () {
      final asset = StickerCatalog.resolveLegacy('notac 5');

      expect(asset.character.id, 'miku');
    });

    test('clamps an out-of-range number to the first sticker', () {
      expect(StickerCatalog.resolveLegacy('emu9999').number, 1);
    });
  });

  group('randomSticker', () {
    test('stays within a character scope', () {
      final random = Random(5);
      for (var i = 0; i < 50; i++) {
        final asset = StickerCatalog.randomSticker(random, scope: 'emu');
        expect(asset.character.id, 'emu');
        expect(asset.number, inInclusiveRange(1, asset.character.stickerCount));
      }
    });

    test('stays within a group scope', () {
      const group = 'Leo/need';
      final members = StickerCatalog.charactersInGroup(group)!
          .map((c) => c.id)
          .toSet();
      final random = Random(9);

      for (var i = 0; i < 50; i++) {
        final asset = StickerCatalog.randomSticker(random, scope: group);
        expect(members, contains(asset.character.id));
      }
    });

    test('covers every character of a group across enough draws', () {
      const group = 'Leo/need';
      final seen = <String>{};
      final random = Random(3);

      for (var i = 0; i < 400; i++) {
        seen.add(StickerCatalog.randomSticker(random, scope: group).character.id);
      }

      expect(seen, hasLength(StickerCatalog.charactersInGroup(group)!.length));
    });

    test('reaches every character in the whole catalog', () {
      final seen = <String>{};
      final random = Random(11);
      for (var i = 0; i < 4000; i++) {
        seen.add(StickerCatalog.randomSticker(random).character.id);
      }

      expect(seen.length, StickerCatalog.characters.length);
    });

    test('is deterministic for a fixed seed', () {
      final a = StickerCatalog.randomSticker(Random(42), scope: 'emu');
      final b = StickerCatalog.randomSticker(Random(42), scope: 'emu');

      expect(a.character.id, b.character.id);
      expect(a.number, b.number);
    });

    test('rejects an unknown scope', () {
      expect(
        () => StickerCatalog.randomSticker(Random(1), scope: 'nope'),
        throwsArgumentError,
      );
    });
  });

  group('bundled assets', () {
    test('every declared sticker exists on disk', () {
      final missing = <String>[];
      for (final character in StickerCatalog.characters) {
        for (var n = 1; n <= character.stickerCount; n++) {
          final path = character.sticker(n)!.assetPath;
          if (!File(path).existsSync()) missing.add(path);
        }
      }

      expect(missing, isEmpty, reason: 'missing: ${missing.take(5).toList()}');
    });

    test('declared sticker count matches the files present', () {
      for (final character in StickerCatalog.characters) {
        final dir = Directory('assets/characters/${character.id}');
        expect(dir.existsSync(), isTrue, reason: character.id);
        final pngs = dir
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.png'))
            .length;
        expect(
          pngs,
          character.stickerCount,
          reason: '${character.id} declares ${character.stickerCount}',
        );
      }
    });
  });
}
