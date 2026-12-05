import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pjsk_sticker/sticker_image_save_service.dart';

const String _channelName = 'org.parallel_sekai.pjsk_sticker/media_store';

final Uint8List _png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);

/// Stands in for the platform permission prompt.
Future<bool> _granted() async => true;

/// Stands in for a denied permission prompt.
Future<bool> _denied() async => false;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(
      const MethodChannel(_channelName),
      null,
    );
  });

  void mockChannel(Future<Object?> Function(MethodCall call) handler) {
    messenger.setMockMethodCallHandler(
      const MethodChannel(_channelName),
      (call) async => handler(call),
    );
  }

  group('StickerImageSaveService on Android', () {
    const service = StickerImageSaveService(
      forceAndroid: true,
      requestStoragePermission: _granted,
    );

    test('sends the image and reports the returned location', () async {
      MethodCall? received;
      mockChannel((call) async {
        received = call;
        return 'content://media/external/images/media/42';
      });

      final result = await service.savePng(
        pngBytes: _png,
        fileName: 'pjsk_1.png',
      );

      expect(received?.method, 'saveImage');
      expect(received?.arguments['fileName'], 'pjsk_1.png');
      expect(received?.arguments['albumName'], 'PJSK Sticker');
      expect(received?.arguments['bytes'], _png);
      expect(result.status, StickerSaveStatus.saved);
      expect(result.location, 'content://media/external/images/media/42');
    });

    test('treats a null path as unavailable rather than success', () async {
      mockChannel((call) async => null);

      final result = await service.savePng(
        pngBytes: _png,
        fileName: 'pjsk_1.png',
      );

      expect(result.status, StickerSaveStatus.unavailable);
      expect(result.isSaved, isFalse);
    });

    test('maps the cancelled code to a cancelled result', () async {
      mockChannel(
        (call) async =>
            throw PlatformException(code: 'cancelled', message: 'dismissed'),
      );

      final result = await service.savePng(
        pngBytes: _png,
        fileName: 'pjsk_1.png',
      );

      expect(result.status, StickerSaveStatus.cancelled);
    });

    test('surfaces a platform failure as an exception', () async {
      mockChannel(
        (call) async => throw PlatformException(
          code: 'save_failed',
          message: 'No space left on device',
        ),
      );

      expect(
        () => service.savePng(pngBytes: _png, fileName: 'pjsk_1.png'),
        throwsA(
          isA<StickerSaveException>().having(
            (error) => error.message,
            'message',
            'No space left on device',
          ),
        ),
      );
    });

    test('reports unavailable when storage permission is denied', () async {
      // Older Android releases need the legacy write grant; refusing it must
      // not look like a successful save.
      var channelCalled = false;
      mockChannel((call) async {
        channelCalled = true;
        return 'content://media/1';
      });

      const deniedService = StickerImageSaveService(
        forceAndroid: true,
        requestStoragePermission: _denied,
      );
      final result = await deniedService.savePng(
        pngBytes: _png,
        fileName: 'pjsk_1.png',
      );

      expect(result.status, StickerSaveStatus.unavailable);
      expect(channelCalled, isFalse);
    });

    test('reports a missing channel implementation', () async {
      // No handler registered at all.
      expect(
        () => service.savePng(pngBytes: _png, fileName: 'pjsk_1.png'),
        throwsA(isA<StickerSaveException>()),
      );
    });
  });
}
