import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'sticker.dart';

/// PJSK Sticker 配置归档工具
///
/// 提供 ZIP+JSON 格式的贴纸配置导出/导入功能
///
/// 格式规范：
/// - 文件扩展名：`.pjsksticker.zip`
/// - ZIP 根目录包含 `metadata.json`
/// - 每个贴纸在 `stickers/<stickerId>/sticker.json`
/// - 自定义底图保存为 `stickers/<stickerId>/background.png`
///
/// 安全约束：
/// - 所有结构校验失败均抛出 [FormatException]，错误信息为英文（供上层映射本地化文案）
/// - 归档条目数、解压总量、JSON 体积、底图体积、贴纸数、图层数均有上限
/// - `stickerId` 只允许字母、数字、`-`、`_`，并据此构造归档内路径
/// - 归档内引用路径统一分隔符后再校验，拒绝绝对路径、盘符、`..` 片段与空片段
class StickerConfigArchive {
  static const String kMetadataSchemaUrl =
      'https://raw.githubusercontent.com/Parallel-SEKAI/PJSK-Sticker/main/schemas/pjsk-sticker-pack-v1.schema.json';
  static const String kStickerSchemaUrl =
      'https://raw.githubusercontent.com/Parallel-SEKAI/PJSK-Sticker/main/schemas/pjsk-sticker-v1.schema.json';
  static const String kVersion = '1.0.0';
  static const String kMetadataFile = 'metadata.json';
  static const String kStickersDir = 'stickers';
  static const String kStickerJsonFile = 'sticker.json';
  static const String kBackgroundFile = 'background.png';

  /// 单个归档最多承载的贴纸包数量（格式本身为单包结构）
  static const int kMaxPacksPerArchive = 1;

  /// 单个贴纸包最多包含的贴纸数量
  static const int kMaxStickersPerPack = 50;

  /// 单个贴纸最多包含的文本图层数量
  static const int kMaxLayersPerSticker = 64;

  /// ZIP 归档最多包含的条目数量
  static const int kMaxArchiveEntries = 256;

  /// ZIP 归档解压后的总量上限（64 MiB）
  static const int kMaxArchiveUncompressedBytes = 64 * 1024 * 1024;

  /// 自定义底图体积上限（8 MiB）
  static const int kMaxCustomBackgroundBytes = 8 * 1024 * 1024;

  /// metadata.json 体积上限（1 MiB）
  static const int kMaxMetadataJsonBytes = 1 * 1024 * 1024;

  /// sticker.json 体积上限（1 MiB）
  static const int kMaxStickerJsonBytes = 1 * 1024 * 1024;

  /// stickerId 最大长度
  static const int kMaxStickerIdLength = 64;

  /// 归档内相对路径的最大片段数
  static const int kMaxPathSegments = 8;

  static final RegExp _stickerIdPattern = RegExp(r'^[A-Za-z0-9_-]+$');
  static final RegExp _hexColorPattern = RegExp(
    r'^(?:[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$',
  );

  /// 导出单个贴纸配置为 ZIP 字节流
  ///
  /// 参数：
  /// - [packName]: 贴纸包名称
  /// - [stickerId]: 贴纸 ID（用于文件夹命名，仅允许字母、数字、`-`、`_`）
  /// - [stickerName]: 贴纸名称（可选）
  /// - [characterId]: 角色 ID（如 "emu"）
  /// - [imageId]: 底图编号（如 14）
  /// - [layers]: 文本图层列表（不可为空）
  /// - [customBackgroundBytes]: 自定义底图字节流（可选）
  /// - [customBackgroundFilename]: 自定义底图文件名（可选，默认 "background.png"）
  ///
  /// 抛出异常：
  /// - [FormatException]：参数不合法（非法 stickerId、空图层、超限体积等）
  static Uint8List exportSingleSticker({
    required String packName,
    required String stickerId,
    String? stickerName,
    required String characterId,
    required int imageId,
    required List<TextLayer> layers,
    Uint8List? customBackgroundBytes,
    String? customBackgroundFilename,
  }) {
    // 1. 参数校验（导出侧快速失败，避免产出坏包）
    final safeStickerId = _validateStickerId(stickerId, 'stickerId');
    if (characterId.isEmpty) {
      throw const FormatException('characterId must not be empty');
    }
    _validateLayerCount(layers.length, 'layers');
    if (customBackgroundBytes != null &&
        customBackgroundBytes.length > kMaxCustomBackgroundBytes) {
      throw FormatException(
        'Custom background is too large: ${customBackgroundBytes.length} '
        'bytes (limit $kMaxCustomBackgroundBytes bytes)',
      );
    }
    final String? safeBackgroundFilename =
        customBackgroundBytes == null
            ? null
            : _validateEntryFilename(
              customBackgroundFilename ?? kBackgroundFile,
              'customBackgroundFilename',
            );

    final archive = Archive();

    // 2. 创建 metadata.json
    final metadata = {
      '\$schema': kMetadataSchemaUrl,
      'version': kVersion,
      'data': {
        'packName': packName,
        'stickers': [
          {'id': safeStickerId, 'name': stickerName},
        ],
      },
    };
    final metadataJson = _encodeJsonPretty(metadata, kMetadataFile);
    archive.addFile(
      ArchiveFile(kMetadataFile, metadataJson.length, metadataJson),
    );

    // 3. 创建 stickers/<stickerId>/sticker.json
    final stickerConfig = _buildStickerConfig(
      characterId: characterId,
      imageId: imageId,
      layers: layers,
      hasCustomBackground: customBackgroundBytes != null,
      customBackgroundFilename: safeBackgroundFilename,
    );
    final stickerJsonPath = _buildStickerEntryPath(
      safeStickerId,
      kStickerJsonFile,
    );
    final stickerJson = _encodeJsonPretty(stickerConfig, stickerJsonPath);
    archive.addFile(
      ArchiveFile(stickerJsonPath, stickerJson.length, stickerJson),
    );

    // 4. 如果有自定义底图，保存到 stickers/<stickerId>/background.png
    if (customBackgroundBytes != null && safeBackgroundFilename != null) {
      archive.addFile(
        ArchiveFile(
          _buildStickerEntryPath(safeStickerId, safeBackgroundFilename),
          customBackgroundBytes.length,
          customBackgroundBytes,
        ),
      );
    }

    // 5. 编码为 ZIP
    final zipEncoder = ZipEncoder();
    final zipBytes = zipEncoder.encode(archive);
    if (zipBytes == null) {
      throw const FormatException('Failed to encode archive');
    }
    return Uint8List.fromList(zipBytes);
  }

  /// 从 ZIP 字节流导入贴纸配置
  ///
  /// 返回：
  /// - `packName`: 贴纸包名称
  /// - `stickers`: 贴纸列表，每个包含：
  ///   - `id`: 贴纸 ID
  ///   - `name`: 贴纸名称
  ///   - `characterId`: 角色 ID（用于默认颜色）
  ///   - `imageId`: 底图编号（如果是内置底图）
  ///   - `layers`: 文本图层列表
  ///   - `customBackgroundBytes`: 自定义底图字节流（如果有）
  ///   - `customBackgroundFilename`: 自定义底图文件名（如果有）
  ///
  /// 抛出异常：
  /// - [FormatException]：ZIP 结构异常、条目数量/体积超限、缺少必需文件、
  ///   JSON 结构或字段类型错误、stickerId 不合法或重复、路径不安全
  static Map<String, dynamic> importFromZip(Uint8List zipBytes) {
    // 1. 解码 ZIP
    final archive = ZipDecoder().decodeBytes(zipBytes);

    // 2. 校验归档整体规模
    _validateArchiveLimits(archive);

    // 3. 读取并解析 metadata.json
    final metadataBytes = _readEntryBytes(
      archive,
      kMetadataFile,
      kMaxMetadataJsonBytes,
    );
    final metadata = _decodeJsonObject(metadataBytes, kMetadataFile);
    _validateMetadata(metadata);

    final data = _asMap(metadata['data'], 'metadata.data');
    _validatePackCount(metadata, data);

    final packName = _requireString(
      data,
      'packName',
      'metadata.data',
      allowEmpty: true,
    );
    final stickersMeta = _asList(
      data['stickers'],
      'metadata.data.stickers',
      allowMissing: false,
    );
    if (stickersMeta.isEmpty) {
      throw const FormatException('metadata.data.stickers must not be empty');
    }
    if (stickersMeta.length > kMaxStickersPerPack) {
      throw FormatException(
        'Too many stickers in pack: ${stickersMeta.length} '
        '(limit $kMaxStickersPerPack)',
      );
    }

    // 4. 解析每个贴纸
    final stickers = <Map<String, dynamic>>[];
    final seenIds = <String>{};
    for (var index = 0; index < stickersMeta.length; index++) {
      final metaLabel = 'metadata.data.stickers[$index]';
      final stickerMeta = _asMap(stickersMeta[index], metaLabel);
      final stickerId = _validateStickerId(
        _requireString(stickerMeta, 'id', metaLabel, allowEmpty: false),
        '$metaLabel.id',
      );
      if (!seenIds.add(stickerId)) {
        throw FormatException(
          'Duplicate sticker id "$stickerId" in metadata.data.stickers',
        );
      }
      final stickerName = _optionalString(stickerMeta, 'name', metaLabel);

      // 读取 sticker.json
      final stickerJsonPath = _buildStickerEntryPath(
        stickerId,
        kStickerJsonFile,
      );
      final stickerBytes = _readEntryBytes(
        archive,
        stickerJsonPath,
        kMaxStickerJsonBytes,
      );
      final stickerConfig = _decodeJsonObject(stickerBytes, stickerJsonPath);

      // 验证 sticker.json 结构
      _validateStickerConfig(stickerConfig, stickerJsonPath);

      final stickerData = _asMap(
        stickerConfig['data'],
        '$stickerJsonPath: data',
      );
      final characterId = _requireString(
        stickerData,
        'characterId',
        '$stickerJsonPath: data',
        allowEmpty: false,
      );
      final background = _asMap(
        stickerData['background'],
        '$stickerJsonPath: data.background',
      );
      final layersJson = _asList(
        stickerData['layers'],
        '$stickerJsonPath: data.layers',
        allowMissing: false,
      );
      _validateLayerCount(layersJson.length, '$stickerJsonPath: data.layers');

      // 解析背景
      int? imageId;
      Uint8List? customBackgroundBytes;
      String? customBackgroundFilename;

      final bgLabel = '$stickerJsonPath: data.background';
      final bgType = _requireString(
        background,
        'type',
        bgLabel,
        allowEmpty: false,
      );
      if (bgType == 'asset') {
        imageId = _requireInt(background, 'imageId', bgLabel);
      } else if (bgType == 'custom') {
        // 兼容旧归档：底图文件允许位于贴纸目录的子目录中（相对路径）
        final bgFile = _validateFilePath(
          _requireString(background, 'file', bgLabel, allowEmpty: false),
          '$bgLabel.file',
        );
        final bgPath = _buildStickerNestedPath(stickerId, bgFile);
        customBackgroundBytes = _readEntryBytes(
          archive,
          bgPath,
          kMaxCustomBackgroundBytes,
        );
        customBackgroundFilename = bgFile;
      } else {
        throw FormatException(
          'Unknown background type "$bgType" in $stickerJsonPath',
        );
      }

      // 解析图层
      final layers = <TextLayer>[];
      for (var i = 0; i < layersJson.length; i++) {
        final layerLabel = '$stickerJsonPath: data.layers[$i]';
        layers.add(_parseLayer(_asMap(layersJson[i], layerLabel), layerLabel));
      }

      stickers.add({
        'id': stickerId,
        'name': stickerName,
        'characterId': characterId,
        'imageId': imageId,
        'layers': layers,
        'customBackgroundBytes': customBackgroundBytes,
        'customBackgroundFilename': customBackgroundFilename,
      });
    }

    return {'packName': packName, 'stickers': stickers};
  }

  /// 构建 sticker.json 配置
  static Map<String, dynamic> _buildStickerConfig({
    required String characterId,
    required int imageId,
    required List<TextLayer> layers,
    required bool hasCustomBackground,
    String? customBackgroundFilename,
  }) {
    final background =
        hasCustomBackground
            ? {
              'type': 'custom',
              'file': customBackgroundFilename ?? kBackgroundFile,
            }
            : {'type': 'asset', 'characterId': characterId, 'imageId': imageId};

    return {
      '\$schema': kStickerSchemaUrl,
      'version': kVersion,
      'data': {
        'characterId': characterId,
        'background': background,
        'layers': layers.map(_serializeLayer).toList(),
      },
    };
  }

  /// 序列化图层为可读 JSON
  static Map<String, dynamic> _serializeLayer(TextLayer layer) {
    return {
      'id': layer.id,
      'content': layer.content,
      'position': {'x': layer.pos.dx, 'y': layer.pos.dy},
      'rotation': layer.lean,
      'fontSize': layer.fontSize,
      'strokeWidth': layer.edgeSize,
      'fontIndex': layer.font,
      // The stable reference; index alone shifts with the font list.
      if (layer.fontName != null) 'fontName': layer.fontName,
      'color':
          layer.useCustomColor
              ? {'custom': true, 'value': _colorToHex(layer.customColor)}
              : {'custom': false},
      'opacity': layer.opacity,
      'visible': layer.visible,
      'locked': layer.locked,
      'bend': {'curvature': layer.bendCurvature, 'spacing': layer.bendSpacing},
    };
  }

  /// 解析图层 JSON 为 TextLayer
  ///
  /// 所有字段均为显式类型检查，失败抛出 [FormatException]。
  static TextLayer _parseLayer(Map<String, dynamic> json, String label) {
    final position = _asMap(json['position'], '$label.position');
    final color = _asMap(json['color'], '$label.color');
    final rawBend = json['bend'];
    final bend =
        rawBend == null
            ? const <String, dynamic>{}
            : _asMap(rawBend, '$label.bend');

    final useCustomColor = _requireBool(color, 'custom', '$label.color');
    final Color customColor;
    if (useCustomColor) {
      customColor = _hexToColor(
        _requireString(color, 'value', '$label.color', allowEmpty: false),
        '$label.color.value',
      );
    } else {
      customColor = const Color(0xFFDDAACC);
    }

    return TextLayer(
      id: _requireString(json, 'id', label, allowEmpty: true),
      content: _requireString(json, 'content', label, allowEmpty: true),
      pos: Offset(
        _requireNum(position, 'x', '$label.position'),
        _requireNum(position, 'y', '$label.position'),
      ),
      lean: _requireNum(json, 'rotation', label),
      fontSize: _requireNum(json, 'fontSize', label),
      edgeSize: _requireInt(json, 'strokeWidth', label),
      font: _requireInt(json, 'fontIndex', label),
      fontName: _optionalString(json, 'fontName', label),
      useCustomColor: useCustomColor,
      customColor: customColor,
      opacity: _requireNum(json, 'opacity', label),
      visible: _requireBool(json, 'visible', label),
      locked: _requireBool(json, 'locked', label),
      bendCurvature: _optionalNum(bend, 'curvature', '$label.bend'),
      bendSpacing: _optionalNum(bend, 'spacing', '$label.bend'),
    );
  }

  /// 验证 metadata.json 结构
  static void _validateMetadata(Map<String, dynamic> metadata) {
    for (final key in const ['\$schema', 'version', 'data']) {
      if (!metadata.containsKey(key)) {
        throw FormatException('Missing $key in metadata');
      }
    }
    final data = _asMap(metadata['data'], 'metadata.data');
    if (!data.containsKey('packName')) {
      throw const FormatException('Missing packName in metadata.data');
    }
    if (!data.containsKey('stickers')) {
      throw const FormatException('Missing stickers in metadata.data');
    }
  }

  /// 验证单包约束
  ///
  /// 归档格式本身是单包结构；若出现 `packs` 列表则额外限制其条目数。
  static void _validatePackCount(
    Map<String, dynamic> metadata,
    Map<String, dynamic> data,
  ) {
    final containers = <String, Map<String, dynamic>>{
      'metadata': metadata,
      'metadata.data': data,
    };
    containers.forEach((label, container) {
      final packs = container['packs'];
      if (packs == null) return;
      if (packs is! List) {
        throw FormatException('$label.packs must be a JSON array');
      }
      if (packs.length > kMaxPacksPerArchive) {
        throw FormatException(
          'Too many sticker packs: ${packs.length} '
          '(limit $kMaxPacksPerArchive)',
        );
      }
    });
  }

  /// 验证 sticker.json 结构
  static void _validateStickerConfig(
    Map<String, dynamic> config,
    String label,
  ) {
    for (final key in const ['\$schema', 'version', 'data']) {
      if (!config.containsKey(key)) {
        throw FormatException('Missing $key in $label');
      }
    }
    final data = _asMap(config['data'], '$label: data');
    if (!data.containsKey('characterId')) {
      throw FormatException('Missing characterId in $label');
    }
    if (!data.containsKey('background')) {
      throw FormatException('Missing background in $label');
    }
    if (!data.containsKey('layers')) {
      throw FormatException('Missing layers in $label');
    }
  }

  /// 校验归档整体规模（条目数与解压总量）
  static void _validateArchiveLimits(Archive archive) {
    final files = archive.files;
    if (files.isEmpty) {
      throw const FormatException('Archive contains no entries');
    }
    if (files.length > kMaxArchiveEntries) {
      throw FormatException(
        'Archive contains too many entries: ${files.length} '
        '(limit $kMaxArchiveEntries)',
      );
    }
    var totalBytes = 0;
    for (final file in files) {
      // Only the size declared in the archive header: reading `content` would
      // decompress the entry and cache it, which is exactly what this limit
      // exists to prevent for an oversized or bomb-shaped archive.
      final size = file.size;
      if (size > 0) {
        totalBytes += size;
      }
      // Fail as soon as the running total is over budget, without walking the
      // rest of the entries.
      if (totalBytes > kMaxArchiveUncompressedBytes) {
        throw FormatException(
          'Archive expands to too many bytes: $totalBytes '
          '(limit $kMaxArchiveUncompressedBytes bytes)',
        );
      }
    }
  }

  /// 读取归档内某个条目并校验体积上限
  static Uint8List _readEntryBytes(
    Archive archive,
    String path,
    int maxBytes,
  ) {
    final file = archive.findFile(path);
    if (file == null) {
      throw FormatException('Missing entry "$path" in archive');
    }
    final content = file.content;
    if (content is! List<int>) {
      throw FormatException('Entry "$path" is not a regular file');
    }
    final bytes = Uint8List.fromList(content);
    if (bytes.length > maxBytes) {
      throw FormatException(
        'Entry "$path" is too large: ${bytes.length} bytes '
        '(limit $maxBytes bytes)',
      );
    }
    return bytes;
  }

  /// 解码 UTF-8 JSON 对象，失败抛出 [FormatException]
  static Map<String, dynamic> _decodeJsonObject(
    Uint8List bytes,
    String label,
  ) {
    String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      throw FormatException('$label is not valid UTF-8 text');
    }
    dynamic decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException catch (e) {
      throw FormatException('$label is not valid JSON: ${e.message}');
    }
    if (decoded is! Map<String, dynamic>) {
      throw FormatException('$label must contain a JSON object');
    }
    return decoded;
  }

  /// 转换为 JSON 对象，类型不匹配抛出 [FormatException]
  static Map<String, dynamic> _asMap(dynamic value, String label) {
    if (value is! Map<String, dynamic>) {
      throw FormatException('$label must be a JSON object');
    }
    return value;
  }

  /// 转换为 JSON 数组，类型不匹配抛出 [FormatException]
  static List<dynamic> _asList(
    dynamic value,
    String label, {
    required bool allowMissing,
  }) {
    if (value == null) {
      if (allowMissing) return const <dynamic>[];
      throw FormatException('$label is missing');
    }
    if (value is! List) {
      throw FormatException('$label must be a JSON array');
    }
    return value;
  }

  /// 读取必需的字符串字段
  static String _requireString(
    Map<String, dynamic> json,
    String key,
    String label, {
    required bool allowEmpty,
  }) {
    final value = json[key];
    if (value == null) {
      throw FormatException('$label.$key is missing');
    }
    if (value is! String) {
      throw FormatException('$label.$key must be a string');
    }
    if (!allowEmpty && value.isEmpty) {
      throw FormatException('$label.$key must not be empty');
    }
    return value;
  }

  /// 读取可选的字符串字段
  static String? _optionalString(
    Map<String, dynamic> json,
    String key,
    String label,
  ) {
    final value = json[key];
    if (value == null) return null;
    if (value is! String) {
      throw FormatException('$label.$key must be a string');
    }
    return value;
  }

  /// 读取必需的数值字段
  static double _requireNum(
    Map<String, dynamic> json,
    String key,
    String label,
  ) {
    final value = json[key];
    if (value == null) {
      throw FormatException('$label.$key is missing');
    }
    if (value is! num) {
      throw FormatException('$label.$key must be a number');
    }
    return value.toDouble();
  }

  /// 读取可选的数值字段（缺失时为 0）
  static double _optionalNum(
    Map<String, dynamic> json,
    String key,
    String label,
  ) {
    final value = json[key];
    if (value == null) return 0.0;
    if (value is! num) {
      throw FormatException('$label.$key must be a number');
    }
    return value.toDouble();
  }

  /// 读取必需的整数字段（接受整数值的 num）
  static int _requireInt(
    Map<String, dynamic> json,
    String key,
    String label,
  ) {
    final value = json[key];
    if (value == null) {
      throw FormatException('$label.$key is missing');
    }
    if (value is int) return value;
    // 仅接受有限且无小数部分的 double（JSON 中 14.0 等价于 14）
    if (value is double && value.isFinite && value == value.truncateToDouble()) {
      return value.toInt();
    }
    throw FormatException('$label.$key must be an integer');
  }

  /// 读取必需的布尔字段
  static bool _requireBool(
    Map<String, dynamic> json,
    String key,
    String label,
  ) {
    final value = json[key];
    if (value == null) {
      throw FormatException('$label.$key is missing');
    }
    if (value is! bool) {
      throw FormatException('$label.$key must be a boolean');
    }
    return value;
  }

  /// 校验贴纸 ID 安全性与长度
  static String _validateStickerId(String id, String label) {
    if (id.isEmpty) {
      throw FormatException('$label must not be empty');
    }
    if (id.length > kMaxStickerIdLength) {
      throw FormatException(
        '$label must not be longer than $kMaxStickerIdLength characters',
      );
    }
    if (!_stickerIdPattern.hasMatch(id)) {
      throw FormatException(
        '$label may only contain letters, digits, "-" and "_": "$id"',
      );
    }
    return id;
  }

  /// 校验图层数量
  static void _validateLayerCount(int count, String label) {
    if (count == 0) {
      throw FormatException('$label must not be empty');
    }
    if (count > kMaxLayersPerSticker) {
      throw FormatException(
        '$label contains too many layers: $count '
        '(limit $kMaxLayersPerSticker)',
      );
    }
  }

  /// 构造贴纸目录：`stickers/<stickerId>`
  static String _buildStickerDir(String stickerId) {
    return '$kStickersDir/${_validateStickerId(stickerId, 'stickerId')}';
  }

  /// 构造贴纸目录内的条目路径：`stickers/<stickerId>/<fileName>`
  ///
  /// [fileName] 必须是经过校验的单片段文件名。
  static String _buildStickerEntryPath(String stickerId, String fileName) {
    final safeFileName = _validateEntryFilename(fileName, 'fileName');
    return '${_buildStickerDir(stickerId)}/$safeFileName';
  }

  /// 校验并规范化归档内的单片段文件名
  static String _validateEntryFilename(String fileName, String label) {
    final normalized = _validateFilePath(fileName, label);
    if (normalized.contains('/')) {
      throw FormatException('$label must not contain directory separators');
    }
    return normalized;
  }

  /// 构造贴纸目录下的条目路径：`stickers/<stickerId>/<relativePath>`
  ///
  /// [relativePath] 必须是经过 [_validateFilePath] 校验的相对路径，
  /// 因此拼接后不可能越出 `stickers/` 目录。
  static String _buildStickerNestedPath(
    String stickerId,
    String relativePath,
  ) {
    final normalized = _validateFilePath(relativePath, 'relativePath');
    return '${_buildStickerDir(stickerId)}/$normalized';
  }

  /// 校验并规范化归档内的相对路径
  ///
  /// 返回统一使用 `/` 作为分隔符的相对路径。拒绝：
  /// - 空路径
  /// - 控制字符（含 NUL）
  /// - 绝对路径（`/foo`、`\foo`）
  /// - 盘符或冒号（`C:\foo`、`C:foo`）
  /// - 任何 `..` / `.` 片段（路径遍历）
  /// - 空片段（`a//b`、`a/`、`a\`）
  /// - 超过 [kMaxPathSegments] 个片段
  static String _validateFilePath(String path, String label) {
    if (path.isEmpty) {
      throw FormatException('$label must not be empty');
    }
    for (final unit in path.codeUnits) {
      if (unit == 0x00 || unit < 0x20 || unit == 0x7f) {
        throw FormatException('$label must not contain control characters');
      }
    }
    final normalized = path.replaceAll('\\', '/');
    if (normalized.startsWith('/')) {
      throw FormatException(
        'Absolute paths are not allowed in $label: "$path"',
      );
    }
    if (normalized.contains(':')) {
      throw FormatException(
        'Drive letters and absolute paths are not allowed in $label: "$path"',
      );
    }
    final segments = normalized.split('/');
    if (segments.length > kMaxPathSegments) {
      throw FormatException(
        '$label has too many path segments: ${segments.length} '
        '(limit $kMaxPathSegments)',
      );
    }
    for (final segment in segments) {
      if (segment.isEmpty) {
        throw FormatException('$label contains an empty path segment: "$path"');
      }
      if (segment == '.') {
        throw FormatException(
          '$label contains a self-referencing path segment: "$path"',
        );
      }
      if (segment == '..') {
        throw FormatException(
          'Path traversal is not allowed in $label: "$path"',
        );
      }
    }
    return segments.join('/');
  }

  /// 将 Color 转换为十六进制字符串（#RRGGBB 或 #AARRGGBB）
  static String _colorToHex(Color color) {
    final a = (color.a * 255.0).round().clamp(0, 255);
    final r = (color.r * 255.0).round().clamp(0, 255);
    final g = (color.g * 255.0).round().clamp(0, 255);
    final b = (color.b * 255.0).round().clamp(0, 255);

    if (a == 255) {
      return '#${r.toRadixString(16).padLeft(2, '0')}'
              '${g.toRadixString(16).padLeft(2, '0')}'
              '${b.toRadixString(16).padLeft(2, '0')}'
          .toUpperCase();
    } else {
      return '#${a.toRadixString(16).padLeft(2, '0')}'
              '${r.toRadixString(16).padLeft(2, '0')}'
              '${g.toRadixString(16).padLeft(2, '0')}'
              '${b.toRadixString(16).padLeft(2, '0')}'
          .toUpperCase();
    }
  }

  /// 将十六进制字符串转换为 Color
  ///
  /// 接受 `#RRGGBB`、`#AARRGGBB`（`#` 可省略），格式非法抛出 [FormatException]。
  static Color _hexToColor(String hex, String label) {
    final value = hex.startsWith('#') ? hex.substring(1) : hex;
    if (!_hexColorPattern.hasMatch(value)) {
      throw FormatException(
        '$label must be a "#RRGGBB" or "#AARRGGBB" color: "$hex"',
      );
    }
    final normalized = value.length == 6 ? 'FF$value' : value;
    return Color(int.parse(normalized, radix: 16));
  }

  /// 编码 JSON 为格式化字符串并校验体积上限
  static Uint8List _encodeJsonPretty(Map<String, dynamic> json, String label) {
    const encoder = JsonEncoder.withIndent('  ');
    final jsonString = encoder.convert(json);
    final bytes = Uint8List.fromList(utf8.encode(jsonString));
    final maxBytes =
        label == kMetadataFile ? kMaxMetadataJsonBytes : kMaxStickerJsonBytes;
    if (bytes.length > maxBytes) {
      throw FormatException(
        '$label is too large: ${bytes.length} bytes (limit $maxBytes bytes)',
      );
    }
    return bytes;
  }
}
