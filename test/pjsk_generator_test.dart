import 'package:flutter_test/flutter_test.dart';
import 'package:pjsk_sticker/sticker.dart';
import 'package:pjsk_sticker/sticker_catalog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PjskGenerator compatibility layer', () {
    test('groups mirror the catalog in order', () {
      expect(PjskGenerator.groups, StickerCatalog.groups);
    });

    test('group colours mirror the catalog', () {
      for (final group in StickerCatalog.groups) {
        expect(
          PjskGenerator.groupColor[group]?.toARGB32(),
          StickerCatalog.groupColors[group]!.toARGB32(),
          reason: group,
        );
      }
    });

    test('group members are display names in catalog order', () {
      for (final group in StickerCatalog.groups) {
        final expected = StickerCatalog.charactersInGroup(group)!
            .map((c) => c.displayName)
            .toList();
        expect(PjskGenerator.groupMembers[group], expected, reason: group);
      }
    });

    test('characterMap maps every display name to its id', () {
      for (final character in StickerCatalog.characters) {
        expect(
          PjskGenerator.characterMap[character.displayName],
          character.id,
          reason: character.id,
        );
      }
      expect(
        PjskGenerator.characterMap.length,
        StickerCatalog.characters.length,
      );
    });

    test('character colours and counts match the catalog', () {
      for (final character in StickerCatalog.characters) {
        expect(
          PjskGenerator.characterColor[character.id]?.toARGB32(),
          character.color.toARGB32(),
          reason: character.id,
        );
        expect(
          PjskGenerator.characterLen[character.id],
          character.stickerCount,
          reason: character.id,
        );
      }
    });

    test('characterList contains every id', () {
      final ids = StickerCatalog.characters.map((c) => c.id).toSet();
      expect(PjskGenerator.characterList.toSet(), ids);
    });

    test('the picker file lists cover every declared sticker', () {
      for (final character in StickerCatalog.characters) {
        final files = PjskGenerator.characterStickers[character.id];
        expect(files, isNotNull, reason: character.id);
        expect(
          files!.length,
          character.stickerCount,
          reason: '${character.id} file list length',
        );
        // Every declared number must appear in the list.
        for (var n = 1; n <= character.stickerCount; n++) {
          expect(
            files,
            contains('${character.id}$n.png'),
            reason: '${character.id}$n.png',
          );
        }
      }
    });

    test('file lists are sorted the way the picker shows them', () {
      for (final entry in PjskGenerator.characterStickers.entries) {
        final sorted = [...entry.value]..sort();
        expect(entry.value, sorted, reason: entry.key);
      }
    });

    test('the total number of selectable stickers is 787', () {
      final total = PjskGenerator.characterStickers.values
          .fold<int>(0, (sum, files) => sum + files.length);
      expect(total, 787);
    });

    test('the exposed maps cannot be mutated by callers', () {
      expect(
        () => PjskGenerator.characterMap['初音ミク'] = 'hacked',
        throwsUnsupportedError,
      );
      expect(() => PjskGenerator.characterLen['miku'] = 0, throwsUnsupportedError);
      expect(
        () => PjskGenerator.characterStickers['miku'] = const [],
        throwsUnsupportedError,
      );
    });

    test('clearing caches is safe to call repeatedly', () {
      PjskGenerator.clearCache();
      PjskGenerator.clearCache();
      // Still usable afterwards.
      expect(PjskGenerator.groups, isNotEmpty);
    });
  });
}
