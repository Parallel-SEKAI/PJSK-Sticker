import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:pjsk_sticker/sticker_catalog.dart';

/// What the user picked in the sticker picker, before it is committed.
///
/// The picker keeps its own draft and only hands one of these back when the
/// user confirms, so cancelling or swiping the sheet away cannot change the
/// document.
@immutable
sealed class StickerSelection {
  const StickerSelection();
}

/// An explicit character and sticker number.
final class StickerAssetSelection extends StickerSelection {
  const StickerAssetSelection(this.asset);

  final StickerAsset asset;

  /// The legacy `"<characterId><number>"` form used by the generator.
  String get legacySelector => '${asset.character.id}${asset.number}';
}

/// A random pick that has already been resolved to concrete values.
///
/// Resolving at confirm time keeps the background stable while the user keeps
/// editing text afterwards: the same asset is reused instead of re-rolling.
final class RandomStickerSelection extends StickerSelection {
  const RandomStickerSelection({required this.scope, required this.asset});

  /// The character id, group name, or `null` for a global random pick.
  final String? scope;
  final StickerAsset asset;

  String get legacySelector => '${asset.character.id}${asset.number}';
}

/// A user-provided background image, already copied into app storage.
final class CustomBackgroundSelection extends StickerSelection {
  const CustomBackgroundSelection(this.path);

  final String path;
}

/// Resolves picker intents into concrete sticker assets.
///
/// Kept free of Flutter widgets so the resolution rules can be unit tested.
class StickerSelectionResolver {
  StickerSelectionResolver({Random? random}) : _random = random ?? Random();

  final Random _random;

  /// Resolves a random pick for [scope], where `null` means "any sticker".
  RandomStickerSelection random({String? scope}) {
    final asset = StickerCatalog.randomSticker(_random, scope: scope);
    return RandomStickerSelection(scope: scope, asset: asset);
  }

  /// Resolves a concrete character/number pick, falling back to the first
  /// sticker of that character when the number is unknown.
  StickerAssetSelection asset(String characterId, int number) {
    final character = StickerCatalog.character(characterId);
    if (character == null) {
      return StickerAssetSelection(StickerCatalog.defaultSticker);
    }
    return StickerAssetSelection(
      character.sticker(number) ?? character.firstSticker,
    );
  }
}
