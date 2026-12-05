import 'package:flutter/foundation.dart';
import 'package:pjsk_sticker/sticker.dart';

/// An immutable snapshot of everything that defines the sticker being edited.
///
/// The editor keeps mutable state so widgets can bind to it cheaply, but
/// rendering, persistence and export must never read that mutable state across
/// an `await`. Take a [StickerDraft] first and work from the snapshot.
@immutable
class StickerDraft {
  StickerDraft({
    required this.character,
    required this.selectedGroup,
    required this.selectedCharacter,
    required this.selectedSticker,
    required this.customBackgroundPath,
    required List<TextLayer> layers,
    required this.currentLayerId,
  }) : layers = List<TextLayer>.unmodifiable(
         layers.map((layer) => layer.copyWith()),
       );

  /// Character selection as stored by the editor (may be a group, a localized
  /// display name, a character id or [randomMarker]).
  final String character;
  final String? selectedGroup;
  final String? selectedCharacter;
  final int selectedSticker;
  final String? customBackgroundPath;

  /// Deep copy of the layers; mutating the editor's list cannot affect it.
  final List<TextLayer> layers;
  final String? currentLayerId;

  static const String randomMarker = '__random__';

  /// A resolved, non-random character id, or `null` when nothing is selected.
  String? get resolvedCharacterId =>
      character.isEmpty || character == randomMarker ? null : character;

  bool get isRandom => character == randomMarker;

  /// The layer the user is editing, or the first layer as a fallback.
  TextLayer? get currentLayer {
    if (layers.isEmpty) return null;
    for (final layer in layers) {
      if (layer.id == currentLayerId) return layer;
    }
    return layers.first;
  }

  /// The layers that actually contribute pixels, in paint order.
  List<TextLayer> get visibleLayers =>
      layers.where((layer) => layer.visible).toList(growable: false);

  /// A stable identity for the draft's content.
  ///
  /// Two drafts with the same fingerprint render identically, so the editor can
  /// tell whether the bytes it already has are still current.
  late final String fingerprint = _fingerprint();

  String _fingerprint() {
    final buffer = StringBuffer()
      ..write(character)
      ..write('\u0001')
      ..write(selectedGroup ?? '')
      ..write('\u0001')
      ..write(selectedCharacter ?? '')
      ..write('\u0001')
      ..write(selectedSticker)
      ..write('\u0001')
      ..write(customBackgroundPath ?? '')
      ..write('\u0001')
      ..write(currentLayerId ?? '');
    for (final layer in layers) {
      final json = layer.toJson();
      buffer
        ..write('\u0002')
        ..write(json.entries.map((e) => '${e.key}=${e.value}').join('&'));
    }
    return buffer.toString();
  }

  bool sameContentAs(StickerDraft? other) =>
      other != null && other.fingerprint == fingerprint;

  /// Serializes the layers for preference storage.
  List<Map<String, dynamic>> get layersJson =>
      layers.map((layer) => layer.toJson()).toList(growable: false);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StickerDraft && other.fingerprint == fingerprint;

  @override
  int get hashCode => fingerprint.hashCode;

  @override
  String toString() =>
      'StickerDraft(character: $character, layers: ${layers.length}, '
      'current: $currentLayerId)';
}
