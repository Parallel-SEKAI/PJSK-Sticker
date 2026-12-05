import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 字体管理过程中抛出的通用错误。
class FontManagerException implements Exception {
  final String message;

  const FontManagerException(this.message);

  @override
  String toString() => message;
}

/// 字体名称不合法（为空、超长或包含路径字符）。
class FontNameException extends FontManagerException {
  const FontNameException(super.message);
}

/// 字体文件已落盘，但注册到 Flutter 引擎失败。
///
/// 抛出该异常时 [FontManager] 已经回滚了字体列表与本次写入的文件，
/// 上层可以放心地把这次操作整体当作失败处理。
class FontRegistrationException extends FontManagerException {
  const FontRegistrationException(super.message);
}

class FontInfo {
  /// 稳定的内部标识，用于派生磁盘文件名。
  ///
  /// 旧版本数据没有该字段，此时由 [FontManager.computeFontId] 从名称派生，
  /// 仅用作身份标识，不会去改动已有的 [filePath]。
  final String id;
  final String name;
  final String url;
  String? filePath;

  FontInfo({
    required this.name,
    required this.url,
    this.filePath,
    String? id,
  }) : id = id ?? FontManager.computeFontId(name);

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'filePath': filePath,
  };

  factory FontInfo.fromJson(Map<String, dynamic> json) {
    final rawName = json['name'];
    final rawUrl = json['url'];
    final rawFilePath = json['filePath'];
    final rawId = json['id'];
    return FontInfo(
      // 旧数据没有 id 字段，交给构造函数按名称派生，不要求迁移。
      id: rawId is String && rawId.isNotEmpty ? rawId : null,
      name: rawName is String ? rawName : '',
      url: rawUrl is String ? rawUrl : '',
      filePath: rawFilePath is String && rawFilePath.isNotEmpty
          ? rawFilePath
          : null,
    );
  }
}

class FontManager {
  FontManager._();
  static final FontManager instance = FontManager._();

  List<FontInfo> _fonts = [];

  /// Whether the persisted font list has been read into [_fonts].
  ///
  /// Saving before this is true would write the in-memory list — empty when
  /// startup failed — over the stored records and erase every installed font.
  bool _loadedFontList = false;
  List<FontInfo> get fonts => List.unmodifiable(_fonts);

  bool get hasFonts => _fonts.any((f) => f.filePath != null);

  static const String systemFontName = '__system__';

  /// 字体显示名的最大长度。
  static const int maxFontNameLength = 64;

  /// name -> 最近一次成功注册的 filePath。
  ///
  /// 保存 filePath 而不是单纯 bool，是为了在"同名覆盖"之后能判断引擎里
  /// 注册的到底是不是当前这份文件；文件变了就必须重新注册。
  final Map<String, String> _registeredFonts = {};

  /// 串行化队列：所有会改动磁盘或字体列表的操作都排进这条链。
  Future<void> _operationQueue = Future<void>.value();

  bool isFontRegistered(String name) => _registeredFonts.containsKey(name);

  List<String> get availableFontNames => [
    systemFontName,
    ..._fonts.where((f) => f.filePath != null).map((f) => f.name),
  ];

  // ---------------------------------------------------------------------------
  // 纯函数工具（不依赖任何插件，可独立测试）
  // ---------------------------------------------------------------------------

  static const _supportedExts = ['.ttf', '.otf'];

  /// 校验 4 字节文件头是否为 TTF/OTF（拒绝 woff/woff2 等）。
  static bool isValidFontHeader(List<int> head) {
    if (head.length < 4) return false;
    final isTtf =
        (head[0] == 0x00 &&
            head[1] == 0x01 &&
            head[2] == 0x00 &&
            head[3] == 0x00) ||
        (head[0] == 0x74 &&
            head[1] == 0x72 &&
            head[2] == 0x75 &&
            head[3] == 0x65);
    final isOtf =
        head[0] == 0x4F &&
        head[1] == 0x54 &&
        head[2] == 0x54 &&
        head[3] == 0x4F;
    return isTtf || isOtf;
  }

  /// 根据文件头推断扩展名；非 OTF 一律按 TTF 处理。
  @visibleForTesting
  static String extensionForHeader(List<int> head) {
    final isOtf =
        head.length >= 4 &&
        head[0] == 0x4F &&
        head[1] == 0x54 &&
        head[2] == 0x54 &&
        head[3] == 0x4F;
    return isOtf ? '.otf' : '.ttf';
  }

  /// 从路径或 URL 中提取小写扩展名（含点）；无法确定时返回 null。
  @visibleForTesting
  static String? extensionFromLocation(String location) {
    final uri = Uri.tryParse(location);
    final String lastSegment;
    if (uri != null && uri.pathSegments.isNotEmpty) {
      lastSegment = uri.pathSegments.last;
    } else {
      lastSegment = location;
    }
    final lower = lastSegment.toLowerCase();
    final dot = lower.lastIndexOf('.');
    if (dot <= 0 || dot == lower.length - 1) return null;
    final ext = lower.substring(dot);
    if (ext.length > 8) return null;
    if (ext.contains('/') || ext.contains('\\')) return null;
    return ext;
  }

  /// 是否为受支持的字体扩展名。
  @visibleForTesting
  static bool isSupportedExtension(String ext) =>
      _supportedExts.contains(ext.toLowerCase());

  /// 校验字体显示名，合法时返回 null，否则返回可读的英文原因。
  ///
  /// 允许空格与中日文，拒绝路径分隔符、Windows 保留字符与控制字符。
  static String? validateFontName(String name) {
    if (name.trim().isEmpty) {
      return 'Font name must not be empty';
    }
    if (name.length > maxFontNameLength) {
      return 'Font name must be at most $maxFontNameLength characters';
    }
    if (name.trim() == systemFontName) {
      return 'Font name "$systemFontName" is reserved';
    }
    if (RegExp(r'[/\\:*?"<>|]').hasMatch(name)) {
      return 'Font name must not contain path or reserved characters';
    }
    if (RegExp(r'[\u0000-\u001F\u007F]').hasMatch(name)) {
      return 'Font name must not contain control characters';
    }
    return null;
  }

  /// 文件名是否可以安全地放进字体目录（不含目录分隔符等）。
  @visibleForTesting
  static bool isSafeFileName(String fileName) {
    if (fileName.isEmpty || fileName == '.' || fileName == '..') return false;
    if (fileName.contains('/') || fileName.contains('\\')) return false;
    if (fileName.contains(':')) return false;
    if (p.basename(fileName) != fileName) return false;
    if (RegExp(r'[\u0000-\u001F\u007F]').hasMatch(fileName)) return false;
    return true;
  }

  /// 基于名称的短哈希 + 递增序号生成稳定内部 id。
  ///
  /// 使用 FNV-1a 32 位哈希，结果形如 `f1a2b3c4-0`，只含十六进制与连字符，
  /// 因此可以安全地当作文件名使用（这也让带 `/`、`..` 的名称不再越界）。
  @visibleForTesting
  static String computeFontId(String name, [int sequence = 0]) {
    var hash = 0x811C9DC5;
    for (final byte in utf8.encode(name)) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    final hex = hash.toRadixString(16).padLeft(8, '0');
    return 'f$hex-$sequence';
  }

  /// 正式文件名：`<id><ext>`，与显示名无关。
  @visibleForTesting
  static String targetFileNameFor(String id, String ext) => '$id$ext';

  /// 写入时的临时文件名，与目标文件同目录以保证 rename 的原子性。
  @visibleForTesting
  static String tempFileNameFor(String fileName) => '.tmp-$fileName';

  /// [filePath] 是否严格位于 [directoryPath] 之内（不含目录本身）。
  @visibleForTesting
  static bool isPathInside(String directoryPath, String filePath) {
    final dir = p.normalize(p.absolute(directoryPath));
    final file = p.normalize(p.absolute(filePath));
    return p.isWithin(dir, file);
  }

  /// 读取文件前 [length] 个字节，用于文件头校验；文件过短时返回空列表。
  @visibleForTesting
  static Future<List<int>> readFontHeader(File file, {int length = 4}) async {
    final raf = await file.open();
    try {
      final size = await raf.length();
      if (size < length) return const <int>[];
      return await raf.read(length);
    } finally {
      await raf.close();
    }
  }

  // ---------------------------------------------------------------------------
  // 串行化
  // ---------------------------------------------------------------------------

  /// 把会改动磁盘/列表的操作排进同一条 Future 队列。
  ///
  /// 队列内的每一步都不会抛错（错误通过 completer 传给调用方），
  /// 因此后续任务不会因为前一个任务失败而被丢弃。
  Future<T> _serialize<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _operationQueue = _operationQueue.then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  // ---------------------------------------------------------------------------
  // 初始化
  // ---------------------------------------------------------------------------

  Future<void> init() => _serialize(_initLocked);

  Future<void> _initLocked() async {
    final prefs = await SharedPreferences.getInstance();
    final String? json = prefs.getString('font_list');
    if (json != null && json.isNotEmpty) {
      try {
        final List<dynamic> list = jsonDecode(json);
        _fonts =
            list
                .whereType<Map<String, dynamic>>()
                .map(FontInfo.fromJson)
                .toList();
      } catch (e) {
        if (kDebugMode) {
          print('Error loading font list: $e');
        }
        _fonts = [];
      }
    }
    // The stored state is now known; later saves may replace it.
    _loadedFontList = true;
    // 验证本地文件是否存在且格式有效
    bool changed = false;
    for (var font in _fonts) {
      if (font.filePath != null) {
        final file = File(font.filePath!);
        if (!file.existsSync()) {
          font.filePath = null;
          changed = true;
        } else {
          try {
            final head = await readFontHeader(file);
            if (!isValidFontHeader(head)) {
              if (kDebugMode) {
                print(
                  '[FontManager] init: ${font.name} is not a valid TTF/OTF, removing',
                );
              }
              await _deleteQuietly(file);
              font.filePath = null;
              changed = true;
            }
          } catch (_) {
            font.filePath = null;
            changed = true;
          }
        }
      }
    }
    // 只有在列表发生变化时才写入，避免不必要的 SharedPreferences 写入
    if (changed) {
      await _saveFontList();
    }

    // 启动时注册所有已下载字体到 Flutter 引擎
    for (var font in _fonts) {
      if (font.filePath != null) {
        await _registerFontLocked(font.name);
      }
    }
  }

  Future<Directory> _getFontDir() async {
    final dir = await getApplicationDocumentsDirectory();
    final fontDir = Directory(p.join(dir.path, 'fonts'));
    if (!fontDir.existsSync()) {
      await fontDir.create(recursive: true);
    }
    return fontDir;
  }

  // ---------------------------------------------------------------------------
  // 原子写入
  // ---------------------------------------------------------------------------

  String _resolveSafePath(Directory fontDir, String fileName) {
    if (!isSafeFileName(fileName)) {
      throw const FontManagerException('Unsafe font file name');
    }
    final path = p.join(fontDir.path, fileName);
    if (!isPathInside(fontDir.path, path)) {
      throw const FontManagerException(
        'Refusing to write outside the font directory',
      );
    }
    return path;
  }

  /// 把临时文件重命名为目标文件。
  ///
  /// 目标 id 由 [_allocateFontId] 保证未被占用；若磁盘上残留了同名孤儿
  /// 文件，先删掉它，避免 rename 在 Windows 上因目标已存在而失败。
  Future<String> _commitTempFile(File tmpFile, String targetPath) async {
    final target = File(targetPath);
    if (target.existsSync()) {
      await target.delete();
    }
    await tmpFile.rename(targetPath);
    return targetPath;
  }

  /// 写入顺序：临时文件 → 回读校验文件头 → 原子重命名到目标。
  Future<String> _writeBytesAtomically({
    required Directory fontDir,
    required String fileName,
    required List<int> bytes,
  }) async {
    if (!isValidFontHeader(bytes)) {
      throw const FontManagerException(
        'Invalid font file (not TTF/OTF, possibly woff/woff2)',
      );
    }
    final targetPath = _resolveSafePath(fontDir, fileName);
    final tmpFile = File(_resolveSafePath(fontDir, tempFileNameFor(fileName)));
    try {
      await _deleteQuietly(tmpFile);
      await tmpFile.writeAsBytes(bytes, flush: true);
      final head = await readFontHeader(tmpFile);
      if (!isValidFontHeader(head)) {
        throw const FontManagerException('Font file is corrupted after write');
      }
      return await _commitTempFile(tmpFile, targetPath);
    } catch (_) {
      await _deleteQuietly(tmpFile);
      rethrow;
    }
  }

  /// 与 [_writeBytesAtomically] 顺序相同，但用文件复制以避免整体读入内存。
  Future<String> _copyFileAtomically({
    required Directory fontDir,
    required String fileName,
    required File source,
  }) async {
    final targetPath = _resolveSafePath(fontDir, fileName);
    final tmpFile = File(_resolveSafePath(fontDir, tempFileNameFor(fileName)));
    try {
      await _deleteQuietly(tmpFile);
      await source.copy(tmpFile.path);
      final head = await readFontHeader(tmpFile);
      if (!isValidFontHeader(head)) {
        throw const FontManagerException(
          'Invalid font file (not TTF/OTF, possibly woff/woff2)',
        );
      }
      return await _commitTempFile(tmpFile, targetPath);
    } catch (_) {
      await _deleteQuietly(tmpFile);
      rethrow;
    }
  }

  static Future<void> _deleteQuietly(File file) async {
    try {
      if (file.existsSync()) {
        await file.delete();
      }
    } catch (e) {
      if (kDebugMode) {
        print('[FontManager] failed to delete ${file.path}: $e');
      }
    }
  }

  // ---------------------------------------------------------------------------
  // 公共 API
  // ---------------------------------------------------------------------------

  /// 从网络下载字体并安装。
  ///
  /// 内部依次完成"下载 → 校验 → 临时写入 → 原子改名 → 注册 → 持久化"。
  /// 任一环节失败都会抛异常并回滚，旧字体记录与旧文件保持不变，
  /// 因此上层可以只在正常返回时提示成功。
  Future<void> downloadFont(String name, String url) {
    return _serialize(() => _downloadFontLocked(name, url));
  }

  Future<void> _downloadFontLocked(String name, String url) async {
    final safeName = name.trim();
    final nameError = validateFontName(safeName);
    if (nameError != null) {
      throw FontNameException(nameError);
    }

    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) {
      throw const FontManagerException('Invalid font URL');
    }

    final rawExt = extensionFromLocation(url);
    if (rawExt != null && !isSupportedExtension(rawExt)) {
      throw FontManagerException(
        'Unsupported font format ($rawExt), only .ttf and .otf are supported',
      );
    }

    // A dead server must not hold the whole serialized queue hostage: font
    // installs, deletions and registrations all wait behind this call.
    final response = await http
        .get(uri)
        .timeout(
          const Duration(seconds: 30),
          onTimeout: () => throw const FontManagerException(
            'Font download timed out',
          ),
        );
    if (response.statusCode != 200) {
      throw FontManagerException('HTTP ${response.statusCode}');
    }

    final bytes = response.bodyBytes;
    if (!isValidFontHeader(bytes)) {
      throw const FontManagerException(
        'Invalid font file (not TTF/OTF, possibly woff/woff2)',
      );
    }

    final ext = rawExt ?? extensionForHeader(bytes);
    final installed = await _installFont(
      name: safeName,
      url: url,
      ext: ext,
      overwrite: true,
      writer:
          (fontDir, fileName) => _writeBytesAtomically(
            fontDir: fontDir,
            fileName: fileName,
            bytes: bytes,
          ),
    );
    if (!installed) {
      throw FontManagerException('Failed to install font "$safeName"');
    }
  }

  Future<void> deleteFont(String name) =>
      _serialize(() => _deleteFontLocked(name));

  Future<void> _deleteFontLocked(String name) async {
    final index = _fonts.indexWhere((f) => f.name == name);
    if (index == -1) return;

    final font = _fonts[index];
    // 先落盘更新列表，避免删除文件后持久化失败导致列表指向不存在的文件。
    _fonts.removeAt(index);
    _registeredFonts.remove(name);
    await _saveFontList();

    if (font.filePath != null) {
      await _deleteQuietly(File(font.filePath!));
    }
  }

  /// 从本地文件添加字体。
  ///
  /// 参数:
  /// - [name]: 字体显示名称
  /// - [sourcePath]: 源文件路径
  /// - [overwrite]: 是否覆盖同名字体（默认 false）
  ///
  /// 返回值:
  /// - true: 添加成功（字体已注册且已持久化）
  /// - false: 同名已存在且 overwrite=false
  ///
  /// 抛出异常:
  /// - [FontNameException]: 名称不合法
  /// - [FontRegistrationException]: 文件已写入但注册失败（已回滚）
  /// - [FontManagerException]: 文件不存在、格式无效、写入失败等
  Future<bool> addLocalFont({
    required String name,
    required String sourcePath,
    bool overwrite = false,
  }) {
    return _serialize(() => _addLocalFontLocked(name, sourcePath, overwrite));
  }

  Future<bool> _addLocalFontLocked(
    String name,
    String sourcePath,
    bool overwrite,
  ) async {
    final safeName = name.trim();
    final nameError = validateFontName(safeName);
    if (nameError != null) {
      throw FontNameException(nameError);
    }

    final existing = _fonts.indexWhere((f) => f.name == safeName);
    if (existing != -1 && !overwrite) {
      return false;
    }

    final sourceFile = File(sourcePath);
    if (!sourceFile.existsSync()) {
      throw FontManagerException('File not found: $sourcePath');
    }

    final head = await readFontHeader(sourceFile);
    if (!isValidFontHeader(head)) {
      throw const FontManagerException('Invalid font file (not TTF/OTF)');
    }

    return _installFont(
      name: safeName,
      url: 'local://${p.basename(sourcePath)}',
      ext: extensionForHeader(head),
      overwrite: overwrite,
      writer:
          (fontDir, fileName) => _copyFileAtomically(
            fontDir: fontDir,
            fileName: fileName,
            source: sourceFile,
          ),
    );
  }

  /// 统一的"落盘 + 注册 + 持久化"流程，任何一步失败都整体回滚。
  ///
  /// 回滚保证：旧的字体记录、旧的注册标记、旧的磁盘文件都不会被破坏。
  Future<bool> _installFont({
    required String name,
    required String url,
    required String ext,
    required bool overwrite,
    required Future<String> Function(Directory fontDir, String fileName) writer,
  }) async {
    final existingIndex = _fonts.indexWhere((f) => f.name == name);
    if (existingIndex != -1 && !overwrite) {
      return false;
    }

    final previous = existingIndex == -1 ? null : _fonts[existingIndex];
    final previousRegistration = _registeredFonts[name];

    final fontDir = await _getFontDir();
    // 新 id 与旧记录一定不同，所以新文件不会覆盖旧文件；
    // 旧文件要等整个流程成功后才删除。
    final id = _allocateFontId(name);
    final fileName = targetFileNameFor(id, ext);

    String? newPath;
    try {
      newPath = await writer(fontDir, fileName);

      final info = FontInfo(id: id, name: name, url: url, filePath: newPath);
      if (existingIndex == -1) {
        _fonts.add(info);
      } else {
        _fonts[existingIndex] = info;
      }

      final registered = await _registerFontLocked(name);
      if (!registered) {
        throw FontRegistrationException('Failed to register font "$name"');
      }

      await _saveFontList();

      final oldPath = previous?.filePath;
      if (oldPath != null && oldPath != newPath) {
        await _deleteQuietly(File(oldPath));
      }
      return true;
    } catch (e) {
      if (existingIndex == -1) {
        _fonts.removeWhere((f) => f.id == id);
      } else {
        _fonts[existingIndex] = previous!;
      }
      if (previousRegistration != null) {
        _registeredFonts[name] = previousRegistration;
      } else {
        _registeredFonts.remove(name);
      }
      if (newPath != null) {
        await _deleteQuietly(File(newPath));
      }
      rethrow;
    }
  }

  /// 为 [name] 分配一个未被内存列表占用的 id（哈希 + 递增序号）。
  String _allocateFontId(String name) {
    var sequence = 0;
    while (true) {
      final id = computeFontId(name, sequence);
      if (!_fonts.any((f) => f.id == id)) {
        return id;
      }
      sequence++;
    }
  }

  Future<Uint8List?> loadFontBytes(String name) async {
    final font = _findByName(name);
    if (font?.filePath == null) {
      return null;
    }
    final file = File(font!.filePath!);
    if (!file.existsSync()) {
      return null;
    }
    return file.readAsBytes();
  }

  bool isFontDownloaded(String name) => _findByName(name)?.filePath != null;

  FontInfo? _findByName(String name) {
    for (final font in _fonts) {
      if (font.name == name) return font;
    }
    return null;
  }

  /// 把字体注册到 Flutter 引擎。
  ///
  /// 返回 true 表示注册成功（或当前这份文件已经注册过）。
  /// 返回 false 表示文件缺失、损坏或引擎注册失败——调用方必须按失败处理。
  ///
  /// 注意：Flutter 的 [FontLoader] 不支持注销字体族。同名覆盖后引擎内可能
  /// 同时保留新旧两份字重数据，这是引擎限制；这里通过"按 filePath 判断是否
  /// 已注册"来确保新文件一定会被重新加载。
  Future<bool> registerFont(String name) =>
      _serialize(() => _registerFontLocked(name));

  Future<bool> _registerFontLocked(String name) async {
    final font = _findByName(name);
    final filePath = font?.filePath;
    if (filePath == null) return false;
    if (_registeredFonts[name] == filePath) return true;

    final file = File(filePath);
    if (!file.existsSync()) return false;

    try {
      final bytes = await file.readAsBytes();
      if (!isValidFontHeader(bytes)) {
        if (kDebugMode) {
          print('[FontManager] registerFont($name): invalid font header');
        }
        _registeredFonts.remove(name);
        return false;
      }
      final loader = FontLoader(name)
        ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
      await loader.load();
      _registeredFonts[name] = filePath;
      return true;
    } catch (e) {
      if (kDebugMode) {
        print('[FontManager] registerFont($name): FAILED - $e');
      }
      _registeredFonts.remove(name);
      return false;
    }
  }

  Future<void> _saveFontList() async {
    if (!_loadedFontList) {
      throw const FontManagerException(
        'Refusing to save the font list before it has been loaded',
      );
    }
    final prefs = await SharedPreferences.getInstance();
    final saved = await prefs.setString(
      'font_list',
      jsonEncode(_fonts.map((f) => f.toJson()).toList()),
    );
    // A silent failure here lets callers delete the replaced file while the
    // stored list still points at it, so the font disappears after a restart.
    if (!saved) {
      throw const FontManagerException('Could not persist the font list');
    }
  }
}
