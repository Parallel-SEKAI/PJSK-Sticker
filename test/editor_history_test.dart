import 'package:flutter_test/flutter_test.dart';
import 'package:pjsk_sticker/editor/editor_history.dart';
import 'package:pjsk_sticker/editor/sticker_draft.dart';
import 'package:pjsk_sticker/sticker.dart';

StickerDraft _draft(String content, {int sticker = 1}) {
  final layer = TextLayer(id: 'layer-1', content: content);
  return StickerDraft(
    character: 'emu',
    selectedGroup: null,
    selectedCharacter: 'emu',
    selectedSticker: sticker,
    customBackgroundPath: null,
    layers: [layer],
    currentLayerId: 'layer-1',
  );
}

void main() {
  group('EditorHistory', () {
    test('starts empty', () {
      final history = EditorHistory()..reset(_draft('a'));

      expect(history.canUndo, isFalse);
      expect(history.canRedo, isFalse);
      expect(history.current?.layers.single.content, 'a');
    });

    test('undo restores the previous draft', () {
      final history = EditorHistory()..reset(_draft('a'));
      history.record(_draft('b'));

      expect(history.canUndo, isTrue);
      final restored = history.undo();

      expect(restored?.layers.single.content, 'a');
      expect(history.canUndo, isFalse);
      expect(history.canRedo, isTrue);
    });

    test('redo restores the undone draft', () {
      final history = EditorHistory()..reset(_draft('a'));
      history.record(_draft('b'));
      history.undo();

      final redone = history.redo();

      expect(redone?.layers.single.content, 'b');
      expect(history.canRedo, isFalse);
      expect(history.canUndo, isTrue);
    });

    test('a new edit clears the redo stack', () {
      final history = EditorHistory()..reset(_draft('a'));
      history.record(_draft('b'));
      history.undo();
      history.record(_draft('c'));

      expect(history.canRedo, isFalse);
      expect(history.current?.layers.single.content, 'c');
    });

    test('an unchanged draft does not create a step', () {
      final history = EditorHistory()..reset(_draft('a'));
      history.record(_draft('a'));

      expect(history.canUndo, isFalse);
    });

    test('coalesces continuous edits sharing a key', () {
      final history = EditorHistory()..reset(_draft('a'));
      history.record(_draft('b'), coalesceKey: 'opacity');
      history.record(_draft('c'), coalesceKey: 'opacity');
      history.record(_draft('d'), coalesceKey: 'opacity');

      expect(history.undoCount, 1);
      expect(history.undo()?.layers.single.content, 'a');
    });

    test('a different coalescing key starts a new step', () {
      final history = EditorHistory()..reset(_draft('a'));
      history.record(_draft('b'), coalesceKey: 'opacity');
      history.record(_draft('c'), coalesceKey: 'fontSize');

      expect(history.undoCount, 2);
      expect(history.undo()?.layers.single.content, 'b');
    });

    test('endCoalescing splits the next edit into its own step', () {
      final history = EditorHistory()..reset(_draft('a'));
      history.record(_draft('b'), coalesceKey: 'opacity');
      history.endCoalescing();
      history.record(_draft('c'), coalesceKey: 'opacity');

      expect(history.undoCount, 2);
      expect(history.undo()?.layers.single.content, 'b');
    });

    test('discrete actions are never coalesced', () {
      final history = EditorHistory()..reset(_draft('a'));
      history.record(_draft('b'));
      history.record(_draft('c'));

      expect(history.undoCount, 2);
    });

    test('drops the oldest step when the limit is reached', () {
      final history = EditorHistory(limit: 3)..reset(_draft('0'));
      for (var i = 1; i <= 5; i++) {
        history.record(_draft('$i'));
      }

      expect(history.undoCount, 3);
      // Only the newest three steps remain undoable.
      expect(history.undo()?.layers.single.content, '4');
      expect(history.undo()?.layers.single.content, '3');
      expect(history.undo()?.layers.single.content, '2');
      expect(history.canUndo, isFalse);
    });

    test('undo and redo are no-ops at the ends', () {
      final history = EditorHistory()..reset(_draft('a'));

      expect(history.undo(), isNull);
      expect(history.redo(), isNull);
    });

    test('undo ends the coalescing run so the next edit is its own step', () {
      final history = EditorHistory()..reset(_draft('a'));
      history.record(_draft('b'), coalesceKey: 'opacity');
      history.record(_draft('c'));

      expect(history.undo()?.layers.single.content, 'b');
      // Editing again with the same key must not merge into the older run: the
      // step must be recorded so undo walks back to b, not straight to a.
      history.record(_draft('d'), coalesceKey: 'opacity');

      expect(history.undoCount, 2);
      expect(history.undo()?.layers.single.content, 'b');
      expect(history.undo()?.layers.single.content, 'a');
      expect(history.canUndo, isFalse);
    });

    test('redo ends the coalescing run as well', () {
      final history = EditorHistory()..reset(_draft('a'));
      history.record(_draft('b'), coalesceKey: 'opacity');
      history.undo();
      history.redo();
      history.record(_draft('c'), coalesceKey: 'opacity');

      expect(history.undoCount, 2);
      expect(history.undo()?.layers.single.content, 'b');
    });

    test('a full undo/redo round trip returns the same content', () {
      final history = EditorHistory()..reset(_draft('a'));
      final states = [_draft('b', sticker: 2), _draft('c', sticker: 3)];

      for (final state in states) {
        history.record(state);
      }
      expect(history.undo()?.layers.single.content, 'b');
      expect(history.undo()?.layers.single.content, 'a');
      expect(history.redo()?.layers.single.content, 'b');
      expect(history.redo()?.layers.single.content, 'c');
      expect(history.current?.selectedSticker, 3);
    });
  });
}
