import 'dart:math';
import 'dart:ui';

/// A character whose bundled sticker numbers run from 1 to [stickerCount].
class StickerCharacter {
  const StickerCharacter._(this.id, this.displayName, this.color, this.stickerCount);

  final String id;
  final String displayName;
  final Color color;
  final int stickerCount;

  StickerAsset? sticker(int number) =>
      number >= 1 && number <= stickerCount ? StickerAsset._(this, number) : null;

  StickerAsset get firstSticker => StickerAsset._(this, 1);
}

/// A specific bundled image and the metadata used to render it.
class StickerAsset {
  const StickerAsset._(this.character, this.number);

  final StickerCharacter character;
  final int number;

  String get fileName => '${character.id}$number.png';
  String get assetPath => 'assets/characters/${character.id}/$fileName';
  Color get color => character.color;
}

typedef _Group = ({String name, Color color, List<StickerCharacter> members});

/// The source of bundled sticker paths, numbering, and character metadata.
abstract final class StickerCatalog {
  static const List<_Group> _groups = [
    (
      name: 'バーチャル・シンガー',
      color: Color(0xFF00B0F0),
      members: [
        StickerCharacter._('miku', '初音ミク', Color(0xFF33CCBB), 41),
        StickerCharacter._('rin', '鏡音リン', Color(0xFFE8A505), 33),
        StickerCharacter._('len', '鏡音レン', Color(0xFFD3BD00), 31),
        StickerCharacter._('luka', '巡音ルカ', Color(0xFFF88CA7), 25),
        StickerCharacter._('meiko', 'MEIKO', Color(0xFFE4485F), 33),
        StickerCharacter._('kaito', 'KAITO', Color(0xFF3366CC), 31),
      ],
    ),
    (
      name: 'Leo/need',
      color: Color(0xFF0070C0),
      members: [
        StickerCharacter._('ichika', '星乃一歌', Color(0xFF33AAEE), 33),
        StickerCharacter._('saki', '天馬咲希', Color(0xFFF5B303), 30),
        StickerCharacter._('honami', '望月穂波', Color(0xFFF86666), 30),
        StickerCharacter._('shiho', '日野森志歩', Color(0xFFA0C10B), 31),
      ],
    ),
    (
      name: 'MORE MORE JUMP!',
      color: Color(0xFFFF99CC),
      members: [
        StickerCharacter._('minori', '花里みのり', Color(0xFFF39E7D), 32),
        StickerCharacter._('haruka', '桐谷遥', Color(0xFF6495F0), 29),
        StickerCharacter._('airi', '桃井愛莉', Color(0xFFFB8AAC), 30),
        StickerCharacter._('shizuku', '日野森雫', Color(0xFF5CD0B9), 28),
      ],
    ),
    (
      name: 'Vivid BAD SQUAD',
      color: Color(0xFFB399D4),
      members: [
        StickerCharacter._('kohane', '小豆こはね', Color(0xFFFF6699), 29),
        StickerCharacter._('an', '白石杏', Color(0xFF00BADC), 30),
        StickerCharacter._('akito', '東雲彰人', Color(0xFFFF7722), 28),
        StickerCharacter._('touya', '青柳冬弥', Color(0xFF0077DD), 31),
      ],
    ),
    (
      name: 'ワンダーランズ×ショウタイム',
      color: Color(0xFFFF6600),
      members: [
        StickerCharacter._('tsukasa', '天馬司', Color(0xFFF09A04), 30),
        StickerCharacter._('emu', '鳳えむ', Color(0xFFFF66BB), 27),
        StickerCharacter._('nene', '草薙寧々', Color(0xFF19CD94), 27),
        StickerCharacter._('rui', '神代類', Color(0xFFBB88EE), 29),
      ],
    ),
    (
      name: '25時、ナイトコードで。',
      color: Color(0xFF7030A0),
      members: [
        StickerCharacter._('kanade', '宵崎奏', Color(0xFFBB6688), 33),
        StickerCharacter._('mafuyu', '朝比奈まふゆ', Color(0xFF7171AF), 28),
        StickerCharacter._('ena', '東雲絵名', Color(0xFFB18F6C), 29),
        StickerCharacter._('mizuki', '暁山瑞希', Color(0xFFCA8DB6), 29),
      ],
    ),
  ];

  static final _groupsByName = {for (final group in _groups) group.name: group};
  static final _charactersById = {
    for (final group in _groups)
      for (final character in group.members) character.id: character,
  };
  static final _charactersByDisplayName = {
    for (final character in _charactersById.values)
      character.displayName: character,
  };

  static final List<String> groups = List.unmodifiable(_groupsByName.keys);
  static final Map<String, Color> groupColors = Map.unmodifiable({
    for (final group in _groups) group.name: group.color,
  });

  /// Characters in ascending order by internal ID.
  static final List<StickerCharacter> characters = List.unmodifiable(
    _charactersById.values.toList()..sort((a, b) => a.id.compareTo(b.id)),
  );

  static final StickerAsset defaultSticker = _charactersById['miku']!.firstSticker;

  /// Looks up a character by internal ID or display name.
  static StickerCharacter? character(String key) =>
      _charactersById[key] ?? _charactersByDisplayName[key];

  /// Returns the group's characters in display order.
  static List<StickerCharacter>? charactersInGroup(String name) =>
      _groupsByName[name]?.members;

  /// Resolves the legacy generator's combined character and number string.
  static StickerAsset resolveLegacy(String selection) {
    final id = selection.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    final character = _charactersById[id] ?? defaultSticker.character;
    final number = int.tryParse(selection.replaceAll(RegExp(r'[^0-9]'), ''));
    return character.sticker(number ?? 1) ?? character.firstSticker;
  }

  /// Selects uniformly among the bundled stickers matching [scope].
  ///
  /// A null scope uses all characters. Otherwise use a character ID, a
  /// character display name, or a group name. Unknown scopes throw an
  /// [ArgumentError].
  static StickerAsset randomSticker(Random random, {String? scope}) {
    final List<StickerCharacter> candidates;
    if (scope == null) {
      candidates = characters;
    } else {
      final member = character(scope);
      candidates = member == null ? charactersInGroup(scope) ?? [] : [member];
      if (candidates.isEmpty) {
        throw ArgumentError.value(scope, 'scope', 'Unknown sticker scope');
      }
    }

    final count = candidates.fold<int>(0, (sum, member) => sum + member.stickerCount);
    var index = random.nextInt(count);
    for (final member in candidates) {
      if (index < member.stickerCount) return StickerAsset._(member, index + 1);
      index -= member.stickerCount;
    }
    throw StateError('Random index exceeded the sticker catalog');
  }
}
