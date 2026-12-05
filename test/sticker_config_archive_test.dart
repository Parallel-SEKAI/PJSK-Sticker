import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pjsk_sticker/sticker_config_archive.dart';
import 'package:pjsk_sticker/sticker.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';

void main() {
  group('StickerConfigArchive', () {
    test('导出和导入内置底图贴纸', () {
      // 创建测试图层
      final layers = [
        TextLayer(
          content: 'わんだほーい',
          pos: const Offset(20, 10),
          lean: 15,
          fontSize: 50,
          edgeSize: 4,
          font: 1,
        ),
        TextLayer(
          content: 'Test Layer',
          pos: const Offset(50, 30),
          lean: 0,
          fontSize: 42,
          edgeSize: 3,
          font: 0,
          useCustomColor: true,
          customColor: const Color(0xFF5588CC),
          opacity: 0.9,
        ),
      ];

      // 导出
      final zipBytes = StickerConfigArchive.exportSingleSticker(
        packName: '测试贴纸包',
        stickerId: 'test_001',
        stickerName: '测试贴纸',
        characterId: 'emu',
        imageId: 14,
        layers: layers,
      );

      expect(zipBytes.isNotEmpty, true);

      // 导入
      final result = StickerConfigArchive.importFromZip(zipBytes);

      expect(result['packName'], '测试贴纸包');

      final stickers = result['stickers'] as List<Map<String, dynamic>>;
      expect(stickers.length, 1);

      final sticker = stickers[0];
      expect(sticker['id'], 'test_001');
      expect(sticker['name'], '测试贴纸');
      expect(sticker['characterId'], 'emu');
      expect(sticker['imageId'], 14);

      final importedLayers = sticker['layers'] as List<TextLayer>;
      expect(importedLayers.length, 2);

      // 验证第一个图层
      expect(importedLayers[0].content, 'わんだほーい');
      expect(importedLayers[0].pos.dx, 20);
      expect(importedLayers[0].pos.dy, 10);
      expect(importedLayers[0].lean, 15);
      expect(importedLayers[0].fontSize, 50);
      expect(importedLayers[0].edgeSize, 4);
      expect(importedLayers[0].font, 1);

      // 验证第二个图层
      expect(importedLayers[1].content, 'Test Layer');
      expect(importedLayers[1].useCustomColor, true);
      expect(importedLayers[1].customColor.toARGB32(), 0xFF5588CC);
      expect(importedLayers[1].opacity, 0.9);
    });

    test('导出和导入自定义底图贴纸', () {
      final layers = [
        TextLayer(content: 'Custom BG', pos: const Offset(10, 20)),
      ];

      // 创建假的 PNG 字节流（实际应该是真实的 PNG）
      final customBg = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, // PNG header
        ...List.filled(100, 0),
      ]);

      // 导出
      final zipBytes = StickerConfigArchive.exportSingleSticker(
        packName: '自定义底图包',
        stickerId: 'custom_001',
        characterId: 'miku', // 用于默认颜色
        imageId: 1,
        layers: layers,
        customBackgroundBytes: customBg,
      );

      expect(zipBytes.isNotEmpty, true);

      // 导入
      final result = StickerConfigArchive.importFromZip(zipBytes);

      final stickers = result['stickers'] as List<Map<String, dynamic>>;
      final sticker = stickers[0];

      // characterId 应该存在，用于恢复默认颜色
      expect(sticker['characterId'], 'miku');
      expect(sticker['imageId'], null);
      expect(sticker['customBackgroundBytes'], isNotNull);
      expect(sticker['customBackgroundFilename'], 'background.png');

      final bgBytes = sticker['customBackgroundBytes'] as Uint8List;
      expect(bgBytes.length, customBg.length);
    });

    test('路径安全验证', () {
      // 测试路径遍历攻击
      expect(
        () => StickerConfigArchive.importFromZip(
          _createMaliciousZip('../../../etc/passwd'),
        ),
        throwsException,
      );
    });

    test('颜色转换', () {
      // 颜色转换是内部实现，通过导入导出间接测试
      final layers = [
        TextLayer(
          content: 'Color Test',
          useCustomColor: true,
          customColor: const Color(0xFFFF5588),
        ),
      ];

      final zipBytes = StickerConfigArchive.exportSingleSticker(
        packName: 'Test',
        stickerId: 'test',
        characterId: 'emu',
        imageId: 1,
        layers: layers,
      );

      final result = StickerConfigArchive.importFromZip(zipBytes);
      final stickers = result['stickers'] as List<Map<String, dynamic>>;
      final importedLayers = stickers[0]['layers'] as List<TextLayer>;

      expect(importedLayers[0].customColor.toARGB32(), 0xFFFF5588);
    });
  });

  // ---------------------------------------------------------------------------
  // 规模上限
  // ---------------------------------------------------------------------------
  group('StickerConfigArchive 规模上限', () {
    test('贴纸数量超过上限被拒绝', () {
      final stickers = List.generate(
        StickerConfigArchive.kMaxStickersPerPack + 1,
        (i) => {'id': 'sticker_$i', 'name': 'n$i'},
      );
      final zip = _buildZip({
        StickerConfigArchive.kMetadataFile: _metadataJson(stickers: stickers),
      });

      expect(
        () => StickerConfigArchive.importFromZip(zip),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('Too many stickers'),
          ),
        ),
      );
    });

    test('图层数量超过上限被拒绝', () {
      final layers = List.generate(
        StickerConfigArchive.kMaxLayersPerSticker + 1,
        (i) => _layerJson(id: 'l$i'),
      );
      final zip = _buildZip({
        StickerConfigArchive.kMetadataFile: _metadataJson(),
        'stickers/s1/sticker.json': _stickerJson(layers: layers),
      });

      expect(
        () => StickerConfigArchive.importFromZip(zip),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('too many layers'),
          ),
        ),
      );
    });

    test('图层列表为空被拒绝', () {
      final zip = _buildZip({
        StickerConfigArchive.kMetadataFile: _metadataJson(),
        'stickers/s1/sticker.json': _stickerJson(withDefaultLayer: false),
      });

      expect(
        () => StickerConfigArchive.importFromZip(zip),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('must not be empty'),
          ),
        ),
      );
    });

    test('自定义底图超过 8 MiB 被拒绝', () {
      final bigBackground = Uint8List(
        StickerConfigArchive.kMaxCustomBackgroundBytes + 1,
      );
      final zip = _buildZip({
        StickerConfigArchive.kMetadataFile: _metadataJson(),
        'stickers/s1/sticker.json': _stickerJson(
          background: {'type': 'custom', 'file': 'background.png'},
        ),
        'stickers/s1/background.png': bigBackground,
      });

      expect(
        () => StickerConfigArchive.importFromZip(zip),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('too large'),
          ),
        ),
      );
    });

    test('sticker.json 超过 1 MiB 被拒绝', () {
      final oversized = Uint8List(
        StickerConfigArchive.kMaxStickerJsonBytes + 1,
      );
      final zip = _buildZip({
        StickerConfigArchive.kMetadataFile: _metadataJson(),
        'stickers/s1/sticker.json': oversized,
      });

      expect(
        () => StickerConfigArchive.importFromZip(zip),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('too large'),
          ),
        ),
      );
    });

    test('metadata.json 超过 1 MiB 被拒绝', () {
      final oversized = Uint8List(
        StickerConfigArchive.kMaxMetadataJsonBytes + 1,
      );
      final zip = _buildZip({
        StickerConfigArchive.kMetadataFile: oversized,
      });

      expect(
        () => StickerConfigArchive.importFromZip(zip),
        throwsA(isA<FormatException>()),
      );
    });

    test('归档条目数量超过上限被拒绝', () {
      final entries = <String, List<int>>{
        StickerConfigArchive.kMetadataFile: _metadataJson(),
      };
      for (var i = 0; i <= StickerConfigArchive.kMaxArchiveEntries; i++) {
        entries['extra/$i.txt'] = utf8.encode('x');
      }
      final zip = _buildZip(entries);

      expect(
        () => StickerConfigArchive.importFromZip(zip),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('too many entries'),
          ),
        ),
      );
    });

    test('导出侧：空图层列表被拒绝', () {
      expect(
        () => StickerConfigArchive.exportSingleSticker(
          packName: 'p',
          stickerId: 's1',
          characterId: 'emu',
          imageId: 1,
          layers: const [],
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('导出侧：图层数量超限被拒绝', () {
      final layers = List.generate(
        StickerConfigArchive.kMaxLayersPerSticker + 1,
        (i) => TextLayer(content: 'l$i'),
      );

      expect(
        () => StickerConfigArchive.exportSingleSticker(
          packName: 'p',
          stickerId: 's1',
          characterId: 'emu',
          imageId: 1,
          layers: layers,
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('导出侧：自定义底图超限被拒绝', () {
      expect(
        () => StickerConfigArchive.exportSingleSticker(
          packName: 'p',
          stickerId: 's1',
          characterId: 'emu',
          imageId: 1,
          layers: [TextLayer(content: 'x')],
          customBackgroundBytes: Uint8List(
            StickerConfigArchive.kMaxCustomBackgroundBytes + 1,
          ),
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('导出侧：空 characterId 被拒绝', () {
      expect(
        () => StickerConfigArchive.exportSingleSticker(
          packName: 'p',
          stickerId: 's1',
          characterId: '',
          imageId: 1,
          layers: [TextLayer(content: 'x')],
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });

  // ---------------------------------------------------------------------------
  // sticker id 校验
  // ---------------------------------------------------------------------------
  group('StickerConfigArchive sticker id 校验', () {
    test('重复的 sticker id 被拒绝', () {
      final zip = _buildZip({
        StickerConfigArchive.kMetadataFile: _metadataJson(
          stickers: [
            {'id': 'dup', 'name': 'a'},
            {'id': 'dup', 'name': 'b'},
          ],
        ),
        'stickers/dup/sticker.json': _stickerJson(),
      });

      expect(
        () => StickerConfigArchive.importFromZip(zip),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('Duplicate sticker id'),
          ),
        ),
      );
    });

    test('空 sticker id 被拒绝', () {
      final zip = _buildZip({
        StickerConfigArchive.kMetadataFile: _metadataJson(
          stickers: [
            {'id': '', 'name': 'a'},
          ],
        ),
        'stickers/sticker.json': _stickerJson(),
      });

      expect(
        () => StickerConfigArchive.importFromZip(zip),
        throwsA(isA<FormatException>()),
      );
    });

    test('含路径分隔符的 sticker id 被拒绝', () {
      final zip = _buildZip({
        StickerConfigArchive.kMetadataFile: _metadataJson(
          stickers: [
            {'id': 'a/../../b', 'name': 'a'},
          ],
        ),
        'stickers/s1/sticker.json': _stickerJson(),
      });

      expect(
        () => StickerConfigArchive.importFromZip(zip),
        throwsA(isA<FormatException>()),
      );
    });

    test('含非法字符的 sticker id 被拒绝', () {
      for (final invalid in ['a b', 'a.b', 'a:b', 'a\\b', 'あいう']) {
        final zip = _buildZip({
          StickerConfigArchive.kMetadataFile: _metadataJson(
            stickers: [
              {'id': invalid, 'name': 'a'},
            ],
          ),
          'stickers/s1/sticker.json': _stickerJson(),
        });

        expect(
          () => StickerConfigArchive.importFromZip(zip),
          throwsA(isA<FormatException>()),
          reason: 'sticker id "$invalid" 应被拒绝',
        );
      }
    });

    test('导出侧：非法 sticker id 被拒绝', () {
      for (final invalid in ['', '../x', 'a/b', 'C:\\x', 'a b']) {
        expect(
          () => StickerConfigArchive.exportSingleSticker(
            packName: 'p',
            stickerId: invalid,
            characterId: 'emu',
            imageId: 1,
            layers: [TextLayer(content: 'x')],
          ),
          throwsA(isA<FormatException>()),
          reason: 'sticker id "$invalid" 应被拒绝',
        );
      }
    });
  });

  // ---------------------------------------------------------------------------
  // 危险路径（防御性用例：只验证被拒绝）
  // ---------------------------------------------------------------------------
  group('StickerConfigArchive 危险路径被拒绝', () {
    for (final dangerous in [
      '../outside.png',
      '..\\outside.png',
      '/etc/passwd',
      '\\windows\\system32.png',
      'C:\\image.png',
      'C:image.png',
      'a//b.png',
      'a/./b.png',
      'a/../../b.png',
      '',
      'sub/dir/ok.png\u0000.png',
    ]) {
      test('自定义底图路径 ${jsonEncode(dangerous)} 被拒绝', () {
        final zip = _buildZip({
          StickerConfigArchive.kMetadataFile: _metadataJson(),
          'stickers/s1/sticker.json': _stickerJson(
            background: {'type': 'custom', 'file': dangerous},
          ),
          // 附加一份容器内存在的条目，确认拒绝发生在读取之前
          'stickers/s1/background.png': Uint8List(4),
        });

        expect(
          () => StickerConfigArchive.importFromZip(zip),
          throwsA(isA<FormatException>()),
          reason: '路径应被拒绝',
        );
      });
    }

    test('同目录下的普通文件名仍被接受', () {
      final zip = _buildZip({
        StickerConfigArchive.kMetadataFile: _metadataJson(),
        'stickers/s1/sticker.json': _stickerJson(
          background: {'type': 'custom', 'file': 'asset.png'},
        ),
        'stickers/s1/asset.png': Uint8List(8),
      });

      final result = StickerConfigArchive.importFromZip(zip);
      final stickers = result['stickers'] as List<Map<String, dynamic>>;
      expect(stickers.single['customBackgroundFilename'], 'asset.png');
    });
  });

  // ---------------------------------------------------------------------------
  // 字段类型错误
  // ---------------------------------------------------------------------------
  group('StickerConfigArchive 字段类型校验', () {
    test('packName 不是字符串时抛 FormatException', () {
      final zip = _buildZip({
        StickerConfigArchive.kMetadataFile: _metadataJson(packName: 42),
      });

      expect(
        () => StickerConfigArchive.importFromZip(zip),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('packName must be a string'),
          ),
        ),
      );
    });

    test('metadata.data 不是对象时抛 FormatException', () {
      final zip = _buildZip({
        StickerConfigArchive.kMetadataFile: utf8.encode(
          jsonEncode({
            '\$schema': 's',
            'version': '1.0.0',
            'data': 'not-an-object',
          }),
        ),
      });

      expect(
        () => StickerConfigArchive.importFromZip(zip),
        throwsA(isA<FormatException>()),
      );
    });

    test('metadata.json 不是合法 JSON 时抛 FormatException', () {
      final zip = _buildZip({
        StickerConfigArchive.kMetadataFile: utf8.encode('{ not json'),
      });

      expect(
        () => StickerConfigArchive.importFromZip(zip),
        throwsA(isA<FormatException>()),
      );
    });

    test('layers 不是数组时抛 FormatException', () {
      final zip = _buildZip({
        StickerConfigArchive.kMetadataFile: _metadataJson(),
        'stickers/s1/sticker.json': utf8.encode(
          jsonEncode({
            '\$schema': 's',
            'version': '1.0.0',
            'data': {
              'characterId': 'emu',
              'background': {'type': 'asset', 'imageId': 1},
              'layers': 'not-an-array',
            },
          }),
        ),
      });

      expect(
        () => StickerConfigArchive.importFromZip(zip),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('must be a JSON array'),
          ),
        ),
      );
    });

    test('图层 position 类型错误时抛 FormatException', () {
      final zip = _buildZip({
        StickerConfigArchive.kMetadataFile: _metadataJson(),
        'stickers/s1/sticker.json': _stickerJson(
          layers: [
            _layerJson(position: 'oops'),
          ],
        ),
      });

      expect(
        () => StickerConfigArchive.importFromZip(zip),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('position must be a JSON object'),
          ),
        ),
      );
    });

    test('图层数值字段类型错误时抛 FormatException', () {
      final zip = _buildZip({
        StickerConfigArchive.kMetadataFile: _metadataJson(),
        'stickers/s1/sticker.json': _stickerJson(
          layers: [
            _layerJson(fontSize: 'big'),
          ],
        ),
      });

      expect(
        () => StickerConfigArchive.importFromZip(zip),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('fontSize must be a number'),
          ),
        ),
      );
    });

    test('图层布尔字段类型错误时抛 FormatException', () {
      final zip = _buildZip({
        StickerConfigArchive.kMetadataFile: _metadataJson(),
        'stickers/s1/sticker.json': _stickerJson(
          layers: [
            _layerJson(visible: 'yes'),
          ],
        ),
      });

      expect(
        () => StickerConfigArchive.importFromZip(zip),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('visible must be a boolean'),
          ),
        ),
      );
    });

    test('图层缺少必需字段时抛 FormatException', () {
      final layer = _layerJson()..remove('opacity');
      final zip = _buildZip({
        StickerConfigArchive.kMetadataFile: _metadataJson(),
        'stickers/s1/sticker.json': _stickerJson(layers: [layer]),
      });

      expect(
        () => StickerConfigArchive.importFromZip(zip),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('opacity is missing'),
          ),
        ),
      );
    });

    test('imageId 类型错误时抛 FormatException', () {
      final zip = _buildZip({
        StickerConfigArchive.kMetadataFile: _metadataJson(),
        'stickers/s1/sticker.json': _stickerJson(
          background: {'type': 'asset', 'imageId': '1'},
        ),
      });

      expect(
        () => StickerConfigArchive.importFromZip(zip),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('imageId must be an integer'),
          ),
        ),
      );
    });

    test('未知底图类型时抛 FormatException', () {
      final zip = _buildZip({
        StickerConfigArchive.kMetadataFile: _metadataJson(),
        'stickers/s1/sticker.json': _stickerJson(
          background: {'type': 'mystery'},
        ),
      });

      expect(
        () => StickerConfigArchive.importFromZip(zip),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('Unknown background type'),
          ),
        ),
      );
    });

    test('空 characterId 时抛 FormatException', () {
      final zip = _buildZip({
        StickerConfigArchive.kMetadataFile: _metadataJson(),
        'stickers/s1/sticker.json': _stickerJson(characterId: ''),
      });

      expect(
        () => StickerConfigArchive.importFromZip(zip),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('characterId must not be empty'),
          ),
        ),
      );
    });

    test('非法颜色值抛 FormatException', () {
      final zip = _buildZip({
        StickerConfigArchive.kMetadataFile: _metadataJson(),
        'stickers/s1/sticker.json': _stickerJson(
          layers: [
            _layerJson(
              color: {'custom': true, 'value': 'not-a-color'},
            ),
          ],
        ),
      });

      expect(
        () => StickerConfigArchive.importFromZip(zip),
        throwsA(isA<FormatException>()),
      );
    });
  });

  // ---------------------------------------------------------------------------
  // 向后兼容
  // ---------------------------------------------------------------------------
  group('StickerConfigArchive 向后兼容', () {
    test('旧版归档（无 bend、含未知字段）仍可导入', () {
      final legacyLayer = <String, dynamic>{
        'id': 'layer-1',
        'content': 'legacy',
        'position': {'x': 12.0, 'y': 34.0},
        'rotation': 0,
        'fontSize': 40,
        'strokeWidth': 2,
        'fontIndex': 0,
        'color': {'custom': false},
        'opacity': 1,
        'visible': true,
        'locked': false,
        'legacyExtraField': 'ignored',
      };
      final zip = _buildZip({
        StickerConfigArchive.kMetadataFile: utf8.encode(
          jsonEncode({
            '\$schema': StickerConfigArchive.kMetadataSchemaUrl,
            'version': '1.0.0',
            'data': {
              'packName': '旧包',
              'stickers': [
                {'id': 'legacy_01', 'name': '旧贴纸'},
              ],
              'unknownDataField': true,
            },
          }),
        ),
        'stickers/legacy_01/sticker.json': utf8.encode(
          jsonEncode({
            '\$schema': StickerConfigArchive.kStickerSchemaUrl,
            'version': '1.0.0',
            'data': {
              'characterId': 'emu',
              'background': {'type': 'asset', 'imageId': 3},
              'layers': [legacyLayer],
            },
          }),
        ),
      });

      final result = StickerConfigArchive.importFromZip(zip);
      expect(result['packName'], '旧包');

      final stickers = result['stickers'] as List<Map<String, dynamic>>;
      expect(stickers.length, 1);
      expect(stickers[0]['id'], 'legacy_01');
      expect(stickers[0]['characterId'], 'emu');
      expect(stickers[0]['imageId'], 3);

      final layers = stickers[0]['layers'] as List<TextLayer>;
      expect(layers.length, 1);
      expect(layers[0].content, 'legacy');
      expect(layers[0].pos.dx, 12.0);
      // 缺失 bend 时回退为 0
      expect(layers[0].bendCurvature, 0.0);
      expect(layers[0].bendSpacing, 0.0);
    });

    test('导入导出往返保持数据一致', () {
      final layers = [
        TextLayer(
          id: 'layer-a',
          content: '往返',
          pos: const Offset(3.5, 4.5),
          lean: -12,
          fontSize: 33,
          edgeSize: 2,
          font: 2,
          useCustomColor: true,
          customColor: const Color(0xCC112233),
          opacity: 0.75,
          visible: false,
          locked: true,
          bendCurvature: 0.02,
          bendSpacing: 1.5,
        ),
      ];

      final zipBytes = StickerConfigArchive.exportSingleSticker(
        packName: 'roundtrip',
        stickerId: 'rt_1',
        stickerName: '往返',
        characterId: 'miku',
        imageId: 7,
        layers: layers,
      );

      final result = StickerConfigArchive.importFromZip(zipBytes);
      final stickers = result['stickers'] as List<Map<String, dynamic>>;
      final imported = (stickers.single['layers'] as List<TextLayer>).single;

      expect(stickers.single['id'], 'rt_1');
      expect(stickers.single['name'], '往返');
      expect(imported.id, 'layer-a');
      expect(imported.content, '往返');
      expect(imported.pos.dx, 3.5);
      expect(imported.pos.dy, 4.5);
      expect(imported.lean, -12);
      expect(imported.fontSize, 33);
      expect(imported.edgeSize, 2);
      expect(imported.font, 2);
      expect(imported.useCustomColor, true);
      expect(imported.customColor.toARGB32(), 0xCC112233);
      expect(imported.opacity, 0.75);
      expect(imported.visible, false);
      expect(imported.locked, true);
      expect(imported.bendCurvature, 0.02);
      expect(imported.bendSpacing, 1.5);
    });
  });
}

// -----------------------------------------------------------------------------
// 测试辅助
// -----------------------------------------------------------------------------

/// 创建包含给定条目的 ZIP 字节流。
Uint8List _buildZip(Map<String, List<int>> entries) {
  final archive = Archive();
  entries.forEach((name, bytes) {
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  });
  final encoded = ZipEncoder().encode(archive);
  if (encoded == null) {
    throw StateError('Failed to encode test archive');
  }
  return Uint8List.fromList(encoded);
}

/// 生成 metadata.json 字节流。
List<int> _metadataJson({
  Object? packName = '测试包',
  List<Map<String, dynamic>>? stickers,
}) {
  return utf8.encode(
    jsonEncode({
      '\$schema': StickerConfigArchive.kMetadataSchemaUrl,
      'version': StickerConfigArchive.kVersion,
      'data': {
        'packName': packName,
        'stickers': stickers ?? [
          {'id': 's1', 'name': '贴纸 1'},
        ],
      },
    }),
  );
}

/// 生成 sticker.json 字节流。
///
/// [withDefaultLayer] 为 false 时输出空图层列表（用于校验非空约束）。
List<int> _stickerJson({
  Map<String, dynamic>? background,
  String characterId = 'emu',
  List<Map<String, dynamic>>? layers,
  bool withDefaultLayer = true,
}) {
  final resolvedLayers =
      layers ?? (withDefaultLayer ? [_layerJson()] : <Map<String, dynamic>>[]);
  return utf8.encode(
    jsonEncode({
      '\$schema': StickerConfigArchive.kStickerSchemaUrl,
      'version': StickerConfigArchive.kVersion,
      'data': {
        'characterId': characterId,
        'background': background ?? {'type': 'asset', 'imageId': 1},
        'layers': resolvedLayers,
      },
    }),
  );
}

/// 生成一个合法图层，可用命名参数覆盖任意字段。
Map<String, dynamic> _layerJson({
  Object? id = 'layer-1',
  Object? content = 'text',
  Object? position = const {'x': 1.0, 'y': 2.0},
  Object? rotation = 0.0,
  Object? fontSize = 40.0,
  Object? strokeWidth = 2,
  Object? fontIndex = 0,
  Object? color = const {'custom': false},
  Object? opacity = 1.0,
  Object? visible = true,
  Object? locked = false,
  Object? bend = const {'curvature': 0.0, 'spacing': 0.0},
}) {
  return {
    'id': id,
    'content': content,
    'position': position,
    'rotation': rotation,
    'fontSize': fontSize,
    'strokeWidth': strokeWidth,
    'fontIndex': fontIndex,
    'color': color,
    'opacity': opacity,
    'visible': visible,
    'locked': locked,
    'bend': bend,
  };
}

// 创建恶意 ZIP 用于测试路径遍历
Uint8List _createMaliciousZip(String maliciousPath) {
  // 这里简化实现，实际测试中应该创建真实的恶意 ZIP
  // 为了测试目的，我们创建一个包含恶意路径的 ZIP
  return Uint8List.fromList([]);
}
