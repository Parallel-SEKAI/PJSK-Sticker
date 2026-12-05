import 'package:flutter/foundation.dart';
import 'package:pjsk_sticker/editor/sticker_draft.dart';

/// One undoable step in the document history.
@immutable
class EditorHistoryEntry {
  const EditorHistoryEntry({required this.draft, required this.coalesceKey});

  final StickerDraft draft;

  /// Consecutive edits sharing a non-null key collapse into a single undo step.
  ///
  /// A slider drag emits dozens of values; the user thinks of it as one action.
  /// Discrete actions pass `null` so each one is separately undoable.
  final String? coalesceKey;
}

/// A bounded, session-scoped undo/redo stack over [StickerDraft] snapshots.
///
/// Bounded on purpose: an unbounded stack would keep every intermediate layer
/// copy alive for the lifetime of the editor. The oldest step is dropped when
/// [limit] is exceeded.
class EditorHistory {
  EditorHistory({this.limit = 50}) : assert(limit > 0);

  final int limit;

  final List<EditorHistoryEntry> _undo = [];
  final List<EditorHistoryEntry> _redo = [];

  /// The draft the editor currently shows.
  StickerDraft? _current;

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  int get undoCount => _undo.length;
  int get redoCount => _redo.length;

  StickerDraft? get current => _current;

  /// The coalescing run currently accepting further edits, or `null`.
  ///
  /// Tracked separately from the stored entries: after an undo or redo the top
  /// entry can still carry a key from an earlier run, and matching against it
  /// would merge unrelated edits into a step the user has already left.
  String? _activeCoalesceKey;

  /// Records [draft] as the new current state after a committed edit.
  ///
  /// Pass [coalesceKey] for continuous edits so repeated changes with the same
  /// key replace the previous step instead of stacking up.
  void record(StickerDraft draft, {String? coalesceKey}) {
    final previous = _current;
    // Nothing actually changed: do not burn an undo step.
    if (previous != null && previous.sameContentAs(draft)) return;

    if (previous != null) {
      final shouldCoalesce =
          coalesceKey != null &&
          _activeCoalesceKey == coalesceKey &&
          _undo.isNotEmpty;
      if (!shouldCoalesce) {
        _undo.add(
          EditorHistoryEntry(draft: previous, coalesceKey: coalesceKey),
        );
        if (_undo.length > limit) _undo.removeAt(0);
      }
    }

    _activeCoalesceKey = coalesceKey;
    _current = draft;
    _redo.clear();
  }

  /// Seeds the history with the loaded document, without making it undoable.
  void reset(StickerDraft draft) {
    _undo.clear();
    _redo.clear();
    _activeCoalesceKey = null;
    _current = draft;
  }

  /// Steps back one action. Returns the draft to display, or `null` at the end.
  StickerDraft? undo() {
    if (_undo.isEmpty) return null;
    final entry = _undo.removeLast();
    final currentDraft = _current;
    if (currentDraft != null) {
      _redo.add(EditorHistoryEntry(draft: currentDraft, coalesceKey: null));
      if (_redo.length > limit) _redo.removeAt(0);
    }
    // Leaving the run: further edits must start their own step.
    _activeCoalesceKey = null;
    _current = entry.draft;
    return entry.draft;
  }

  /// Steps forward one action. Returns the draft to display, or `null`.
  StickerDraft? redo() {
    if (_redo.isEmpty) return null;
    final entry = _redo.removeLast();
    final currentDraft = _current;
    if (currentDraft != null) {
      _undo.add(EditorHistoryEntry(draft: currentDraft, coalesceKey: null));
      if (_undo.length > limit) _undo.removeAt(0);
    }
    // Leaving the run: further edits must start their own step.
    _activeCoalesceKey = null;
    _current = entry.draft;
    return entry.draft;
  }

  /// Ends the current coalescing run, so the next edit starts a new step.
  ///
  /// Call when a continuous gesture finishes (slider release, field blur).
  void endCoalescing() {
    _activeCoalesceKey = null;
  }
}
