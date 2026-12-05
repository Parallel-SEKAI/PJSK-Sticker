import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pjsk_sticker/sticker_image_cache.dart';

Uint8List _bytes(int seed) => Uint8List.fromList([seed]);

void main() {
  group('StickerImageCache', () {
    test('loads a key once and serves later reads from memory', () async {
      var loads = 0;
      final cache = StickerImageCache(
        load: (key) async {
          loads++;
          return _bytes(1);
        },
      );

      await cache.getBytes('a');
      await cache.getBytes('a');

      expect(loads, 1);
      expect(cache.contains('a'), isTrue);
    });

    test('concurrent misses for one key share a single load', () async {
      var loads = 0;
      final completer = Completer<void>();
      final cache = StickerImageCache(
        load: (key) async {
          loads++;
          await completer.future;
          return _bytes(2);
        },
      );

      final first = cache.getBytes('a');
      final second = cache.getBytes('a');
      completer.complete();

      expect(await first, await second);
      expect(loads, 1);
    });

    test('never exceeds its capacity under concurrent inserts', () async {
      final cache = StickerImageCache(
        load: (key) async => _bytes(key.hashCode & 0xFF),
        capacity: 3,
      );

      await Future.wait([for (var i = 0; i < 10; i++) cache.getBytes('k$i')]);

      expect(cache.length, lessThanOrEqualTo(3));
    });

    test('evicts the oldest entry first', () async {
      final cache = StickerImageCache(
        load: (key) async => _bytes(0),
        capacity: 2,
      );

      await cache.getBytes('a');
      await cache.getBytes('b');
      await cache.getBytes('c');

      expect(cache.contains('a'), isFalse);
      expect(cache.contains('b'), isTrue);
      expect(cache.contains('c'), isTrue);
    });

    test('a load that finishes after clear does not repopulate', () async {
      final completer = Completer<void>();
      final cache = StickerImageCache(
        load: (key) async {
          await completer.future;
          return _bytes(3);
        },
      );

      final pending = cache.getBytes('a');
      cache.clear();
      completer.complete();
      await pending;

      expect(cache.isEmpty, isTrue);
    });

    test('does not cache a failed load', () async {
      var attempts = 0;
      final cache = StickerImageCache(
        load: (key) async {
          attempts++;
          if (attempts == 1) throw StateError('boom');
          return _bytes(4);
        },
      );

      await expectLater(cache.getBytes('a'), throwsA(isA<StateError>()));
      expect(cache.contains('a'), isFalse);
      expect(await cache.getBytes('a'), _bytes(4));
      expect(attempts, 2);
    });

    test('re-reading a key moves it to the most recent position', () async {
      final cache = StickerImageCache(
        load: (key) async => _bytes(0),
        capacity: 2,
      );

      cache.put('a', _bytes(1));
      cache.put('b', _bytes(2));
      // Re-inserting "a" makes "b" the oldest.
      cache.put('a', _bytes(3));
      cache.put('c', _bytes(4));

      expect(cache.contains('b'), isFalse);
      expect(cache.contains('a'), isTrue);
      expect(cache.contains('c'), isTrue);
    });
  });
}
