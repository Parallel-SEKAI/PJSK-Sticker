part of '../sticker.dart';

extension _StickerPagePicker on _StickerPageState {
  /// Opens the sticker picker as a modal, returning the user's confirmed choice.
  ///
  /// The picker owns a private draft. Switching groups, characters or tapping a
  /// thumbnail only mutates that draft, so dismissing the sheet — by tapping
  /// outside it, pressing back, or cancelling the system image picker — leaves
  /// the document untouched.
  Future<StickerSelection?> _showStickerPicker() {
    final initialGroup =
        (_selectedGroup?.isNotEmpty ?? false) ? _selectedGroup : null;

    return showModalBottomSheet<StickerSelection>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder:
          (ctx) => _StickerPickerSheet(
            initialGroup: initialGroup,
            initialCharacter: _selectedCharacter,
            initialSticker: _selectedSticker,
            groupKeys: _groupKeys,
            characterKeys: _characterKeys,
            stickerKeys: _stickerKeys,
            resolver: _selectionResolver,
            pickCustomBackground: _pickCustomBackground,
          ),
    );
  }

  /// Opens the picker and commits whatever the user confirmed.
  Future<void> _selectCharacter1() async {
    final selection = await _showStickerPicker();
    if (selection == null || !mounted) return;
    _applyBackgroundSelection(selection);
  }
}

/// The picker's own scratch state, kept out of the page so cancelling is free.
class _StickerPickerSheet extends StatefulWidget {
  const _StickerPickerSheet({
    required this.initialGroup,
    required this.initialCharacter,
    required this.initialSticker,
    required this.groupKeys,
    required this.characterKeys,
    required this.stickerKeys,
    required this.resolver,
    required this.pickCustomBackground,
  });

  final String? initialGroup;
  final String? initialCharacter;
  final int initialSticker;
  final Map<String, GlobalKey> groupKeys;
  final Map<String, GlobalKey> characterKeys;
  final Map<String, GlobalKey> stickerKeys;
  final StickerSelectionResolver resolver;
  final Future<String?> Function() pickCustomBackground;

  @override
  State<_StickerPickerSheet> createState() => _StickerPickerSheetState();
}

class _StickerPickerSheetState extends State<_StickerPickerSheet> {
  late String? _group = widget.initialGroup;
  late String? _character = widget.initialCharacter;
  bool _randomGlobal = false;

  @override
  void initState() {
    super.initState();
    _randomGlobal = _group == _StickerPageState.kRandom;
  }

  void _selectGroup(String group) {
    setState(() {
      _group = group;
      _randomGlobal = group == _StickerPageState.kRandom;
      _character =
          _randomGlobal ? null : PjskGenerator.groupMembers[group]?.first;
    });
  }

  void _commitRandom() {
    Navigator.of(
      context,
    ).pop(widget.resolver.random(scope: _randomScope()));
  }

  /// The scope for a random pick: the group when browsing a group, otherwise
  /// the current character, otherwise a global pick.
  String? _randomScope() {
    if (_randomGlobal) return null;
    final character = _character;
    if (character == null) return _group;
    return PjskGenerator.characterMap[character] ?? character;
  }

  Future<void> _commitCustomBackground() async {
    final path = await widget.pickCustomBackground();
    if (!mounted || path == null) return;
    Navigator.of(context).pop(CustomBackgroundSelection(path));
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final group = _group;
    final character = _character;

    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          Container(
            margin: const EdgeInsets.only(top: 12),
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: colorScheme.outlineVariant,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const Divider(height: 16),
          _buildCustomBackgroundButton(context),
          const SizedBox(height: 16),
          _buildGroupTabs(context, group),
          const Divider(height: 16),
          if (group != null && group != _StickerPageState.kRandom) ...[
            _buildCharacterTabs(context, group, character),
            const Divider(height: 16),
          ],
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                if (_randomGlobal || group == null)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32.0),
                      child: FilledButton.icon(
                        icon: const Icon(Icons.shuffle),
                        label: Text(S.of(context).confirmRandomCharacter),
                        onPressed: _commitRandom,
                      ),
                    ),
                  )
                else if (character != null) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        S.of(context).selectSticker,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      TextButton(
                        onPressed: _commitRandom,
                        child: Text(S.of(context).random),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _buildStickerGrid(context, character),
                ],
                const SizedBox(height: 32),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomBackgroundButton(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: OutlinedButton.icon(
        icon: const Icon(Icons.photo_library_outlined),
        label: Text(S.of(context).customBackground),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(double.infinity, 44),
        ),
        onPressed: _commitCustomBackground,
      ),
    );
  }

  Widget _buildGroupTabs(BuildContext context, String? group) {
    final all = [_StickerPageState.kRandom, ...PjskGenerator.groups];
    _scrollToGroupKey(group);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children:
            all.map((g) {
              final isSelected =
                  (g == _StickerPageState.kRandom && _randomGlobal) ||
                  (g != _StickerPageState.kRandom && g == group);
              final color =
                  g == _StickerPageState.kRandom
                      ? Theme.of(context).colorScheme.primary
                      : PjskGenerator.groupColor[g]!;
              return Padding(
                key: widget.groupKeys[g],
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(
                    g == _StickerPageState.kRandom ? S.of(context).random : g,
                  ),
                  selected: isSelected,
                  onSelected: (_) => _selectGroup(g),
                  selectedColor: color.withValues(alpha: 0.3),
                  labelStyle: TextStyle(
                    color: isSelected ? color : null,
                    fontWeight: isSelected ? FontWeight.bold : null,
                  ),
                ),
              );
            }).toList(),
      ),
    );
  }

  void _scrollToGroupKey(String? group) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final key = widget.groupKeys[group ?? _StickerPageState.kRandom];
      final ctx = key?.currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 300),
        alignment: 0.5,
      );
    });
  }

  Widget _buildCharacterTabs(
    BuildContext context,
    String group,
    String? character,
  ) {
    final members = PjskGenerator.groupMembers[group] ?? [];
    _scrollToCharacterKey(character);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ActionChip(
              label: Text(S.of(context).teamRandom),
              backgroundColor:
                  (PjskGenerator.groupColor[group] ??
                          Theme.of(context).colorScheme.primary)
                      .withValues(alpha: 0.1),
              onPressed:
                  () => Navigator.of(
                    context,
                  ).pop(widget.resolver.random(scope: group)),
            ),
          ),
          ...members.map((name) {
            final internal = PjskGenerator.characterMap[name] ?? "";
            final isSelected = character == name || character == internal;
            final color =
                PjskGenerator.characterColor[internal] ?? Colors.grey;
            return Padding(
              key: widget.characterKeys[name],
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(name),
                selected: isSelected,
                selectedColor: color.withValues(alpha: 0.2),
                onSelected: (_) => setState(() => _character = name),
                labelStyle: TextStyle(
                  color: isSelected ? color : null,
                  fontWeight: isSelected ? FontWeight.bold : null,
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  void _scrollToCharacterKey(String? character) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (character == null) return;
      final ctx = widget.characterKeys[character]?.currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 300),
        alignment: 0.5,
      );
    });
  }

  Widget _buildStickerGrid(BuildContext context, String character) {
    final name = PjskGenerator.characterMap[character] ?? "miku";
    final stickers = PjskGenerator.characterStickers[name] ?? [];
    if (stickers.isEmpty) {
      return Center(child: Text(S.of(context).stickerNotFound));
    }

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
      ),
      itemCount: stickers.length,
      itemBuilder: (context, index) {
        final file = stickers[index];
        final number =
            int.tryParse(file.replaceAll(name, '').split('.')[0]) ?? -1;
        final isSelected =
            character == widget.initialCharacter &&
            widget.initialSticker == number;
        final key = widget.stickerKeys.putIfAbsent(
          "${name}_$number",
          () => GlobalKey(),
        );

        return InkWell(
          key: key,
          onTap:
              () => Navigator.of(
                context,
              ).pop(widget.resolver.asset(name, number)),
          child: Semantics(
            button: true,
            selected: isSelected,
            label: '$name $number',
            child: Container(
              decoration: BoxDecoration(
                border:
                    isSelected
                        ? Border.all(
                          color: Theme.of(context).colorScheme.primary,
                          width: 2,
                        )
                        : null,
                borderRadius: BorderRadius.circular(8),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.asset(
                  'assets/characters/$name/$file',
                  fit: BoxFit.cover,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
