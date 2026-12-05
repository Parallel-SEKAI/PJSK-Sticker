import "dart:ui" as ui;

import "package:flutter/foundation.dart";
import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:pjsk_sticker/font_manager.dart";
import "package:pjsk_sticker/image_text_overlay.dart";
import "package:pjsk_sticker/sticker_catalog.dart";
import "package:pjsk_sticker/sticker_image_cache.dart";

class TextLayer {
  final String id;
  String content;
  Offset pos;
  double lean;
  double fontSize;
  int edgeSize;
  int font;

  /// The font this layer was created with, by name.
  ///
  /// [font] is a position in the currently installed font list and shifts as
  /// fonts are added or removed; the name survives those changes and travels
  /// across devices. New layers get it set when the user picks a font.
  String? fontName;
  bool useCustomColor;
  Color customColor;
  double opacity;
  bool visible;
  bool locked;
  double bendCurvature;
  double bendSpacing;

  TextLayer({
    String? id,
    required this.content,
    this.pos = const Offset(20, 10),
    this.lean = 15,
    this.fontSize = 50,
    this.edgeSize = 4,
    this.font = 1,
    this.fontName,
    this.useCustomColor = false,
    this.customColor = const Color(0xFFDDAACC),
    this.opacity = 1.0,
    this.visible = true,
    this.locked = false,
    this.bendCurvature = 0.0,
    this.bendSpacing = 0.0,
  }) : id = id ?? DateTime.now().microsecondsSinceEpoch.toString();

  Map<String, dynamic> toJson() => {
    'i': id,
    'c': content,
    'x': pos.dx,
    'y': pos.dy,
    'r': lean,
    's': fontSize,
    'e': edgeSize,
    'f': font,
    // The stable reference: list positions shift when fonts are added or
    // removed, or on another device with a different install order.
    if (fontName != null) 'fn': fontName,
    'u': useCustomColor,
    'clr': customColor.toARGB32(),
    'o': opacity,
    'v': visible,
    'l': locked,
    'bc': bendCurvature,
    'bs': bendSpacing,
  };

  factory TextLayer.fromJson(Map<String, dynamic> json) {
    // 读取曲率：优先读取新字段 bc/bendCurvature
    double curvature;
    if (json.containsKey('bc') || json.containsKey('bendCurvature')) {
      curvature = _readDouble(json, 'bc', 'bendCurvature', fallback: 0.0);
    } else if (json.containsKey('br') || json.containsKey('bendRadius')) {
      // 兼容旧半径字段：radius == 0 => 0，否则 1.0 / radius
      final radius = _readDouble(json, 'br', 'bendRadius', fallback: 0.0);
      curvature = (radius == 0.0) ? 0.0 : (1.0 / radius);
    } else {
      curvature = 0.0;
    }

    return TextLayer(
      id: _readString(json, 'i', 'id'),
      content: _readString(json, 'c', 'content', fallback: '') ?? '',
      pos: Offset(
        _readDouble(json, 'x', 'pos_x', fallback: 20),
        _readDouble(json, 'y', 'pos_y', fallback: 10),
      ),
      lean: _readDouble(json, 'r', 'lean', fallback: 15),
      fontSize: _readDouble(json, 's', 'fontSize', fallback: 50),
      edgeSize: _readInt(json, 'e', 'edgeSize', fallback: 4),
      font: _readInt(json, 'f', 'font', fallback: 1),
      useCustomColor: _readBool(
        json,
        'u',
        'useCustomColor',
        fallback: false,
      ),
      customColor: Color(
        _readInt(json, 'clr', 'customColor', fallback: 0xFFDDAACC),
      ),
      opacity: _readDouble(json, 'o', 'to', fallback: 1.0),
      visible: _readBool(json, 'v', 'visible', fallback: true),
      locked: _readBool(json, 'l', 'locked', fallback: false),
      bendCurvature: curvature,
      bendSpacing: _readDouble(json, 'bs', 'bendSpacing', fallback: 0.0),
      fontName: _readString(json, 'fn', 'fontName'),
    ).sanitized();
  }

  /// Resolves which entry of [availableFonts] this layer should use.
  ///
  /// The stored name wins when the font is installed, so deleting other fonts
  /// or opening the config on another device keeps the right typeface. The
  /// legacy index is only a fallback, and a completely unknown font falls back
  /// to the system default rather than silently switching typefaces.
  int resolveFontIndex(List<String> availableFonts) {
    if (availableFonts.isEmpty) return 0;
    final name = fontName;
    if (name != null) {
      final byName = availableFonts.indexOf(name);
      if (byName != -1) return byName;
    }
    if (fontName != null) {
      // Named but missing: the font was uninstalled. Do not let a stale index
      // pick an arbitrary typeface — use the system default.
      return 0;
    }
    return font.clamp(0, availableFonts.length - 1);
  }

  /// Returns a copy with values clamped to the ranges the renderer supports.
  ///
  /// Configs can come from older builds, other devices or hand-edited archives,
  /// so a layer may carry values that would otherwise produce invisible text or
  /// crash the layout maths.
  TextLayer sanitized() {
    TextLayer layer = this;
    if (!layer.pos.dx.isFinite || !layer.pos.dy.isFinite) {
      layer = layer.copyWith(pos: const Offset(20, 10));
    }
    if (!layer.lean.isFinite) layer = layer.copyWith(lean: 15);
    if (!layer.fontSize.isFinite) {
      layer = layer.copyWith(fontSize: 50);
    } else if (layer.fontSize < 0) {
      layer = layer.copyWith(fontSize: 0);
    }
    if (!layer.opacity.isFinite) {
      layer = layer.copyWith(opacity: 1.0);
    } else if (layer.opacity < 0 || layer.opacity > 1) {
      layer = layer.copyWith(opacity: layer.opacity.clamp(0.0, 1.0));
    }
    if (layer.edgeSize < 0) layer = layer.copyWith(edgeSize: 0);
    if (layer.font < 0) layer = layer.copyWith(font: 0);
    if (!layer.bendCurvature.isFinite) {
      layer = layer.copyWith(bendCurvature: 0.0);
    }
    if (!layer.bendSpacing.isFinite) {
      layer = layer.copyWith(bendSpacing: 0.0);
    }
    return layer;
  }

  static String? _readString(
    Map<String, dynamic> json,
    String shortKey,
    String longKey, {
    String? fallback,
  }) {
    final value = json[shortKey] ?? json[longKey] ?? fallback;
    if (value == null) return null;
    if (value is! String) {
      throw FormatException(
        'layer field "$shortKey" must be a string, got ${value.runtimeType}',
      );
    }
    return value;
  }

  static double _readDouble(
    Map<String, dynamic> json,
    String shortKey,
    String longKey, {
    required double fallback,
  }) {
    final value = json[shortKey] ?? json[longKey];
    if (value == null) return fallback;
    if (value is num) {
      final double result = value.toDouble();
      // Non-finite values would poison the layout maths; treat them as absent.
      return result.isFinite ? result : fallback;
    }
    throw FormatException(
      'layer field "$shortKey" must be a number, got ${value.runtimeType}',
    );
  }

  static int _readInt(
    Map<String, dynamic> json,
    String shortKey,
    String longKey, {
    required int fallback,
  }) {
    final value = json[shortKey] ?? json[longKey];
    if (value == null) return fallback;
    if (value is int) return value;
    if (value is num && value.isFinite && value == value.truncateToDouble()) {
      return value.toInt();
    }
    throw FormatException(
      'layer field "$shortKey" must be an integer, got ${value.runtimeType}',
    );
  }

  static bool _readBool(
    Map<String, dynamic> json,
    String shortKey,
    String longKey, {
    required bool fallback,
  }) {
    final value = json[shortKey] ?? json[longKey];
    if (value == null) return fallback;
    if (value is bool) return value;
    throw FormatException(
      'layer field "$shortKey" must be a bool, got ${value.runtimeType}',
    );
  }

  TextLayer copyWith({
    String? content,
    Offset? pos,
    double? lean,
    double? fontSize,
    int? edgeSize,
    int? font,
    String? fontName,
    bool? useCustomColor,
    Color? customColor,
    double? opacity,
    bool? visible,
    bool? locked,
    double? bendCurvature,
    double? bendSpacing,
  }) => TextLayer(
    id: id,
    content: content ?? this.content,
    pos: pos ?? this.pos,
    lean: lean ?? this.lean,
    fontSize: fontSize ?? this.fontSize,
    edgeSize: edgeSize ?? this.edgeSize,
    font: font ?? this.font,
    fontName: fontName ?? this.fontName,
    useCustomColor: useCustomColor ?? this.useCustomColor,
    customColor: customColor ?? this.customColor,
    opacity: opacity ?? this.opacity,
    visible: visible ?? this.visible,
    locked: locked ?? this.locked,
    bendCurvature: bendCurvature ?? this.bendCurvature,
    bendSpacing: bendSpacing ?? this.bendSpacing,
  );
}

class PjskGenerator {
  /// Bundled sticker bytes, bounded and de-duplicating concurrent loads.
  ///
  /// Loads fall back the same way the generator always has: a missing sticker
  /// number resolves to that character's first sticker, and any failure after
  /// that resolves to Miku's first sticker.
  static final StickerImageCache _imageCache = StickerImageCache(
    load: (key) => _loadBundledSticker(key),
  );

  static Future<Uint8List> _loadBundledSticker(String assetPath) async {
    try {
      final data = await rootBundle.load(assetPath);
      return data.buffer.asUint8List();
    } catch (error) {
      if (kDebugMode) print("Error loading image $assetPath: $error");
      // assets/characters/<id>/<id><n>.png -> assets/characters/<id>/<id>1.png
      final segments = assetPath.split('/');
      if (segments.length >= 2) {
        final character = segments[segments.length - 2];
        try {
          final data = await rootBundle.load(
            "assets/characters/$character/${character}1.png",
          );
          return data.buffer.asUint8List();
        } catch (_) {
          // Fall through to the ultimate fallback below.
        }
      }
      final data = await rootBundle.load(StickerCatalog.defaultSticker.assetPath);
      return data.buffer.asUint8List();
    }
  }

  static final Map<String, Uint8List> _fontCache = {};

  static final List<String> groups = StickerCatalog.groups;
  static final Map<String, Color> groupColor = StickerCatalog.groupColors;
  static final Map<String, List<String>> groupMembers = Map.unmodifiable({
    for (final group in groups)
      group: List<String>.unmodifiable(
        StickerCatalog.charactersInGroup(group)!.map((c) => c.displayName),
      ),
  });
  static final Map<String, String> characterMap = Map.unmodifiable({
    for (final group in groups)
      for (final c in StickerCatalog.charactersInGroup(group)!)
        c.displayName: c.id,
  });
  static final Map<String, Color> characterColor = Map.unmodifiable({
    for (final c in StickerCatalog.characters) c.id: c.color,
  });
  static final Map<String, int> characterLen = Map.unmodifiable({
    for (final c in StickerCatalog.characters) c.id: c.stickerCount,
  });
  static final List<String> characterList = List.unmodifiable(characterLen.keys);

  // Preserve the legacy map order and filename-sorted picker order.
  static final Map<String, List<String>> characterStickers = Map.unmodifiable({
    for (final id in [...characterList.where((id) => id != 'haruka'), 'haruka'])
      id: _sortedStickerFileNames(StickerCatalog.character(id)!),
  });

  static List<String> _sortedStickerFileNames(StickerCharacter character) {
    return List.unmodifiable([
      for (var number = 1; number <= character.stickerCount; number++)
        character.sticker(number)!.fileName,
    ]..sort());
  }

  static List<String> get fonts => FontManager.instance.availableFontNames;

  /// 清理所有静态缓存（图片和字体）
  static void clearCache() {
    _imageCache.clear();
    _fontCache.clear();
  }

  static Future<Uint8List> pjsk({
    required List<TextLayer> layers,
    String character = "",
    Uint8List? customImageBytes,
  }) async {
    // 确定背景图片
    Uint8List bgImageBytes;
    // A validated custom image is decoded once and handed to the renderer, so
    // the bytes are never decoded twice for a single export.
    ui.Image? decodedCustomImage;
    String characterName = "";
    if (customImageBytes != null) {
      try {
        final codec = await ui.instantiateImageCodec(customImageBytes);
        try {
          final frame = await codec.getNextFrame();
          decodedCustomImage = frame.image;
        } finally {
          codec.dispose();
        }
        bgImageBytes = customImageBytes;
      } catch (e) {
        if (kDebugMode) {
          print("Invalid custom image, falling back to default: $e");
        }
        // 回退到 miku1
        final bgImageData = await rootBundle.load(
          "assets/characters/miku/miku1.png",
        );
        bgImageBytes = bgImageData.buffer.asUint8List();
      }
    } else {
      // 1. 确定角色名称
      characterName = character.toLowerCase().replaceAll(RegExp(r"[^a-z]"), "");

      // 如果角色不在列表中，随机选一个或默认用 miku
      if (!characterList.contains(characterName)) {
        characterName = "miku";
      }

      // 2. 确定角色贴纸编号
      int charNum =
          int.tryParse(character.replaceAll(RegExp(r"[^0-9]"), "")) ?? 1;
      final int maxNum = characterLen[characterName] ?? 1;
      if (charNum < 1 || charNum > maxNum) {
        charNum = 1;
      }

      // 3. 确定背景图片路径并从缓存加载
      final String charPath =
          "assets/characters/$characterName/$characterName$charNum.png";

      // The cache bounds itself and de-duplicates concurrent loads, so a burst
      // of renders cannot over-fill it or decode the same asset twice.
      bgImageBytes = await _imageCache.getBytes(charPath);
    }

    // 4. 预加载所有需要的字体（带缓存）
    final availableFonts = fonts;
    for (var layer in layers) {
      if (availableFonts.isEmpty) break;
      final int fontIndex = layer.resolveFontIndex(availableFonts);
      final String resolvedName = availableFonts[fontIndex];
      if (resolvedName == FontManager.systemFontName) continue;
      if (!_fontCache.containsKey(resolvedName)) {
        try {
          final bytes = await FontManager.instance.loadFontBytes(resolvedName);
          if (bytes != null && bytes.isNotEmpty) {
            _fontCache[resolvedName] = bytes;
          }
        } catch (e) {
          if (kDebugMode) print("Error loading font $resolvedName: $e");
        }
      }
    }

    // 5. 准备渲染层（过滤不可见的图层）
    List<TextOverlayLayer> renderLayers =
        layers.where((l) => l.visible).map((l) {
          String resolvedFontName = '';
          Uint8List fontBytes = Uint8List(0);
          if (availableFonts.isNotEmpty) {
            final int fontIndex = l.resolveFontIndex(availableFonts);
            final selected = availableFonts[fontIndex];
            if (selected != FontManager.systemFontName) {
              resolvedFontName = selected;
              fontBytes = _fontCache[resolvedFontName] ?? Uint8List(0);
            }
          }
          return TextOverlayLayer(
            content: l.content,
            fontFamilyName: resolvedFontName,
            fontBytes: fontBytes,
            pos: l.pos,
            lean: l.lean,
            fontSize: l.fontSize,
            edgeSize: l.edgeSize,
            color:
                l.useCustomColor
                    ? l.customColor
                    : (characterColor[characterName] ?? Colors.pink),
            opacity: l.opacity,
            bendCurvature: l.bendCurvature,
            bendSpacing: l.bendSpacing,
          );
        }).toList();

    // 6. 调用核心函数进行图片合成
    if (decodedCustomImage != null) {
      // Ownership of the decoded image transfers to the renderer.
      return ImageTextOverlay.generateStickerFromImage(
        background: decodedCustomImage,
        layers: renderLayers,
      );
    }
    return ImageTextOverlay.generateStickerFromBytes(
      imageBytes: bgImageBytes,
      layers: renderLayers,
    );
  }
}
