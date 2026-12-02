import "dart:ui" as ui;

import "package:flutter/foundation.dart";
import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:pjsk_sticker/font_manager.dart";
import "package:pjsk_sticker/image_text_overlay.dart";
import "package:pjsk_sticker/sticker_catalog.dart";

class TextLayer {
  final String id;
  String content;
  Offset pos;
  double lean;
  double fontSize;
  int edgeSize;
  int font;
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
      curvature = (json['bc'] ?? json['bendCurvature'] ?? 0.0).toDouble();
    } else if (json.containsKey('br') || json.containsKey('bendRadius')) {
      // 兼容旧半径字段：radius == 0 => 0，否则 1.0 / radius
      final radius = (json['br'] ?? json['bendRadius'] ?? 0.0).toDouble();
      curvature = (radius == 0.0) ? 0.0 : (1.0 / radius);
    } else {
      curvature = 0.0;
    }

    return TextLayer(
      id: json['i'] ?? json['id'],
      content: json['c'] ?? json['content'] ?? "",
      pos: Offset(
        (json['x'] ?? json['pos_x'] ?? 20).toDouble(),
        (json['y'] ?? json['pos_y'] ?? 10).toDouble(),
      ),
      lean: (json['r'] ?? json['lean'] ?? 15).toDouble(),
      fontSize: (json['s'] ?? json['fontSize'] ?? 50).toDouble(),
      edgeSize: json['e'] ?? json['edgeSize'] ?? 4,
      font: json['f'] ?? json['font'] ?? 1,
      useCustomColor: json['u'] ?? json['useCustomColor'] ?? false,
      customColor: Color(json['clr'] ?? json['customColor'] ?? 0xFFDDAACC),
      opacity: (json['o'] ?? json['to'] ?? 1.0).toDouble(),
      visible: json['v'] ?? json['visible'] ?? true,
      locked: json['l'] ?? json['locked'] ?? false,
      bendCurvature: curvature,
      bendSpacing: (json['bs'] ?? json['bendSpacing'] ?? 0.0).toDouble(),
    );
  }

  TextLayer copyWith({
    String? content,
    Offset? pos,
    double? lean,
    double? fontSize,
    int? edgeSize,
    int? font,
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
  static final Map<String, Uint8List> _imageCache = {};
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
    String characterName = "";
    if (customImageBytes != null) {
      // 验证自定义图片是否可解码
      try {
        final codec = await ui.instantiateImageCodec(customImageBytes);
        final frame = await codec.getNextFrame();
        frame.image.dispose();
        codec.dispose();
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

      if (!_imageCache.containsKey(charPath)) {
        // 内存管理：缓存超过 30 张图片时移除最旧的一张 (FIFO)
        if (_imageCache.length >= 30) {
          _imageCache.remove(_imageCache.keys.first);
        }

        try {
          final bgImageData = await rootBundle.load(charPath);
          _imageCache[charPath] = bgImageData.buffer.asUint8List();
        } catch (e) {
          if (kDebugMode) print("Error loading image $charPath: $e");
          // 如果特定编号失败，回退到 1.png
          try {
            final fallbackPath =
                "assets/characters/$characterName/${characterName}1.png";
            final bgImageData = await rootBundle.load(fallbackPath);
            _imageCache[charPath] = bgImageData.buffer.asUint8List();
          } catch (e2) {
            // 极致回退
            final bgImageData = await rootBundle.load(
              "assets/characters/miku/miku1.png",
            );
            _imageCache[charPath] = bgImageData.buffer.asUint8List();
          }
        }
      }
      bgImageBytes = _imageCache[charPath]!;
    }

    // 4. 预加载所有需要的字体（带缓存）
    final availableFonts = fonts;
    for (var layer in layers) {
      if (availableFonts.isEmpty) break;
      final int fontIndex = layer.font.clamp(0, availableFonts.length - 1);
      final String fontName = availableFonts[fontIndex];
      if (fontName == FontManager.systemFontName) continue;
      if (!_fontCache.containsKey(fontName)) {
        try {
          final bytes = await FontManager.instance.loadFontBytes(fontName);
          if (bytes != null && bytes.isNotEmpty) {
            _fontCache[fontName] = bytes;
          }
        } catch (e) {
          if (kDebugMode) print("Error loading font $fontName: $e");
        }
      }
    }

    // 5. 准备渲染层（过滤不可见的图层）
    List<TextOverlayLayer> renderLayers =
        layers.where((l) => l.visible).map((l) {
          String fontName = '';
          Uint8List fontBytes = Uint8List(0);
          if (availableFonts.isNotEmpty) {
            final int fontIndex = l.font.clamp(0, availableFonts.length - 1);
            final selected = availableFonts[fontIndex];
            if (selected != FontManager.systemFontName) {
              fontName = selected;
              fontBytes = _fontCache[fontName] ?? Uint8List(0);
            }
          }
          return TextOverlayLayer(
            content: l.content,
            fontFamilyName: fontName,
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
    return ImageTextOverlay.generateStickerFromBytes(
      imageBytes: bgImageBytes,
      layers: renderLayers,
    );
  }
}
