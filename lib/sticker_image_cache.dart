import 'dart:async';
import 'dart:typed_data';

/// A byte cache with an explicit, testable capacity and load policy.
///
/// The previous implementation evicted *before* awaiting the load, so
/// concurrent misses for the same key each performed their own load and the
/// cache could exceed its stated size. This version deduplicates in-flight
/// loads, evicts after insertion, and refuses to store results that arrive
/// after a clear.
class StickerImageCache {
  StickerImageCache({required this.load, this.capacity = 30})
    : assert(capacity > 0);

  final Future<Uint8List> Function(String key) load;
  final int capacity;

  /// Insertion-ordered, so the first entry is the least recently added.
  final Map<String, Uint8List> _entries = {};
  final Map<String, Future<Uint8List>> _inFlight = {};

  /// Incremented by [clear] so results started before the clear are discarded.
  int _generation = 0;

  int get length => _entries.length;
  bool get isEmpty => _entries.isEmpty;

  bool contains(String key) => _entries.containsKey(key);

  /// Returns the bytes for [key], loading them when absent.
  ///
  /// Concurrent callers for the same key share a single load. Throws whatever
  /// [load] throws, and does not cache failures.
  Future<Uint8List> getBytes(String key) {
    final cached = _entries[key];
    if (cached != null) return Future<Uint8List>.value(cached);

    final pending = _inFlight[key];
    if (pending != null) return pending;

    final int generation = _generation;
    final completer = Completer<Uint8List>();
    // Register before awaiting so concurrent callers see the in-flight load.
    _inFlight[key] = completer.future;

    Future<Uint8List>(() async {
      try {
        final bytes = await load(key);
        // A clear() that happened while this load ran wins: do not resurrect it.
        if (generation == _generation) {
          _store(key, bytes);
        }
        return bytes;
      } finally {
        // Only drop our own entry; a later load may already own the slot.
        if (generation == _generation) _inFlight.remove(key);
      }
    }).then(completer.complete, onError: completer.completeError);

    return completer.future;
  }

  /// Seeds an entry, counting it against the capacity.
  void put(String key, Uint8List bytes) => _store(key, bytes);

  void _store(String key, Uint8List bytes) {
    _entries.remove(key);
    _entries[key] = bytes;
    // Evict after insertion so the cache never exceeds its capacity.
    while (_entries.length > capacity) {
      _entries.remove(_entries.keys.first);
    }
  }

  /// Drops every entry and discards loads that are still running.
  void clear() {
    _generation++;
    _entries.clear();
    _inFlight.clear();
  }
}
