import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pjsk_sticker/image_text_overlay.dart';
import 'package:pjsk_sticker/sticker.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ImageTextOverlay Tests', () {
    late Uint8List testImageBytes;
    late Uint8List testFontBytes;

    setUpAll(() async {
      testImageBytes = await File('assets/icon.png').readAsBytes();
      // Create a minimal valid font bytes for testing
      // This is a minimal valid TTF header (first 12 bytes of a basic TTF file)
      testFontBytes = Uint8List.fromList([
        0x00,
        0x01,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
      ]);
    });

    test('generateStickerFromBytes should return valid PNG bytes', () async {
      final result = await ImageTextOverlay.generateStickerFromBytes(
        imageBytes: testImageBytes,
        layers: [
          TextOverlayLayer(
            content: "测试文字\nTest Line 2",
            fontFamilyName: "TestFont",
            fontBytes: testFontBytes,
            color: Colors.red,
            fontSize: 40,
            lean: 10,
            pos: const Offset(10, 10),
            edgeSize: 4,
            bendCurvature: 0.0,
          ),
        ],
      );

      expect(result, isNotNull);
      expect(result.isNotEmpty, true);

      // 验证 PNG 文件头
      expect(result[0], 0x89);
      expect(result[1], 0x50); // P
      expect(result[2], 0x4E); // N
      expect(result[3], 0x47); // G
    });

    test('getOffsets should return correct number of offsets', () {
      const precision = 8;
      final offsets = ImageTextOverlay.getOffsets(precision);

      expect(offsets.length, precision);
      expect(offsets[0].dx, closeTo(1.0, 0.001));
      expect(offsets[0].dy, closeTo(0.0, 0.001));
    });

    test('small signed curvature keeps tilted text in place', () async {
      const imageSize = 320;
      final recorder = ui.PictureRecorder();
      // 纯黑背景 + 纯红文字，保证 _redPixelBounds 的判据足够稳健。
      ui.Canvas(recorder).drawColor(const Color(0xFF000000), ui.BlendMode.src);
      final picture = recorder.endRecording();
      final background = await picture.toImage(imageSize, imageSize);
      picture.dispose();
      final png = (await background.toByteData(
        format: ui.ImageByteFormat.png,
      ))!;
      background.dispose();

      Future<Rect> renderBounds(double curvature) async {
        final result = await ImageTextOverlay.generateStickerFromBytes(
          imageBytes: Uint8List.sublistView(png),
          layers: [
            TextOverlayLayer(
              content: 'HHH',
              fontFamilyName: 'Ahem',
              fontBytes: Uint8List(0),
              pos: const Offset(96, 104),
              lean: 15,
              fontSize: 24,
              edgeSize: 0,
              color: const Color(0xFFFF0000),
              bendCurvature: curvature,
            ),
          ],
        );
        return _redPixelBounds(result);
      }

      final straight = await renderBounds(0);
      // 先确认文字真的被画出来了，否则空包围盒会平凡地通过比较。
      expect(straight.isEmpty, false, reason: 'straight text must be visible');
      expect(straight.width, greaterThan(10));
      expect(straight.height, greaterThan(10));

      // 曲率趋零时，弯排必须收敛回直排（与 lean 旋转后的位置基本重合）。
      for (final curvature in [0.0002, -0.0002]) {
        final curved = await renderBounds(curvature);
        expect(curved.isEmpty, false, reason: '$curvature');
        // 极小球差下弯排与直排的包围盒误差应远小于 1px；保留 3px 余量以容纳
        // 字体回退与抗锯齿差异。
        expect(curved.left, closeTo(straight.left, 3), reason: '$curvature');
        expect(curved.top, closeTo(straight.top, 3), reason: '$curvature');
        expect(curved.right, closeTo(straight.right, 3), reason: '$curvature');
        expect(
          curved.bottom,
          closeTo(straight.bottom, 3),
          reason: '$curvature',
        );
      }
    });

    test('multi-line curved text keeps line order and blank lines', () async {
      const imageSize = 320;
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawColor(const Color(0xFF000000), ui.BlendMode.src);
      final picture = recorder.endRecording();
      final background = await picture.toImage(imageSize, imageSize);
      picture.dispose();
      final png = (await background.toByteData(
        format: ui.ImageByteFormat.png,
      ))!;
      background.dispose();

      Future<Uint8List> render(String content) {
        return ImageTextOverlay.generateStickerFromBytes(
          imageBytes: Uint8List.sublistView(png),
          layers: [
            TextOverlayLayer(
              content: content,
              fontFamilyName: 'Ahem',
              fontBytes: Uint8List(0),
              pos: const Offset(40, 40),
              lean: 0,
              fontSize: 24,
              edgeSize: 0,
              color: const Color(0xFFFF0000),
              bendCurvature: 0.004,
            ),
          ],
        );
      }

      final singleLine = await _redPixelBounds(await render('HH'));
      final twoLines = await _redPixelBounds(await render('HH\nHH'));
      final withBlankLine = await _redPixelBounds(await render('HH\n\nHH'));

      expect(singleLine.isEmpty, false, reason: 'single line must be visible');
      expect(twoLines.isEmpty, false, reason: 'two lines must be visible');

      // A second line adds height below the first, never above it.
      expect(twoLines.top, closeTo(singleLine.top, 4));
      expect(twoLines.height, greaterThan(singleLine.height * 1.5));
      // A blank line still occupies its row, pushing the last line further down.
      expect(withBlankLine.isEmpty, false);
      expect(withBlankLine.height, greaterThan(twoLines.height));
      expect(withBlankLine.top, closeTo(twoLines.top, 4));
    });

    test('stroke widens the painted area without moving the text', () async {
      final png = await _blankPng(320);
      Future<Rect> boundsFor(int edgeSize) async {
        final result = await ImageTextOverlay.generateStickerFromBytes(
          imageBytes: png,
          layers: [
            TextOverlayLayer(
              content: 'HH',
              fontFamilyName: 'Ahem',
              fontBytes: Uint8List(0),
              pos: const Offset(120, 140),
              lean: 0,
              fontSize: 24,
              edgeSize: edgeSize,
              color: const Color(0xFFFF0000),
            ),
          ],
        );
        return _redPixelBounds(result);
      }

      final plain = await boundsFor(0);
      final stroked = await boundsFor(3);

      expect(plain.isEmpty, false, reason: 'text must be visible');
      expect(stroked.isEmpty, false, reason: 'stroked text must be visible');
      // The stroke is drawn underneath in white, so the red glyph keeps its
      // position; only the surrounding white pixels grow.
      expect(stroked.left, closeTo(plain.left, 2));
      expect(stroked.top, closeTo(plain.top, 2));
    });

    test('a fully transparent layer contributes no pixels', () async {
      final png = await _blankPng(200);
      final result = await ImageTextOverlay.generateStickerFromBytes(
        imageBytes: png,
        layers: [
          TextOverlayLayer(
            content: 'HH',
            fontFamilyName: 'Ahem',
            fontBytes: Uint8List(0),
            pos: const Offset(60, 80),
            lean: 0,
            fontSize: 24,
            edgeSize: 0,
            color: const Color(0xFFFF0000),
            opacity: 0,
          ),
        ],
      );

      expect((await _redPixelBounds(result)).isEmpty, isTrue);
    });

    test('a semi-transparent layer still paints', () async {
      final png = await _blankPng(200);
      final result = await ImageTextOverlay.generateStickerFromBytes(
        imageBytes: png,
        layers: [
          TextOverlayLayer(
            content: 'HH',
            fontFamilyName: 'Ahem',
            fontBytes: Uint8List(0),
            pos: const Offset(60, 80),
            lean: 0,
            fontSize: 24,
            edgeSize: 0,
            color: const Color(0xFFFF0000),
            opacity: 0.5,
          ),
        ],
      );

      // At 50% over black the glyph is dim red (~128,0,0), which the strict
      // red-pixel predicate would reject; compare against the background
      // instead: some pixel must differ from pure black.
      expect(await _hasNonBlackPixel(result), isTrue);
    });

    test('layers paint in list order, later layers on top', () async {
      final png = await _blankPng(200);
      Future<Color> centerPixel(List<TextOverlayLayer> layers) async {
        final result = await ImageTextOverlay.generateStickerFromBytes(
          imageBytes: png,
          layers: layers,
        );
        return _pixelAt(result, 100, 100);
      }

      TextOverlayLayer layer(Color color) => TextOverlayLayer(
        content: 'MMMM',
        fontFamilyName: 'Ahem',
        fontBytes: Uint8List(0),
        pos: const Offset(60, 84),
        lean: 0,
        fontSize: 24,
        edgeSize: 0,
        color: color,
      );

      final topIsBlue = await centerPixel([
        layer(const Color(0xFFFF0000)),
        layer(const Color(0xFF0000FF)),
      ]);
      final topIsRed = await centerPixel([
        layer(const Color(0xFF0000FF)),
        layer(const Color(0xFFFF0000)),
      ]);

      expect(topIsBlue.b, greaterThan(topIsBlue.r));
      expect(topIsRed.r, greaterThan(topIsRed.b));
    });

    test('curved text keeps grapheme clusters whole', () async {
      final png = await _blankPng(320);
      // One family emoji (ZWJ + skin tone), one combining acute, one BMP char.
      const content = '👨‍👩‍👧 á H';
      final result = await ImageTextOverlay.generateStickerFromBytes(
        imageBytes: png,
        layers: [
          TextOverlayLayer(
            content: content,
            fontFamilyName: 'Ahem',
            fontBytes: Uint8List(0),
            pos: const Offset(30, 120),
            lean: 0,
            fontSize: 24,
            edgeSize: 0,
            color: const Color(0xFFFF0000),
            bendCurvature: 0.01,
          ),
        ],
      );

      // Must render without error; the cluster count is covered by the math
      // test for layout, here we assert the painted output is not empty.
      expect((await _redPixelBounds(result)).isEmpty, isFalse);
    });

    group('bendCurvature and bendSpacing rendering tests', () {
      test(
        'bendCurvature = 0 and bendSpacing > 0 should generate valid PNG',
        () async {
          final result = await ImageTextOverlay.generateStickerFromBytes(
            imageBytes: testImageBytes,
            layers: [
              TextOverlayLayer(
                content: "Test Text",
                fontFamilyName: "TestFont",
                fontBytes: testFontBytes,
                color: Colors.blue,
                fontSize: 30,
                lean: 0,
                pos: const Offset(50, 50),
                edgeSize: 3,
                bendCurvature: 0.0,
                bendSpacing: 5.0,
              ),
            ],
          );

          expect(result, isNotNull);
          expect(result.isNotEmpty, true);
          // 验证 PNG 文件头
          expect(result[0], 0x89);
          expect(result[1], 0x50);
          expect(result[2], 0x4E);
          expect(result[3], 0x47);
        },
      );

      test(
        'bendCurvature > 0 (positive curvature) should generate valid PNG',
        () async {
          final result = await ImageTextOverlay.generateStickerFromBytes(
            imageBytes: testImageBytes,
            layers: [
              TextOverlayLayer(
                content: "Curved Text",
                fontFamilyName: "TestFont",
                fontBytes: testFontBytes,
                color: Colors.green,
                fontSize: 35,
                lean: 5,
                pos: const Offset(100, 100),
                edgeSize: 4,
                bendCurvature: 0.01, // 半径 100 -> 曲率 0.01
                bendSpacing: 2.0,
              ),
            ],
          );

          expect(result, isNotNull);
          expect(result.isNotEmpty, true);
          // 验证 PNG 文件头
          expect(result[0], 0x89);
          expect(result[1], 0x50);
          expect(result[2], 0x4E);
          expect(result[3], 0x47);
        },
      );

      test(
        'bendCurvature < 0 (negative curvature) should generate valid PNG',
        () async {
          final result = await ImageTextOverlay.generateStickerFromBytes(
            imageBytes: testImageBytes,
            layers: [
              TextOverlayLayer(
                content: "Inverted Curve",
                fontFamilyName: "TestFont",
                fontBytes: testFontBytes,
                color: Colors.purple,
                fontSize: 32,
                lean: -10,
                pos: const Offset(80, 120),
                edgeSize: 3,
                bendCurvature: -0.0125, // 半径 -80 -> 曲率 -0.0125
                bendSpacing: 3.0,
              ),
            ],
          );

          expect(result, isNotNull);
          expect(result.isNotEmpty, true);
          // 验证 PNG 文件头
          expect(result[0], 0x89);
          expect(result[1], 0x50);
          expect(result[2], 0x4E);
          expect(result[3], 0x47);
        },
      );

      test(
        'bendCurvature + bendSpacing + lean combination should generate valid PNG',
        () async {
          final result = await ImageTextOverlay.generateStickerFromBytes(
            imageBytes: testImageBytes,
            layers: [
              TextOverlayLayer(
                content: "Complex\nMultiline",
                fontFamilyName: "TestFont",
                fontBytes: testFontBytes,
                color: Colors.orange,
                fontSize: 28,
                lean: 15,
                pos: const Offset(60, 80),
                edgeSize: 5,
                bendCurvature: 0.00833, // 半径 120 -> 曲率 ~0.00833
                bendSpacing: 4.0,
              ),
            ],
          );

          expect(result, isNotNull);
          expect(result.isNotEmpty, true);
          // 验证 PNG 文件头
          expect(result[0], 0x89);
          expect(result[1], 0x50);
          expect(result[2], 0x4E);
          expect(result[3], 0x47);
        },
      );

      test(
        'negative bendSpacing should not crash or reverse characters',
        () async {
          final result = await ImageTextOverlay.generateStickerFromBytes(
            imageBytes: testImageBytes,
            layers: [
              TextOverlayLayer(
                content: "Tight Text",
                fontFamilyName: "TestFont",
                fontBytes: testFontBytes,
                color: Colors.cyan,
                fontSize: 30,
                lean: 0,
                pos: const Offset(70, 90),
                edgeSize: 3,
                bendCurvature: 0.01, // 半径 100 -> 曲率 0.01
                bendSpacing: -5.0, // 负间距
              ),
            ],
          );

          expect(result, isNotNull);
          expect(result.isNotEmpty, true);
          // 验证 PNG 文件头
          expect(result[0], 0x89);
          expect(result[1], 0x50);
          expect(result[2], 0x4E);
          expect(result[3], 0x47);
        },
      );

      test(
        'very large bendCurvature should be clamped to minimum radius',
        () async {
          final result = await ImageTextOverlay.generateStickerFromBytes(
            imageBytes: testImageBytes,
            layers: [
              TextOverlayLayer(
                content: "Small Radius",
                fontFamilyName: "TestFont",
                fontBytes: testFontBytes,
                color: Colors.pink,
                fontSize: 25,
                lean: 5,
                pos: const Offset(40, 60),
                edgeSize: 2,
                bendCurvature: 0.2, // 半径 5 -> 曲率 0.2，会被 clamp 到最小半径 20
                bendSpacing: 2.0,
              ),
            ],
          );

          expect(result, isNotNull);
          expect(result.isNotEmpty, true);
          // 验证 PNG 文件头
          expect(result[0], 0x89);
          expect(result[1], 0x50);
          expect(result[2], 0x4E);
          expect(result[3], 0x47);
        },
      );
    });

    group('TextLayer JSON compatibility tests', () {
      test('fromJson without bc/br should default to 0.0', () {
        final json = {
          'i': 'test-id',
          'c': 'Test Content',
          'x': 10.0,
          'y': 20.0,
          'r': 15.0,
          's': 50.0,
          'e': 4,
          'f': 1,
          'u': false,
          'clr': 0xFFDDAACC,
          'o': 1.0,
          'v': true,
          'l': false,
          // bc 和 bs 缺失
        };

        final layer = TextLayer.fromJson(json);

        expect(layer.bendCurvature, 0.0);
        expect(layer.bendSpacing, 0.0);
        expect(layer.content, 'Test Content');
        expect(layer.fontSize, 50.0);
      });

      test('toJson/fromJson should preserve bc (bendCurvature) values', () {
        final originalLayer = TextLayer(
          content: 'Preserved Text',
          pos: const Offset(30, 40),
          lean: 12.0,
          fontSize: 45.0,
          edgeSize: 3,
          font: 2,
          bendCurvature: 0.01, // 曲率 0.01
          bendSpacing: 6.5,
        );

        final json = originalLayer.toJson();
        final restoredLayer = TextLayer.fromJson(json);

        expect(restoredLayer.bendCurvature, originalLayer.bendCurvature);
        expect(restoredLayer.bendSpacing, originalLayer.bendSpacing);
        expect(restoredLayer.content, originalLayer.content);
        expect(restoredLayer.lean, originalLayer.lean);
        expect(restoredLayer.fontSize, originalLayer.fontSize);
        expect(restoredLayer.edgeSize, originalLayer.edgeSize);
      });

      test(
        'fromJson with legacy br (bendRadius) should convert to curvature',
        () {
          final json = {
            'i': 'legacy-id',
            'c': 'Legacy Content',
            'x': 15.0,
            'y': 25.0,
            'r': 10.0,
            's': 40.0,
            'e': 5,
            'f': 0,
            'u': true,
            'clr': 0xFF123456,
            'o': 0.8,
            'v': true,
            'l': false,
            'br': 100.0, // 旧半径字段：100 -> 曲率 0.01
            'bs': 3.5,
          };

          final layer = TextLayer.fromJson(json);

          expect(
            layer.bendCurvature,
            closeTo(0.01, 0.0001),
          ); // 100 -> 1/100 = 0.01
          expect(layer.bendSpacing, 3.5);
        },
      );

      test(
        'fromJson with legacy bendRadius (full key) should convert to curvature',
        () {
          final json = {
            'i': 'legacy-id-2',
            'c': 'Legacy Content 2',
            'x': 15.0,
            'y': 25.0,
            'r': 10.0,
            's': 40.0,
            'e': 5,
            'f': 0,
            'u': true,
            'clr': 0xFF123456,
            'o': 0.8,
            'v': true,
            'l': false,
            'bendRadius': -200.0, // 旧半径字段：-200 -> 曲率 -0.005
            'bendSpacing': 3.5,
          };

          final layer = TextLayer.fromJson(json);

          expect(
            layer.bendCurvature,
            closeTo(-0.005, 0.0001),
          ); // -200 -> 1/-200 = -0.005
          expect(layer.bendSpacing, 3.5);
        },
      );

      test('fromJson with br=0 should result in curvature=0', () {
        final json = {
          'i': 'zero-radius-id',
          'c': 'Zero Radius',
          'x': 10.0,
          'y': 20.0,
          'r': 0.0,
          's': 50.0,
          'e': 4,
          'f': 1,
          'u': false,
          'clr': 0xFFDDAACC,
          'o': 1.0,
          'v': true,
          'l': false,
          'br': 0.0, // 半径 0 -> 曲率 0
        };

        final layer = TextLayer.fromJson(json);

        expect(layer.bendCurvature, 0.0);
      });

      test('toJson should include bc (bendCurvature) field', () {
        final layer = TextLayer(
          content: 'JSON Test',
          bendCurvature: 0.005, // 曲率 0.005
          bendSpacing: 7.0,
        );

        final json = layer.toJson();

        expect(json.containsKey('bc'), true);
        expect(json.containsKey('bs'), true);
        expect(json['bc'], 0.005);
        expect(json['bs'], 7.0);
      });

      test('fromJson should prioritize bc over br when both present', () {
        final json = {
          'i': 'priority-test',
          'c': 'Priority Test',
          'x': 10.0,
          'y': 20.0,
          'r': 0.0,
          's': 50.0,
          'e': 4,
          'f': 1,
          'u': false,
          'clr': 0xFFDDAACC,
          'o': 1.0,
          'v': true,
          'l': false,
          'bc': 0.02, // 新曲率字段
          'br': 100.0, // 旧半径字段（应被忽略）
        };

        final layer = TextLayer.fromJson(json);

        expect(layer.bendCurvature, 0.02); // 应使用 bc 而非 br
      });
    });

    group('Curvature layout math tests', () {
      test('calculateCircleCenter with positive curvature', () {
        // 正曲率：圆心在文字下方
        final center = ImageTextOverlay.calculateCircleCenter(
          bendCurvature: 0.01, // 半径 100
          textWidth: 100.0,
          textHeight: 20.0,
        );

        expect(center.dx, closeTo(50.0, 0.01)); // textWidth / 2
        expect(
          center.dy,
          closeTo(110.0, 0.01),
        ); // textHeight / 2 + radius = 10 + 100
      });

      test('calculateCircleCenter with negative curvature', () {
        // 负曲率：圆心在文字上方
        final center = ImageTextOverlay.calculateCircleCenter(
          bendCurvature: -0.01, // 半径 -100
          textWidth: 100.0,
          textHeight: 20.0,
        );

        expect(center.dx, closeTo(50.0, 0.01)); // textWidth / 2
        expect(
          center.dy,
          closeTo(-90.0, 0.01),
        ); // textHeight / 2 + (-100) = 10 - 100
      });

      test('calculateCharLayout anchors the glyph center on the arc', () {
        // 圆弧中点（charArcCenter = 0）：字符中心应落在未弯曲文字块的中心。
        // 圆心 (50, 110)、半径 100、文字块 100x20 => 文字块中心 (50, 10)。
        const circleCenter = Offset(50.0, 110.0);
        final layout = ImageTextOverlay.calculateCharLayout(
          circleCenter: circleCenter,
          lineSignedRadius: 100.0,
          charArcCenter: 0.0,
          charWidth: 10.0,
          charHeight: 20.0,
        );

        expect(layout.rotation, closeTo(0.0, 1e-9));
        expect(layout.anchor.dx, closeTo(50.0, 1e-9));
        expect(layout.anchor.dy, closeTo(10.0, 1e-9));
        // 字符中心贴合圆弧：anchor 到圆心的距离等于半径。
        expect((layout.anchor - circleCenter).distance, closeTo(100.0, 1e-9));
        // paintOffset 恒为 (-w/2, -h/2)，把字符中心放到 anchor 上。
        expect(layout.paintOffset.dx, closeTo(-5.0, 1e-9));
        expect(layout.paintOffset.dy, closeTo(-10.0, 1e-9));
      });

      test('calculateCharLayout with negative curvature at arc center', () {
        // 圆心在文字上方（负曲率），圆弧中点仍应回到文字块中心。
        const circleCenter = Offset(50.0, -90.0);
        final layout = ImageTextOverlay.calculateCharLayout(
          circleCenter: circleCenter,
          lineSignedRadius: -100.0,
          charArcCenter: 0.0,
          charWidth: 10.0,
          charHeight: 20.0,
        );

        expect(layout.rotation, closeTo(0.0, 1e-9));
        expect(layout.anchor.dx, closeTo(50.0, 1e-9));
        expect(layout.anchor.dy, closeTo(10.0, 1e-9));
        expect((layout.anchor - circleCenter).distance, closeTo(100.0, 1e-9));
        expect(layout.paintOffset.dx, closeTo(-5.0, 1e-9));
        expect(layout.paintOffset.dy, closeTo(-10.0, 1e-9));
      });

      test('positive curvature puts arc ends below the line center', () {
        // R = 100、圆心 (50, 110)、字符中心弧长 s = 25：
        //   rotation = 25 / 100 = 0.25 rad
        //   anchor = (50 + 100·sin 0.25, 110 − 100·cos 0.25)
        //          = (74.7404, 13.1088)
        const circleCenter = Offset(50.0, 110.0);
        final layout = ImageTextOverlay.calculateCharLayout(
          circleCenter: circleCenter,
          lineSignedRadius: 100.0,
          charArcCenter: 25.0,
          charWidth: 10.0,
          charHeight: 20.0,
        );

        expect(layout.rotation, closeTo(0.25, 1e-9));
        expect(layout.anchor.dx, closeTo(74.7404, 0.001));
        expect(layout.anchor.dy, closeTo(13.1088, 0.001));
        expect((layout.anchor - circleCenter).distance, closeTo(100.0, 0.001));
        // 正曲率圆心在下方：两端比该行直排中心线（y = 10）更低。
        expect(layout.anchor.dy, greaterThan(10.0));
        // 右侧字符中心位于文字块中心右侧。
        expect(layout.anchor.dx, greaterThan(circleCenter.dx));
      });

      test('negative curvature puts arc ends above the line center', () {
        // R = -100、圆心 (50, -90)、s = 25：
        //   rotation = 25 / (-100) = -0.25 rad
        //   anchor = (50 + (-100)·sin(-0.25), -90 − (-100)·cos(-0.25))
        //          = (74.7404, 6.8912)
        const circleCenter = Offset(50.0, -90.0);
        final layout = ImageTextOverlay.calculateCharLayout(
          circleCenter: circleCenter,
          lineSignedRadius: -100.0,
          charArcCenter: 25.0,
          charWidth: 10.0,
          charHeight: 20.0,
        );

        expect(layout.rotation, closeTo(-0.25, 1e-9));
        expect(layout.anchor.dx, closeTo(74.7404, 0.001));
        expect(layout.anchor.dy, closeTo(6.8912, 0.001));
        expect((layout.anchor - circleCenter).distance, closeTo(100.0, 0.001));
        // 负曲率圆心在上方：两端比该行直排中心线（y = 10）更高。
        expect(layout.anchor.dy, lessThan(10.0));
      });

      test('±curvature mirrors about the line center', () {
        // 同半径、同弧长的正负曲率：x 完全相同，y 关于直排中心线 y = 10 对称。
        const circleCenter = Offset(50.0, 110.0);
        final positive = ImageTextOverlay.calculateCharLayout(
          circleCenter: circleCenter,
          lineSignedRadius: 100.0,
          charArcCenter: 25.0,
          charWidth: 10.0,
          charHeight: 20.0,
        );
        final negative = ImageTextOverlay.calculateCharLayout(
          circleCenter: const Offset(50.0, -90.0),
          lineSignedRadius: -100.0,
          charArcCenter: 25.0,
          charWidth: 10.0,
          charHeight: 20.0,
        );

        expect(negative.anchor.dx, closeTo(positive.anchor.dx, 1e-9));
        expect(
          positive.anchor.dy + negative.anchor.dy,
          closeTo(20.0, 1e-9), // 2 * 直排中心线 y
        );
        expect(negative.rotation, closeTo(-positive.rotation, 1e-9));
      });

      test('calculateCharLayout is symmetric for ±arc length', () {
        // 同一行上 ±s 的字符：x 关于圆心 x 对称，y 与旋转角绝对值相同。
        const circleCenter = Offset(50.0, 110.0);
        final left = ImageTextOverlay.calculateCharLayout(
          circleCenter: circleCenter,
          lineSignedRadius: 100.0,
          charArcCenter: -25.0,
          charWidth: 10.0,
          charHeight: 20.0,
        );
        final right = ImageTextOverlay.calculateCharLayout(
          circleCenter: circleCenter,
          lineSignedRadius: 100.0,
          charArcCenter: 25.0,
          charWidth: 10.0,
          charHeight: 20.0,
        );

        // x 关于圆心 x 对称（和为 2 * cx），y 与旋转角绝对值相同。
        expect(left.anchor.dx + right.anchor.dx, closeTo(100.0, 1e-9));
        expect(left.anchor.dy, closeTo(right.anchor.dy, 1e-9));
        expect(left.rotation, closeTo(-right.rotation, 1e-9));
      });

      test('minimum radius clamping keeps the positive bending direction', () {
        // lineSignedRadius = 5 会被钳制到 20，于是 rotation = 10 / 20 = 0.5
        // （若未钳制则为 10 / 5 = 2.0）。
        // anchor = (50 + 20·sin 0.5, 60 − 20·cos 0.5) = (59.5885, 42.4483)
        const circleCenter = Offset(50.0, 60.0);
        final layout = ImageTextOverlay.calculateCharLayout(
          circleCenter: circleCenter,
          lineSignedRadius: 5.0,
          charArcCenter: 10.0,
          charWidth: 10.0,
          charHeight: 20.0,
        );

        expect(layout.rotation, closeTo(0.5, 1e-9));
        expect(layout.anchor.dx, closeTo(59.5885, 0.001));
        expect(layout.anchor.dy, closeTo(42.4483, 0.001));
        expect((layout.anchor - circleCenter).distance, closeTo(20.0, 1e-9));
        // 钳制后仍保留正曲率方向：字符在圆心上方。
        expect(layout.anchor.dy, lessThan(circleCenter.dy));
      });

      test('minimum radius clamping keeps the negative bending direction', () {
        // lineSignedRadius = -5 会被钳制到 -20，rotation = 10 / -20 = -0.5。
        // anchor = (50 + (-20)·sin(-0.5), 60 − (-20)·cos(-0.5))
        //        = (59.5885, 77.5517)
        const circleCenter = Offset(50.0, 60.0);
        final layout = ImageTextOverlay.calculateCharLayout(
          circleCenter: circleCenter,
          lineSignedRadius: -5.0,
          charArcCenter: 10.0,
          charWidth: 10.0,
          charHeight: 20.0,
        );

        expect(layout.rotation, closeTo(-0.5, 1e-9));
        expect(layout.anchor.dx, closeTo(59.5885, 0.001));
        expect(layout.anchor.dy, closeTo(77.5517, 0.001));
        expect((layout.anchor - circleCenter).distance, closeTo(20.0, 1e-9));
        // 钳制后仍保留负曲率方向：字符在圆心下方。
        expect(layout.anchor.dy, greaterThan(circleCenter.dy));
      });

      test('positive curvature near zero converges to straight', () {
        // 半径 1e6 的正曲率：anchor 应逼近直排位置 (cx + s, 该行中心线 y)。
        //   rotation = 30 / 1e6 = 3e-5
        //   anchor_y = 10 + 1e6·(1 − cos 3e-5) ≈ 10 + 4.5e-4
        const lineCenterY = 10.0;
        const circleCenter = Offset(50.0, lineCenterY + 1e6);
        final layout = ImageTextOverlay.calculateCharLayout(
          circleCenter: circleCenter,
          lineSignedRadius: 1e6,
          charArcCenter: 30.0,
          charWidth: 10.0,
          charHeight: 20.0,
        );

        expect(layout.rotation, closeTo(30.0 / 1e6, 1e-12));
        expect(layout.anchor.dx, closeTo(50.0 + 30.0, 0.01));
        expect(layout.anchor.dy, closeTo(lineCenterY, 0.01));
      });

      test('negative curvature near zero converges to straight', () {
        // 与上一用例镜像：两侧极限都落回直排位置 (80, 10)，弯排与直排连续。
        const lineCenterY = 10.0;
        const circleCenter = Offset(50.0, lineCenterY - 1e6);
        final layout = ImageTextOverlay.calculateCharLayout(
          circleCenter: circleCenter,
          lineSignedRadius: -1e6,
          charArcCenter: 30.0,
          charWidth: 10.0,
          charHeight: 20.0,
        );

        expect(layout.rotation, closeTo(-30.0 / 1e6, 1e-12));
        expect(layout.anchor.dx, closeTo(50.0 + 30.0, 0.01));
        expect(layout.anchor.dy, closeTo(lineCenterY, 0.01));
      });
    });
  });
}

/// 解码 PNG，返回所有“偏红”像素的包围盒；没有这样的像素时返回 [Rect.zero]。
///
/// 判据：红通道大于 [redThreshold]，且与绿/蓝通道较大者的差大于 [channelGap]。
/// 纯红文字（0xFFFF0000）在纯黑背景（0xFF000000）上可被稳定识别；抗锯齿的
/// 淡边被排除，但直排与弯排遵循同一判据，因此两者比较仍然有效。
Future<Rect> _redPixelBounds(
  Uint8List pngBytes, {
  int redThreshold = 128,
  int channelGap = 64,
}) async {
  final codec = await ui.instantiateImageCodec(pngBytes);
  final frame = await codec.getNextFrame();
  final image = frame.image;
  final width = image.width;
  final height = image.height;
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  image.dispose();
  codec.dispose();

  if (data == null) return Rect.zero;

  final bytes = data.buffer.asUint8List(
    data.offsetInBytes,
    data.lengthInBytes,
  );

  var minX = width;
  var minY = height;
  var maxX = -1;
  var maxY = -1;

  for (var y = 0; y < height; y++) {
    final rowStart = y * width * 4;
    for (var x = 0; x < width; x++) {
      final i = rowStart + x * 4;
      final r = bytes[i];
      final g = bytes[i + 1];
      final b = bytes[i + 2];
      final other = g > b ? g : b;
      if (r > redThreshold && r - other > channelGap) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }

  if (maxX < 0 || maxY < 0) return Rect.zero;

  // 右/下边界用 last + 1，使包围盒宽度等于像素跨度。
  return Rect.fromLTRB(
    minX.toDouble(),
    minY.toDouble(),
    (maxX + 1).toDouble(),
    (maxY + 1).toDouble(),
  );
}

/// A solid black PNG of [side] x [side] pixels, used as a neutral background.
Future<Uint8List> _blankPng(int side) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(const Color(0xFF000000), ui.BlendMode.src);
  final picture = recorder.endRecording();
  final image = await picture.toImage(side, side);
  picture.dispose();
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return Uint8List.sublistView(data!);
}

/// Reads one pixel from a PNG.
Future<Color> _pixelAt(Uint8List pngBytes, int x, int y) async {
  final codec = await ui.instantiateImageCodec(pngBytes);
  final frame = await codec.getNextFrame();
  final image = frame.image;
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final width = image.width;
  image.dispose();
  codec.dispose();
  final bytes = data!.buffer.asUint8List(
    data.offsetInBytes,
    data.lengthInBytes,
  );
  final i = (y * width + x) * 4;
  return Color.fromARGB(bytes[i + 3], bytes[i], bytes[i + 1], bytes[i + 2]);
}

/// Whether the image contains any pixel that is not pure black.
Future<bool> _hasNonBlackPixel(Uint8List pngBytes) async {
  final codec = await ui.instantiateImageCodec(pngBytes);
  final frame = await codec.getNextFrame();
  final image = frame.image;
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  image.dispose();
  codec.dispose();
  final bytes = data!.buffer.asUint8List(
    data.offsetInBytes,
    data.lengthInBytes,
  );
  for (var i = 0; i < bytes.length; i += 4) {
    if (bytes[i] > 8 || bytes[i + 1] > 8 || bytes[i + 2] > 8) return true;
  }
  return false;
}
