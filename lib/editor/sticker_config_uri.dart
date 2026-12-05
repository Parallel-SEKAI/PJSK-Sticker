import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:pjsk_sticker/editor/sticker_config_payload.dart';
import 'package:pjsk_sticker/sticker.dart';

/// Parses a shared config URI into a payload without touching any editor state.
///
/// Kept free of widgets so the commit boundary can be tested directly: the page
/// only applies the result when this returns, and nothing is mutated when it
/// throws [ConfigParseException].
StickerConfigPayload parseStickerConfigUri(
  Uri uri, {
  required String fallbackCharacter,
  required int fallbackSelectedSticker,
  required List<String> fonts,
}) {
  final queryParams = uri.queryParametersAll;

  final character = queryParams['character']?.first ?? fallbackCharacter;
  final stickerFromUri = int.tryParse(
    queryParams['character_index']?.first ?? '',
  );
  final selectedSticker = stickerFromUri ?? fallbackSelectedSticker;

  final layersJson = queryParams['layers_json']?.first;
  if (layersJson != null) {
    final List<TextLayer> layers;
    try {
      final dynamic decoded = jsonDecode(layersJson);
      if (decoded is! List || decoded.isEmpty) {
        throw const ConfigParseException(
          'layers_json must be a non-empty list',
        );
      }
      layers = [
        for (final item in decoded)
          if (item is Map<String, dynamic>)
            TextLayer.fromJson(item)
          else
            throw const ConfigParseException(
              'each layer in layers_json must be an object',
            ),
      ];
    } on FormatException catch (error) {
      throw ConfigParseException('Invalid layers_json: ${error.message}');
    }
    return StickerConfigPayload(
      character: character,
      selectedSticker: selectedSticker,
      layers: layers,
    );
  }

  // Legacy single-layer parameters.
  final content = queryParams['text']?.first ?? 'わんだほーい';
  final fontSize =
      double.tryParse(queryParams['font_size']?.first ?? '') ?? 42;
  final edgeSize = int.tryParse(queryParams['stroke_width']?.first ?? '') ?? 4;
  final lean =
      double.tryParse(queryParams['rotation_angle']?.first ?? '') ?? 15;
  var pos = const Offset(20, 10);
  if (queryParams['position']?.length == 2) {
    pos = Offset(
      double.tryParse(queryParams['position']![0]) ?? 20,
      double.tryParse(queryParams['position']![1]) ?? 10,
    );
  }
  var font = 0;
  String? fontName;
  if (queryParams['font_path'] != null) {
    final requested = queryParams['font_path']!.first;
    final fontIndex = fonts.indexOf(requested);
    if (fontIndex != -1) font = fontIndex;
    // Keep the requested name even when it is not installed here: renderers
    // resolve it per device, falling back to the system font when missing.
    fontName = requested;
  }
  var useCustomColor = false;
  var customColor = const Color(0xFFDDAACC);
  if (queryParams['text_color']?.length == 3) {
    final r = int.tryParse(queryParams['text_color']![0]) ?? 221;
    final g = int.tryParse(queryParams['text_color']![1]) ?? 170;
    final b = int.tryParse(queryParams['text_color']![2]) ?? 204;
    useCustomColor = true;
    customColor = Color.fromARGB(255, r, g, b);
  }

  return StickerConfigPayload(
    character: character,
    selectedSticker: selectedSticker,
    layers: [
      TextLayer(
        content: content,
        fontSize: fontSize,
        edgeSize: edgeSize,
        lean: lean,
        pos: pos,
        font: font,
        fontName: fontName,
        useCustomColor: useCustomColor,
        customColor: customColor,
      ).sanitized(),
    ],
  );
}
