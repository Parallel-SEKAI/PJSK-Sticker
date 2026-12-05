import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:pjsk_sticker/editor/sticker_draft.dart';

/// Renders [draft] into PNG bytes. Injected so tests can control timing.
typedef StickerRenderer = Future<Uint8List> Function(StickerDraft draft);

/// Raised when the editor cannot produce bytes for the request the user made.
class StickerRenderException implements Exception {
  const StickerRenderException(this.message);

  final String message;

  @override
  String toString() => 'StickerRenderException: $message';
}

/// Decides *when* to render and *which* result is allowed to win.
///
/// Editing is cheap and frequent; rendering is expensive. The scheduler keeps a
/// generation counter so that a slow render started before the latest edit can
/// never overwrite the newer preview, and it lets export wait for bytes that
/// match the current draft.
class StickerRenderScheduler {
  StickerRenderScheduler({
    required StickerRenderer render,
    Duration debounce = const Duration(milliseconds: 300),
    Duration exportTimeout = const Duration(seconds: 15),
    this.onCommitted,
    // A private field cannot be a named parameter, so it is assigned here.
  }) : _render = render, // ignore: prefer_initializing_formals
       _debounce = debounce, // ignore: prefer_initializing_formals
       _exportTimeout = exportTimeout; // ignore: prefer_initializing_formals


  final StickerRenderer _render;
  final Duration _debounce;
  final Duration _exportTimeout;

  /// Called after a render result becomes the current preview. The editor uses
  /// this to `setState`.
  final void Function(StickerDraft draft, Uint8List bytes)? onCommitted;

  Timer? _timer;
  StickerDraft? _pendingDraft;
  int _generation = 0;
  int _inFlight = 0;
  bool _disposed = false;

  StickerDraft? _committedDraft;
  Uint8List? _committedBytes;
  Object? _lastError;

  /// The draft the current preview bytes were rendered from.
  StickerDraft? get committedDraft => _committedDraft;

  /// The preview bytes, or `null` before the first successful render.
  Uint8List? get committedBytes => _committedBytes;

  /// Whether an edit is waiting for its render.
  bool get hasPendingWork => _timer != null || _inFlight > 0;

  /// The error from the most recent failed render, if any.
  Object? get lastError => _lastError;

  /// The current generation; increments on every edit.
  int get generation => _generation;

  /// Whether the preview already matches [draft].
  bool isCurrent(StickerDraft draft) =>
      _committedBytes != null && draft.sameContentAs(_committedDraft);

  /// Records an edit and schedules a debounced render.
  ///
  /// The generation counter increments immediately, so any render already in
  /// flight becomes stale the moment the user touches something.
  void markDirty(StickerDraft draft) {
    if (_disposed) return;
    _generation++;
    _pendingDraft = draft;
    _timer?.cancel();
    _timer = Timer(_debounce, () {
      _timer = null;
      final pending = _pendingDraft;
      _pendingDraft = null;
      if (pending == null || _disposed) return;
      unawaited(_renderAndMaybeCommit(pending));
    });
  }

  /// Renders [draft] immediately, cancelling any pending debounce.
  ///
  /// An explicit request supersedes everything before it, so any render still
  /// in flight becomes stale.
  Future<Uint8List?> renderNow(StickerDraft draft) {
    if (_disposed) return Future<Uint8List?>.value(null);
    _timer?.cancel();
    _timer = null;
    _pendingDraft = null;
    _generation++;
    return _renderAndMaybeCommit(draft);
  }

  /// Returns bytes that match [draft], rendering first when necessary.
  ///
  /// Used by export so the saved image always reflects what the user sees.
  /// Throws [StickerRenderException] when rendering fails or exceeds
  /// [exportTimeout].
  Future<Uint8List> bytesFor(StickerDraft draft) async {
    if (_disposed) {
      throw const StickerRenderException('The editor is closed.');
    }
    final committed = _committedBytes;
    if (committed != null && draft.sameContentAs(_committedDraft)) {
      return committed;
    }

    final rendered = renderNow(draft);
    try {
      final bytes = await rendered.timeout(_exportTimeout);
      if (bytes != null) return bytes;
    } on TimeoutException {
      throw const StickerRenderException('Rendering took too long.');
    }
    throw StickerRenderException(
      _lastError?.toString() ?? 'Rendering failed.',
    );
  }

  /// Stops timers and ignores late results. Call from `State.dispose`.
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    _pendingDraft = null;
  }

  Future<Uint8List?> _renderAndMaybeCommit(StickerDraft draft) async {
    // Capture the generation *before* awaiting: a later edit bumps it and this
    // result is then dropped instead of flashing back an outdated preview.
    final int generation = _generation;
    _inFlight++;
    try {
      final bytes = await _render(draft);
      if (_disposed || generation != _generation) return null;
      _lastError = null;
      _committedDraft = draft;
      _committedBytes = bytes;
      onCommitted?.call(draft, bytes);
      return bytes;
    } catch (error, stackTrace) {
      if (!_disposed) {
        _lastError = error;
        if (kDebugMode) {
          debugPrint('Sticker render failed: $error');
          debugPrintStack(stackTrace: stackTrace);
        }
      }
      return null;
    } finally {
      _inFlight--;
    }
  }
}
