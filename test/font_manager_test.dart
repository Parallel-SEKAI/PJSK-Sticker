import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pjsk_sticker/font_manager.dart';

/// TTF 文件头（0x00010000）
const List<int> _ttfHeader = [0x00, 0x01, 0x00, 0x00];

/// 'true' 形式的 TTF 文件头
const List<int> _ttfTrueHeader = [0x74, 0x72, 0x75, 0x65];

/// OTF 文件头（'OTTO'）
const List<int> _otfHeader = [0x4F, 0x54, 0x54, 0x4F];

/// 伪装成字体文件的 woff（'wOFF'）
const List<int> _woffHeader = [0x77, 0x4F, 0x46, 0x46];

void main() {
  group('isValidFontHeader', () {
    test('接受 TTF 的两种文件头', () {
      expect(FontManager.isValidFontHeader(_ttfHeader), isTrue);
      expect(FontManager.isValidFontHeader(_ttfTrueHeader), isTrue);
    });

    test('接受 OTF 文件头', () {
      expect(FontManager.isValidFontHeader(_otfHeader), isTrue);
    });

    test('拒绝 woff / woff2', () {
      expect(FontManager.isValidFontHeader(_woffHeader), isFalse);
      expect(
        FontManager.isValidFontHeader([0x77, 0x4F, 0x46, 0x32]),
        isFalse,
      );
    });

    test('字节数不足 4 时拒绝', () {
      expect(FontManager.isValidFontHeader(const []), isFalse);
      expect(FontManager.isValidFontHeader(const [0x00, 0x01]), isFalse);
      expect(FontManager.isValidFontHeader(const [0x00, 0x01, 0x00]), isFalse);
    });

    test('忽略多余字节，只看前 4 个', () {
      expect(
        FontManager.isValidFontHeader([..._otfHeader, 0x00, 0x00, 0x00]),
        isTrue,
      );
    });
  });

  group('extensionForHeader', () {
    test('OTF 头返回 .otf', () {
      expect(FontManager.extensionForHeader(_otfHeader), '.otf');
    });

    test('TTF 头返回 .ttf', () {
      expect(FontManager.extensionForHeader(_ttfHeader), '.ttf');
      expect(FontManager.extensionForHeader(_ttfTrueHeader), '.ttf');
    });
  });

  group('validateFontName', () {
    test('拒绝空名与纯空白名', () {
      expect(FontManager.validateFontName(''), isNotNull);
      expect(FontManager.validateFontName('   '), isNotNull);
      expect(FontManager.validateFontName('\t\n'), isNotNull);
    });

    test('拒绝路径分隔符', () {
      for (final bad in [
        'a/b',
        r'a\b',
        '../evil',
        r'C:\Windows\Fonts\a',
        'a:b',
      ]) {
        expect(
          FontManager.validateFontName(bad),
          isNotNull,
          reason: 'should reject "$bad"',
        );
      }
    });

    test('拒绝其它保留字符与控制字符', () {
      for (final bad in ['a*b', 'a?b', 'a"b', 'a<b', 'a>b', 'a|b']) {
        expect(FontManager.validateFontName(bad), isNotNull, reason: bad);
      }
      expect(FontManager.validateFontName('a\u0000b'), isNotNull);
      expect(FontManager.validateFontName('a\u007Fb'), isNotNull);
    });

    test('拒绝系统保留名', () {
      expect(
        FontManager.validateFontName(FontManager.systemFontName),
        isNotNull,
      );
    });

    test('拒绝超长名称', () {
      final tooLong = 'a' * (FontManager.maxFontNameLength + 1);
      expect(FontManager.validateFontName(tooLong), isNotNull);
      final exact = 'a' * FontManager.maxFontNameLength;
      expect(FontManager.validateFontName(exact), isNull);
    });

    test('允许空格、连字符与中日文', () {
      for (final ok in [
        'Noto Sans JP',
        '我的字体',
        'こはね Pop',
        'Source-Han-Sans',
        'あいうえお',
      ]) {
        expect(FontManager.validateFontName(ok), isNull, reason: ok);
      }
    });

    test('是纯函数：同样输入返回同样结果', () {
      expect(
        FontManager.validateFontName('a/b'),
        FontManager.validateFontName('a/b'),
      );
    });
  });

  group('computeFontId', () {
    test('同名稳定，不同名不同', () {
      final a = FontManager.computeFontId('Noto Sans JP');
      final b = FontManager.computeFontId('Noto Sans JP');
      final c = FontManager.computeFontId('Noto Sans JP ');
      expect(a, b);
      expect(a, isNot(c));
    });

    test('序号可区分同名的多次写入', () {
      expect(
        FontManager.computeFontId('A', 0),
        isNot(FontManager.computeFontId('A', 1)),
      );
      expect(FontManager.computeFontId('A', 3), endsWith('-3'));
    });

    test('形如 f<8位十六进制>-<序号>', () {
      expect(
        FontManager.computeFontId('我的字体'),
        matches(RegExp(r'^f[0-9a-f]{8}-\d+$')),
      );
    });

    test('结果不包含路径字符，可安全用作文件名', () {
      for (final name in ['../../etc/passwd', r'C:\x', 'a:b', 'a/b']) {
        final id = FontManager.computeFontId(name);
        expect(id.contains('/'), isFalse);
        expect(id.contains(r'\'), isFalse);
        expect(id.contains(':'), isFalse);
        expect(FontManager.isSafeFileName('$id.ttf'), isTrue);
      }
    });
  });

  group('targetFileNameFor / tempFileNameFor', () {
    test('目标文件名由 id 与扩展名组成，不含显示名', () {
      final id = FontManager.computeFontId('Noto Sans JP');
      final fileName = FontManager.targetFileNameFor(id, '.otf');
      expect(fileName, '$id.otf');
      expect(fileName.contains('Noto'), isFalse);
      expect(fileName.contains(' '), isFalse);
      expect(FontManager.isSafeFileName(fileName), isTrue);
    });

    test('临时文件名以目标名为基础，且仍位于同一目录', () {
      final fileName = FontManager.targetFileNameFor(
        FontManager.computeFontId('x'),
        '.ttf',
      );
      final temp = FontManager.tempFileNameFor(fileName);
      expect(temp, isNot(fileName));
      expect(temp.endsWith(fileName), isTrue);
      expect(p.dirname(temp), p.dirname(fileName));
      expect(FontManager.isSafeFileName(temp), isTrue);
    });

    test('临时名不与目标名冲突', () {
      const fileName = 'f00000000-0.ttf';
      expect(FontManager.tempFileNameFor(fileName), isNot(fileName));
    });
  });

  group('isSafeFileName', () {
    test('接受普通文件名', () {
      expect(FontManager.isSafeFileName('f0a1b2c3-0.ttf'), isTrue);
      expect(FontManager.isSafeFileName('.tmp-f0a1b2c3-0.ttf'), isTrue);
    });

    test('拒绝含分隔符或为目录引用的文件名', () {
      for (final bad in [
        '',
        '.',
        '..',
        'a/b.ttf',
        r'a\b.ttf',
        'a:b.ttf',
        '../a.ttf',
      ]) {
        expect(
          FontManager.isSafeFileName(bad),
          isFalse,
          reason: 'should reject "$bad"',
        );
      }
    });

    test('拒绝控制字符', () {
      expect(FontManager.isSafeFileName('a\u0000.ttf'), isFalse);
    });
  });

  group('isPathInside', () {
    final dir = p.join(p.separator, 'app', 'fonts');

    test('接受目录内的直接子文件', () {
      expect(
        FontManager.isPathInside(dir, p.join(dir, 'a.ttf')),
        isTrue,
      );
    });

    test('拒绝目录本身', () {
      expect(FontManager.isPathInside(dir, dir), isFalse);
    });

    test('拒绝用 ../ 逃出目录', () {
      expect(
        FontManager.isPathInside(dir, p.join(dir, '..', 'a.ttf')),
        isFalse,
      );
      expect(
        FontManager.isPathInside(dir, p.join(dir, '..', '..', 'etc', 'a.ttf')),
        isFalse,
      );
    });

    test('拒绝前缀相似的兄弟目录', () {
      expect(
        FontManager.isPathInside(dir, p.join('${dir}s', 'a.ttf')),
        isFalse,
      );
    });

    test('含路径分隔符的字体名无法生成越界路径', () {
      // 旧实现 p.join(fontDir, '$name$ext') 会被具有 ../ 的名称逃出去。
      final evilName = '../outside';
      final naivePath = p.join(dir, '$evilName.ttf');
      expect(FontManager.isPathInside(dir, naivePath), isFalse);

      // 新实现用 id 作为文件名，不会越界。
      final id = FontManager.computeFontId(evilName);
      final safePath = p.join(dir, FontManager.targetFileNameFor(id, '.ttf'));
      expect(FontManager.isPathInside(dir, safePath), isTrue);
    });
  });

  group('extensionFromLocation', () {
    test('从 URL 取扩展名', () {
      expect(
        FontManager.extensionFromLocation('https://a.com/f/NotoSansJP.ttf'),
        '.ttf',
      );
      expect(
        FontManager.extensionFromLocation('https://a.com/f/X.OTF'),
        '.otf',
      );
    });

    test('忽略查询参数', () {
      expect(
        FontManager.extensionFromLocation('https://a.com/f/x.ttf?v=1'),
        '.ttf',
      );
    });

    test('无扩展名时返回 null', () {
      expect(
        FontManager.extensionFromLocation('https://api.a.com/font?id=1'),
        isNull,
      );
      expect(FontManager.extensionFromLocation('https://a.com/f/'), isNull);
    });

    test('点开头的隐藏文件不当作扩展名', () {
      expect(
        FontManager.extensionFromLocation('https://a.com/f/.ttf'),
        isNull,
      );
    });
  });

  group('isSupportedExtension', () {
    test('仅接受 ttf / otf', () {
      expect(FontManager.isSupportedExtension('.ttf'), isTrue);
      expect(FontManager.isSupportedExtension('.TTF'), isTrue);
      expect(FontManager.isSupportedExtension('.otf'), isTrue);
      expect(FontManager.isSupportedExtension('.woff'), isFalse);
      expect(FontManager.isSupportedExtension('.woff2'), isFalse);
      expect(FontManager.isSupportedExtension('.exe'), isFalse);
    });
  });

  group('readFontHeader', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('font_manager_test');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    Future<File> writeFile(String name, List<int> bytes) async {
      final file = File(p.join(tempDir.path, name));
      await file.writeAsBytes(bytes);
      return file;
    }

    test('读出前 4 字节', () async {
      final file = await writeFile('ok.ttf', [..._ttfHeader, 0x11, 0x22]);
      final head = await FontManager.readFontHeader(file);
      expect(head, _ttfHeader);
      expect(FontManager.isValidFontHeader(head), isTrue);
    });

    test('文件短于 4 字节时返回空列表', () async {
      final file = await writeFile('short.ttf', const [0x00, 0x01]);
      final head = await FontManager.readFontHeader(file);
      expect(head, isEmpty);
      expect(FontManager.isValidFontHeader(head), isFalse);
    });

    test('空文件返回空列表', () async {
      final file = await writeFile('empty.ttf', const []);
      expect(await FontManager.readFontHeader(file), isEmpty);
    });

    test('识别真实文件里的 OTF 头', () async {
      final file = await writeFile('a.otf', [..._otfHeader, 0x00]);
      final head = await FontManager.readFontHeader(file);
      expect(FontManager.isValidFontHeader(head), isTrue);
      expect(FontManager.extensionForHeader(head), '.otf');
    });

    test('不存在的文件抛出异常', () async {
      final file = File(p.join(tempDir.path, 'missing.ttf'));
      await expectLater(
        FontManager.readFontHeader(file),
        throwsA(isA<FileSystemException>()),
      );
    });
  });

  group('FontInfo 序列化', () {
    test('不含 id 的旧数据仍可读取，并按名称派生 id 与保留 filePath', () {
      final legacy = FontInfo.fromJson({
        'name': '旧字体',
        'url': 'https://a.com/old.ttf',
        'filePath': '/tmp/fonts/旧字体.ttf',
      });
      expect(legacy.name, '旧字体');
      expect(legacy.filePath, '/tmp/fonts/旧字体.ttf');
      expect(legacy.id, FontManager.computeFontId('旧字体'));
    });

    test('字段缺失时退化为空串/null 而不是崩溃', () {
      final info = FontInfo.fromJson(<String, dynamic>{});
      expect(info.name, '');
      expect(info.url, '');
      expect(info.filePath, isNull);
      expect(info.id, isNotEmpty);
    });

    test('导出后再导入保持一致', () {
      final id = FontManager.computeFontId('新字体', 1);
      final info = FontInfo(
        id: id,
        name: '新字体',
        url: 'local://x.ttf',
        filePath: '/tmp/fonts/$id.ttf',
      );
      final restored = FontInfo.fromJson(info.toJson());
      expect(restored.id, id);
      expect(restored.name, info.name);
      expect(restored.url, info.url);
      expect(restored.filePath, info.filePath);
    });

    test('toJson 一定包含 id 字段', () {
      final json = FontInfo(name: 'a', url: 'local://a.ttf').toJson();
      expect(json.containsKey('id'), isTrue);
      expect(json['id'], FontManager.computeFontId('a'));
    });
  });

  group('异常类型', () {
    test('FontNameException 与 FontRegistrationException 都是 FontManagerException', () {
      expect(const FontNameException('x'), isA<FontManagerException>());
      expect(
        const FontRegistrationException('y'),
        isA<FontManagerException>(),
      );
    });

    test('toString 返回原始消息，便于拼进本地化文案', () {
      expect(const FontNameException('bad name').toString(), 'bad name');
      expect(
        const FontRegistrationException('register failed').toString(),
        'register failed',
      );
    });
  });
}
