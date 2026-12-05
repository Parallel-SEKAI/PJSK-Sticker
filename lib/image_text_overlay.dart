import "dart:math";
import "dart:ui" as ui;
import "package:flutter/foundation.dart";
import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:pjsk_sticker/font_manager.dart";

class TextOverlayLayer {
  final String content;
  final String fontFamilyName;
  final Uint8List fontBytes;
  final Offset pos;
  final double lean;
  final double fontSize;
  final int edgeSize;
  final Color color;
  final double opacity;
  final double bendCurvature;
  final double bendSpacing;

  TextOverlayLayer({
    required this.content,
    required this.fontFamilyName,
    required this.fontBytes,
    required this.pos,
    required this.lean,
    required this.fontSize,
    required this.edgeSize,
    required this.color,
    this.opacity = 1.0,
    this.bendCurvature = 0.0,
    this.bendSpacing = 0.0,
  });
}

class ImageTextOverlay {
  static final Map<String, Future<void>> _fontLoadFutures = {};
  static final Set<String> _loadedFonts = {};

  static Future<Uint8List> generateStickerFromBytes({
    required Uint8List imageBytes,
    required List<TextOverlayLayer> layers,
    bool disposeImage = true,
  }) async {
    final bgImage = await _decodeImageFromBytes(imageBytes);
    return _render(bgImage, layers, disposeImage: disposeImage);
  }

  /// Renders onto an already decoded background.
  ///
  /// Callers that have already decoded the image (for example to validate a
  /// user-supplied one) pass it here instead of encoding and decoding again.
  /// Ownership transfers to this method when [disposeImage] is true.
  static Future<Uint8List> generateStickerFromImage({
    required ui.Image background,
    required List<TextOverlayLayer> layers,
    bool disposeImage = true,
  }) {
    return _render(background, layers, disposeImage: disposeImage);
  }

  static Future<Uint8List> _render(
    ui.Image bgImage,
    List<TextOverlayLayer> layers, {
    required bool disposeImage,
  }) async {
    // Everything created below owns native memory; release it on both the
    // success and the failure path, otherwise repeated renders leak.
    ui.Image? composited;
    try {
      // 预加载所有唯一的字体
      final Map<String, Uint8List> uniqueFonts = {};
      for (var layer in layers) {
        if (layer.fontBytes.isNotEmpty) {
          uniqueFonts[layer.fontFamilyName] = layer.fontBytes;
        }
      }

      for (var entry in uniqueFonts.entries) {
        await _loadFontFromBytes(entry.value, entry.key);
      }

      final textPainters = <TextPainter>[];
      for (var layer in layers) {
        final textPainter = await _createTextPainter(
          content: layer.content,
          fontSize: layer.fontSize,
          edgeSize: layer.edgeSize,
          fontFamilyName: layer.fontFamilyName,
          color: layer.color,
          letterSpacing: layer.bendSpacing,
        );
        textPainters.add(textPainter);
      }

      composited = await _compositeImages(bgImage, textPainters, layers);
      final byteData = await composited.toByteData(
        format: ui.ImageByteFormat.png,
      );
      if (byteData == null) {
        throw StateError('Could not encode the composited image as PNG');
      }
      return byteData.buffer.asUint8List();
    } finally {
      composited?.dispose();
      if (disposeImage) bgImage.dispose();
    }
  }

  static Future<ui.Image> _decodeImageFromBytes(Uint8List imageData) async {
    return decodeImageFromList(imageData);
  }

  static Future<void> _loadFontFromBytes(
    Uint8List fontBytes,
    String fontFamilyName,
  ) async {
    // 如果已经被 FontManager 或本类注册过，跳过
    if (_loadedFonts.contains(fontFamilyName)) return;
    if (FontManager.instance.isFontRegistered(fontFamilyName)) {
      _loadedFonts.add(fontFamilyName);
      return;
    }

    if (_fontLoadFutures.containsKey(fontFamilyName)) {
      return _fontLoadFutures[fontFamilyName];
    }

    final future = Future(() async {
      try {
        final byteData = ByteData.view(
          fontBytes.buffer,
          fontBytes.offsetInBytes,
          fontBytes.lengthInBytes,
        );
        final fontProvider = FontLoader(fontFamilyName)
          ..addFont(Future.value(byteData));
        await fontProvider.load();
        _loadedFonts.add(fontFamilyName);
      } finally {
        _fontLoadFutures.remove(fontFamilyName);
      }
    });

    _fontLoadFutures[fontFamilyName] = future;
    return future;
  }

  /// 创建统一的 TextStyle，用于整体文字和单字符文字
  static TextStyle _buildTextStyle({
    required String fontFamilyName,
    required double fontSize,
    required int edgeSize,
    required Color color,
    double? letterSpacing,
  }) {
    return TextStyle(
      fontFamily: fontFamilyName,
      fontSize: fontSize,
      color: color,
      letterSpacing: letterSpacing,
      // No stroke requested means no shadow layers: building 360 of them would
      // be pure overhead on the hot path, which runs per glyph when bent.
      shadows:
          edgeSize <= 0
              ? null
              : getOffsets(360)
                    .map(
                      (offset) => Shadow(
                        color: Colors.white,
                        offset: offset * edgeSize.toDouble(),
                        blurRadius: 0,
                      ),
                    )
                    .toList(),
    );
  }

  /// 创建单字符 TextPainter，用于弯曲文字绘制
  static TextPainter _createSingleCharPainter({
    required String char,
    required String fontFamilyName,
    required double fontSize,
    required int edgeSize,
    required Color color,
  }) {
    final textStyle = _buildTextStyle(
      fontFamilyName: fontFamilyName,
      fontSize: fontSize,
      edgeSize: edgeSize,
      color: color,
      letterSpacing: null,
    );
    final painter = TextPainter(
      text: TextSpan(text: char, style: textStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    return painter;
  }

  static Future<TextPainter> _createTextPainter({
    required String content,
    required double fontSize,
    required int edgeSize,
    required String fontFamilyName,
    required Color color,
    double? letterSpacing,
  }) async {
    final textStyle = _buildTextStyle(
      fontFamilyName: fontFamilyName,
      fontSize: fontSize,
      edgeSize: edgeSize,
      color: color,
      letterSpacing: letterSpacing,
    );

    final lines = content.split("\n");
    double maxWidth = 0;

    for (final line in lines) {
      final textSpan = TextSpan(text: line, style: textStyle);
      final textPainter = TextPainter(
        text: textSpan,
        textDirection: TextDirection.ltr,
      )..layout();
      maxWidth = maxWidth > textPainter.width ? maxWidth : textPainter.width;
    }

    final painter = TextPainter(
      text: TextSpan(text: content, style: textStyle),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout(maxWidth: maxWidth);

    return painter;
  }

  static Future<ui.Image> _compositeImages(
    ui.Image bgImage,
    List<TextPainter> textPainters,
    List<TextOverlayLayer> layers,
  ) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    canvas.drawImage(bgImage, Offset.zero, Paint());

    for (int i = 0; i < textPainters.length; i++) {
      final textPainter = textPainters[i];
      final layer = layers[i];

canvas.save();

      // Group opacity needs an offscreen layer, but a fully opaque layer does
      // not — skipping saveLayer there avoids a buffer allocation per layer.
      final needsLayer = layer.opacity < 1.0;
      if (needsLayer) {
        final paint =
            Paint()..color = Color.fromRGBO(255, 255, 255, layer.opacity);
        canvas.saveLayer(null, paint);
      }

      // 1. 先位移到目标位置（基于原始坐标系，不受旋转影响）
      canvas.translate(layer.pos.dx, layer.pos.dy);

      // 直排和弯排都绕未弯曲的文字块中心旋转。
      final textCenter = textPainter.size.center(Offset.zero);
      canvas.translate(textCenter.dx, textCenter.dy);
      canvas.rotate(-layer.lean * pi / 180);
      canvas.translate(-textCenter.dx, -textCenter.dy);

      if (layer.bendCurvature.abs() > 1e-6) {
        _drawCurvedText(canvas: canvas, layer: layer, textPainter: textPainter);
      } else {
        textPainter.paint(canvas, Offset.zero);
      }

      if (needsLayer) canvas.restore(); // 恢复 saveLayer
      canvas.restore(); // 恢复 save
    }

    final picture = recorder.endRecording();
    try {
      return await picture.toImage(bgImage.width, bgImage.height);
    } finally {
      // The picture holds a recorded display list of its own.
      picture.dispose();
    }
  }

  /// 绘制曲率模式文字
  static void _drawCurvedText({
    required Canvas canvas,
    required TextOverlayLayer layer,
    required TextPainter textPainter,
  }) {
    final circleCenter = calculateCircleCenter(
      bendCurvature: layer.bendCurvature,
      textWidth: textPainter.width,
      textHeight: textPainter.height,
    );
    final lines = layer.content.split("\n");
    final lineHeight = textPainter.height / lines.length;

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.isEmpty) continue;

      // 使用原始行号，确保空行仍占用高度。
      final lineCenterY = lineHeight * (i + 0.5);
      final lineSignedRadius = circleCenter.dy - lineCenterY;

      // Split into grapheme clusters so combining marks, variation selectors and
      // ZWJ emoji stay whole; rune-splitting would scatter their pieces.
      final chars = line.characters.map((c) => c.toString()).toList();

      // 测量每个字符的宽度和高度
      final charPainters = <TextPainter>[];
      for (final char in chars) {
        charPainters.add(
          _createSingleCharPainter(
            char: char,
            fontFamilyName: layer.fontFamilyName,
            fontSize: layer.fontSize,
            edgeSize: layer.edgeSize,
            color: layer.color,
          ),
        );
      }

      // 限制负间距，避免后一个字符的起点倒退。
      final advances = [
        for (int j = 0; j < charPainters.length; j++)
          charPainters[j].width +
              (j == charPainters.length - 1
                  ? 0.0
                  : max(layer.bendSpacing, -charPainters[j].width * 0.8)),
      ];
      double arcCursor = -advances.reduce((a, b) => a + b) / 2;

      for (int j = 0; j < charPainters.length; j++) {
        final charPainter = charPainters[j];
        final layout = calculateCharLayout(
          circleCenter: circleCenter,
          lineSignedRadius: lineSignedRadius,
          charArcCenter: arcCursor + charPainter.width / 2,
          charWidth: charPainter.width,
          charHeight: charPainter.height,
        );

        canvas.save();
        canvas.translate(layout.anchor.dx, layout.anchor.dy);
        canvas.rotate(layout.rotation);
        charPainter.paint(canvas, layout.paintOffset);
        canvas.restore();

        arcCursor += advances[j];
      }
    }
  }

  static List<Offset> getOffsets(int precision) {
    assert(precision > 0);
    List<Offset> offsets = [];
    for (int i = 0; i < precision; i++) {
      final angle = 2 * pi * i / precision;
      final x = cos(angle);
      final y = sin(angle);
      offsets.add(Offset(x, y));
    }
    return offsets;
  }

  /// 测试辅助：计算曲率模式的圆心
  @visibleForTesting
  static Offset calculateCircleCenter({
    required double bendCurvature,
    required double textWidth,
    required double textHeight,
  }) {
    final signedRadius = 1.0 / bendCurvature;
    return Offset(textWidth / 2, textHeight / 2 + signedRadius);
  }

  /// 字符中心贴合圆弧，曲率趋于零时回到该行的直排中心线。
  @visibleForTesting
  static CharLayoutInfo calculateCharLayout({
    required Offset circleCenter,
    required double lineSignedRadius,
    required double charArcCenter,
    required double charWidth,
    required double charHeight,
  }) {
    // 保护最小半径，保留当前行的弯曲方向。
    const minRadius = 20.0;
    final lineRadius =
        lineSignedRadius.abs() < minRadius
            ? (lineSignedRadius >= 0 ? minRadius : -minRadius)
            : lineSignedRadius;
    final rotation = charArcCenter / lineRadius;

    return CharLayoutInfo(
      anchor: Offset(
        circleCenter.dx + lineRadius * sin(rotation),
        circleCenter.dy - lineRadius * cos(rotation),
      ),
      paintOffset: Offset(-charWidth / 2, -charHeight / 2),
      rotation: rotation,
    );
  }
}

/// 字符中心在圆弧上的位置，以及沿切线绘制所需的局部变换。
@visibleForTesting
class CharLayoutInfo {
  final Offset anchor;
  final Offset paintOffset;
  final double rotation;

  const CharLayoutInfo({
    required this.anchor,
    required this.paintOffset,
    required this.rotation,
  });
}
