import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pjsk_sticker/editor/sticker_draft.dart';
import 'package:pjsk_sticker/editor/sticker_render_scheduler.dart';
import 'package:pjsk_sticker/sticker.dart';

StickerDraft _draft({String content = 'a', String? currentLayerId}) {
  final layer = TextLayer(id: 'layer-1', content: content);
  return StickerDraft(
    character: 'emu',
    selectedGroup: 'MORE MORE JUMP!',
    selectedCharacter: 'emu',
    selectedSticker: 12,
    customBackgroundPath: null,
    layers: [layer],
    currentLayerId: currentLayerId ?? layer.id,
  );
}

Uint8List _bytes(int seed) => Uint8List.fromList([seed, seed, seed, seed]);

void main() {
  group('StickerDraft', () {
    test('is immutable against later edits of the source layers', () {
      final layer = TextLayer(id: 'layer-1', content: 'before');
      final draft = StickerDraft(
        character: 'emu',
        selectedGroup: null,
        selectedCharacter: null,
        selectedSticker: 1,
        customBackgroundPath: null,
        layers: [layer],
        currentLayerId: 'layer-1',
      );

      layer.content = 'after';

      expect(draft.layers.single.content, 'before');
      expect(
        () => draft.layers.add(TextLayer(content: 'x')),
        throwsUnsupportedError,
      );
    });

    test('copies layers instead of sharing them', () {
      final layer = TextLayer(id: 'layer-1', content: 'same');
      final draft = StickerDraft(
        character: 'emu',
        selectedGroup: null,
        selectedCharacter: null,
        selectedSticker: 1,
        customBackgroundPath: null,
        layers: [layer],
        currentLayerId: 'layer-1',
      );

      expect(identical(draft.layers.single, layer), isFalse);
      expect(draft.layers.single.content, layer.content);
    });

    test('fingerprint tracks content, not list identity', () {
      final same = _draft(content: 'a');
      final other = _draft(content: 'b');

      expect(same.sameContentAs(_draft(content: 'a')), isTrue);
      expect(same.sameContentAs(other), isFalse);
      expect(same, equals(_draft(content: 'a')));
      expect(same.hashCode, equals(_draft(content: 'a').hashCode));
    });

    test('resolves random and empty characters as unresolved', () {
      final random = StickerDraft(
        character: StickerDraft.randomMarker,
        selectedGroup: null,
        selectedCharacter: null,
        selectedSticker: -1,
        customBackgroundPath: null,
        layers: const [],
        currentLayerId: null,
      );

      expect(random.isRandom, isTrue);
      expect(random.resolvedCharacterId, isNull);
      expect(random.currentLayer, isNull);
    });

    test('falls back to the first layer when the current id is missing', () {
      final first = TextLayer(id: 'first', content: 'one');
      final draft = StickerDraft(
        character: 'emu',
        selectedGroup: null,
        selectedCharacter: null,
        selectedSticker: 1,
        customBackgroundPath: null,
        layers: [first],
        currentLayerId: 'gone',
      );

      expect(draft.currentLayer?.id, 'first');
    });

    test('visibleLayers keeps paint order and drops hidden layers', () {
      final a = TextLayer(id: 'a', content: 'a');
      final b = TextLayer(id: 'b', content: 'b')..visible = false;
      final c = TextLayer(id: 'c', content: 'c');
      final draft = StickerDraft(
        character: 'emu',
        selectedGroup: null,
        selectedCharacter: null,
        selectedSticker: 1,
        customBackgroundPath: null,
        layers: [a, b, c],
        currentLayerId: 'a',
      );

      expect(draft.visibleLayers.map((layer) => layer.id), ['a', 'c']);
    });
  });

  group('StickerRenderScheduler', () {
    test('commits the rendered bytes for the matching draft', () async {
      final scheduler = StickerRenderScheduler(
        render: (draft) async => _bytes(1),
        debounce: Duration.zero,
      );
      addTearDown(scheduler.dispose);

      final draft = _draft();
      final bytes = await scheduler.renderNow(draft);

      expect(bytes, isNotNull);
      expect(scheduler.committedBytes, isNotNull);
      expect(scheduler.isCurrent(draft), isTrue);
    });

    test('a stale render never overwrites a newer preview', () async {
      var calls = 0;
      final scheduler = StickerRenderScheduler(
        render: (draft) async {
          calls++;
          if (calls == 1) {
            // Slow first render: the user keeps typing while it runs.
            await Future<void>.delayed(const Duration(milliseconds: 40));
            return _bytes(1);
          }
          return _bytes(2);
        },
      );
      addTearDown(scheduler.dispose);

      final slow = scheduler.renderNow(_draft(content: 'a'));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final fast = scheduler.renderNow(_draft(content: 'b'));

      expect(await fast, _bytes(2));
      // The outdated render resolves later and must be dropped.
      expect(await slow, isNull);
      expect(scheduler.committedBytes, _bytes(2));
      expect(scheduler.isCurrent(_draft(content: 'b')), isTrue);
    });

    test('export waits for the newest draft instead of reusing stale bytes',
        () async {
      final scheduler = StickerRenderScheduler(
        render: (draft) async {
          await Future<void>.delayed(const Duration(milliseconds: 30));
          return Uint8List.fromList([draft.layers.first.content.length]);
        },
      );
      addTearDown(scheduler.dispose);

      await scheduler.renderNow(_draft(content: 'old'));

      // Edit, then export immediately, without waiting for the debounce.
      final edited = _draft(content: 'much longer text');
      scheduler.markDirty(edited);
      final bytes = await scheduler.bytesFor(edited);

      expect(bytes.single, edited.layers.first.content.length);
      expect(scheduler.isCurrent(edited), isTrue);
    });

    test('export reuses committed bytes when the draft is unchanged', () async {
      var calls = 0;
      final scheduler = StickerRenderScheduler(
        render: (draft) async {
          calls++;
          return _bytes(7);
        },
      );
      addTearDown(scheduler.dispose);

      final draft = _draft();
      await scheduler.renderNow(draft);
      await scheduler.bytesFor(draft);

      expect(calls, 1);
    });

    test('export reports a failure instead of returning stale bytes', () async {
      var calls = 0;
      final scheduler = StickerRenderScheduler(
        render: (draft) async {
          calls++;
          if (calls > 1) throw StateError('boom');
          return _bytes(1);
        },
      );
      addTearDown(scheduler.dispose);

      await scheduler.renderNow(_draft(content: 'first'));

      await expectLater(
        scheduler.bytesFor(_draft(content: 'second')),
        throwsA(isA<StickerRenderException>()),
      );
    });

    test('export times out instead of hanging forever', () async {
      final scheduler = StickerRenderScheduler(
        render: (draft) async {
          await Future<void>.delayed(const Duration(seconds: 30));
          return _bytes(1);
        },
        exportTimeout: const Duration(milliseconds: 20),
      );
      addTearDown(scheduler.dispose);

      await expectLater(
        scheduler.bytesFor(_draft()),
        throwsA(isA<StickerRenderException>()),
      );
    });

    test('dispose drops late results', () async {
      final scheduler = StickerRenderScheduler(
        render: (draft) async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return _bytes(3);
        },
      );

      final pending = scheduler.renderNow(_draft());
      scheduler.dispose();

      expect(await pending, isNull);
      expect(scheduler.committedBytes, isNull);
    });
  });
}
