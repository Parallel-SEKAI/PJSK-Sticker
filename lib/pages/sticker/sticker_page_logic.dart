part of '../sticker.dart';

extension _StickerPageLogic on _StickerPageState {
  Future<void> _loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();

    // 加载自定义底图路径并验证文件存在性
    String? customBgPath = prefs.getString('customBgPath');
    if (customBgPath != null && customBgPath.isEmpty) {
      customBgPath = null;
    }
    if (customBgPath != null) {
      final file = File(customBgPath);
      if (!await file.exists()) {
        customBgPath = null;
        await prefs.remove('customBgPath');
      }
    }

    _update(() {
      _selectedGroup = prefs.getString('selectedGroup');
      _selectedCharacter = prefs.getString('selectedCharacter') ?? "emu";
      _selectedSticker = prefs.getInt('selectedSticker') ?? 12;
      _character = prefs.getString('character') ?? "emu";

      // 迁移旧的 "随机" 值
      if (_character == "随机") _character = _StickerPageState.kRandom;
      if (_selectedGroup == "随机") _selectedGroup = _StickerPageState.kRandom;

      final String? layersJson = prefs.getString('layers');
      if (layersJson != null && layersJson.isNotEmpty) {
        try {
          final List<dynamic> list = jsonDecode(layersJson);
          _layers = list.map((item) => TextLayer.fromJson(item)).toList();
          if (_layers.isEmpty) throw Exception("Empty layers");
        } catch (e) {
          if (kDebugMode) print("Error loading layers: $e");
          _layers = [TextLayer(content: "わんだほーい")];
          // 清理损坏的数据防止循环报错
          prefs.remove('layers');
        }
      } else {
        // 迁移旧数据
        _layers = [
          TextLayer(
            content: prefs.getString('content') ?? "わんだほーい",
            pos: Offset(
              prefs.getDouble('posX') ?? 20,
              prefs.getDouble('posY') ?? 10,
            ),
            fontSize: prefs.getDouble('fontSize') ?? 42,
            edgeSize: prefs.getInt('edgeSize') ?? 4,
            lean: prefs.getDouble('lean') ?? 15,
            font: prefs.getInt('font') ?? 0,
            useCustomColor: prefs.getBool('useCustomColor') ?? false,
            customColor: Color(prefs.getInt('customColor') ?? 0xFFDDAACC),
          ),
        ];
      }
      _currentLayerId = _layers.first.id;
      _contextController.text = _currentLayer.content;
      _customBgPath = customBgPath;
    });
    // The restored document is the baseline: it is not itself undoable.
    _history.reset(_captureDraft());
    _documentRestored = true;
    await _createSticker();
  }

  /// Captures the current editor state as an immutable snapshot.
  ///
  /// Rendering, persistence and export all work from this instead of reading
  /// mutable fields across `await`, so a concurrent edit cannot leak in.
  StickerDraft _captureDraft() => StickerDraft(
    character: _character,
    selectedGroup: _selectedGroup,
    selectedCharacter: _selectedCharacter,
    selectedSticker: _selectedSticker,
    customBackgroundPath: _customBgPath,
    layers: _layers,
    currentLayerId: _currentLayerId,
  );

  /// Renders [draft] and returns the PNG bytes.
  ///
  /// This is the renderer handed to [StickerRenderScheduler]; it reads nothing
  /// from mutable state.
  Future<Uint8List> _renderDraft(StickerDraft draft) async {
    String char = draft.character != _StickerPageState.kRandom
        ? draft.character
        : "";
    if (PjskGenerator.groups.contains(char)) {
      final members = PjskGenerator.groupMembers[char]!;
      char = members[DateTime.now().millisecond % members.length];
    }
    char = PjskGenerator.characterMap[char] ?? char;
    if (draft.selectedSticker != -1) char = '$char${draft.selectedSticker}';

    Uint8List? customBytes;
    final customBgPath = draft.customBackgroundPath;
    if (customBgPath != null) {
      try {
        final file = File(customBgPath);
        if (await file.exists()) {
          customBytes = await file.readAsBytes();
        }
      } catch (e) {
        if (kDebugMode) print('Failed to load custom background: $e');
      }
    }

    return PjskGenerator.pjsk(
      layers: draft.layers,
      character: char,
      customImageBytes: customBytes,
    );
  }

  /// Saves the snapshot and then renders it.
  Future<void> _savePreferences([StickerDraft? snapshot]) async {
    final draft = snapshot ?? _captureDraft();
    final prefs = await SharedPreferences.getInstance();
    final failures = <String>[];
    void check(String key, bool ok) {
      if (!ok) failures.add(key);
    }

    check(
      'selectedGroup',
      await prefs.setString('selectedGroup', draft.selectedGroup ?? ''),
    );
    check(
      'selectedCharacter',
      await prefs.setString('selectedCharacter', draft.selectedCharacter ?? 'emu'),
    );
    check(
      'selectedSticker',
      await prefs.setInt('selectedSticker', draft.selectedSticker),
    );
    check('character', await prefs.setString('character', draft.character));
    check('layers', await prefs.setString('layers', jsonEncode(draft.layersJson)));
    final path = draft.customBackgroundPath;
    if (path != null && path.isNotEmpty) {
      check('customBgPath', await prefs.setString('customBgPath', path));
    } else {
      check('customBgPath', await prefs.remove('customBgPath'));
    }

    if (failures.isNotEmpty) {
      throw PreferenceSaveException(failures);
    }
  }

  /// Persists the snapshot without blocking the caller, reporting failures.
  void _saveInBackground(StickerDraft snapshot) {
    unawaited(
      _savePreferences(snapshot).catchError((Object error) {
        if (kDebugMode) print('Saving preferences failed: $error');
        if (!mounted) return;
        _showSaveFailure();
      }),
    );
  }

  /// Records a committed document change so it can be undone.
  ///
  /// [coalesceKey] groups continuous edits (a slider drag) into one step;
  /// discrete actions pass `null`.
  void _recordHistory(StickerDraft draft, {String? coalesceKey}) {
    _history.record(draft, coalesceKey: coalesceKey);
  }

  /// Restores the editor from a history snapshot.
  void _applyHistorySnapshot(StickerDraft snapshot) {
    _update(() {
      _character = snapshot.character;
      _selectedGroup = snapshot.selectedGroup;
      _selectedCharacter = snapshot.selectedCharacter;
      _selectedSticker = snapshot.selectedSticker;
      _customBgPath = snapshot.customBackgroundPath;
      _layers = snapshot.layers.map((layer) => layer.copyWith()).toList();
      _currentLayerId =
          snapshot.currentLayerId ??
          (_layers.isEmpty ? null : _layers.first.id);
      if (_layers.isNotEmpty) {
        _contextController.text = _currentLayer.content;
      }
    });
    _saveInBackground(_captureDraft());
    _renderScheduler.renderNow(_captureDraft());
  }

  void _undo() {
    final snapshot = _history.undo();
    if (snapshot == null) return;
    _applyHistorySnapshot(snapshot);
  }

  void _redo() {
    final snapshot = _history.redo();
    if (snapshot == null) return;
    _applyHistorySnapshot(snapshot);
  }

  void _showSaveFailure() {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(S.of(context).savePreferencesFailed)));
  }

  /// Schedule a render after the debounce window, persisting immediately.
  ///
  /// The draft is captured synchronously, so edits that happen while the render
  /// is queued still invalidate it through the scheduler's generation counter.
  void _debouncedCreateSticker({String? coalesceKey}) {
    final draft = _captureDraft();
    _recordHistory(draft, coalesceKey: coalesceKey);
    _saveInBackground(draft);
    _renderScheduler.markDirty(draft);
  }

  /// Render and persist right away, for discrete document actions.
  Future<void> _createSticker() async {
    final draft = _captureDraft();
    _recordHistory(draft);
    try {
      await _savePreferences(draft);
    } catch (error) {
      if (kDebugMode) print('Saving preferences failed: $error');
      if (mounted) _showSaveFailure();
    }
    await _renderScheduler.renderNow(draft);
  }

  Future<void> _handleImageTap() async {
    final draft = _captureDraft();
    // Read localized text before any await: the page may be disposed mid-save,
    // and using BuildContext afterwards would be unsafe.
    final shareText = S.of(context).appTitle;

    // Editing is debounced, so the visible preview can lag behind the draft.
    // Export must always save what the user is currently looking at, which means
    // waiting for a render of *this* draft rather than reusing cached bytes.
    Uint8List bytes;
    try {
      bytes = await _renderScheduler.bytesFor(draft);
    } on StickerRenderException catch (e) {
      if (kDebugMode) print('Export aborted: $e');
      if (mounted) _showExportFailure(S.of(context).exportFailed(e.message));
      return;
    }

    final fileName = 'pjsk_${DateTime.now().millisecondsSinceEpoch}.png';
    try {
      final result = await const StickerImageSaveService().savePng(
        pngBytes: bytes,
        fileName: fileName,
        shareText: shareText,
        // iPad needs an anchor rect for the share popover; a small rect at the
        // window centre works on every platform and is ignored elsewhere.
        sharePositionOrigin: _shareAnchor(),
      );
      if (!mounted) return;
      switch (result.status) {
        case StickerSaveStatus.saved:
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                Platform.isAndroid
                    ? S.of(context).savedToGallery
                    : S.of(context).savedToPath(result.location ?? fileName),
              ),
            ),
          );
        case StickerSaveStatus.cancelled:
          // The user dismissed the share sheet; saying "saved" would be a lie.
          break;
        case StickerSaveStatus.unavailable:
          _showExportFailure(
            S.of(context).exportFailed(S.of(context).exportUnavailable),
          );
      }
    } on StickerSaveException catch (e) {
      if (kDebugMode) print('Export failed: $e');
      if (mounted) _showExportFailure(S.of(context).exportFailed(e.message));
    } catch (e) {
      if (kDebugMode) print('Export failed: $e');
      if (mounted) _showExportFailure(S.of(context).exportFailed(e.toString()));
    }
  }

  /// A small rectangle used as the share sheet anchor.
  Rect _shareAnchor() {
    final size = MediaQuery.of(context).size;
    return Rect.fromCenter(
      center: Offset(size.width / 2, size.height / 2),
      width: 1,
      height: 1,
    );
  }

  void _showExportFailure(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  // --- 6. 辅助方法 ---
  Color _getThemeColor() {
    // 使用自定义底图时，采用系统动态取色（Material You）
    if (_customBgPath != null) {
      return Theme.of(context).colorScheme.primary;
    }
    final charKey = PjskGenerator.characterMap[_character];
    if (charKey != null && PjskGenerator.characterColor.containsKey(charKey)) {
      return PjskGenerator.characterColor[charKey]!;
    }
    if (PjskGenerator.groupColor.containsKey(_character)) {
      return PjskGenerator.groupColor[_character]!;
    }
    return Theme.of(context).colorScheme.primary;
  }

  /// Lets the user pick a background image and copies it into app storage.
  ///
  /// Returns the stored path, or `null` when the user cancelled or the image was
  /// rejected. Nothing is committed to the document here: the caller decides
  /// whether to apply it, so cancelling the picker cannot change the draft.
  Future<String?> _pickCustomBackground() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1024,
      maxHeight: 1024,
    );
    if (picked == null) return null;

    final bytes = await picked.readAsBytes();

    // 添加文件大小检查（限制 5MB）
    if (bytes.length > 5 * 1024 * 1024) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(S.of(context).fileTooLarge)));
      }
      return null;
    }

    // 验证文件头 magic bytes，仅允许 PNG/JPEG/GIF/WebP
    if (!isValidImageBytes(bytes)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.of(context).invalidImageFormat)),
        );
      }
      return null;
    }

    // 复制到应用私有目录
    //
    // Each pick gets its own file. Overwriting one fixed name made two different
    // images look identical to the draft fingerprint (same path), so undo
    // skipped the step and an export could still reuse the previous render.
    // Older files are kept because undo snapshots reference them.
    final appDir = await getApplicationDocumentsDirectory();
    final customBgFile = File(
      '${appDir.path}/custom_background_'
      '${DateTime.now().microsecondsSinceEpoch}.png',
    );
    await customBgFile.writeAsBytes(bytes);
    return customBgFile.path;
  }

  /// Applies a background choice made in the picker.
  void _applyBackgroundSelection(StickerSelection selection) {
    switch (selection) {
      case CustomBackgroundSelection(:final path):
        _update(() => _customBgPath = path);
      case StickerAssetSelection(:final asset):
      case RandomStickerSelection(:final asset):
        // Picking a built-in sticker must clear the custom background, otherwise
        // the stale custom image keeps winning over the new choice.
        _update(() {
          _customBgPath = null;
          _character = asset.character.id;
          _selectedCharacter = asset.character.displayName;
          _selectedGroup = _findGroupForCharacter(asset.character.displayName);
          _selectedSticker = asset.number;
        });
    }
    _createSticker();
  }


  Future<void> _clearCustomBackground() async {
    if (_customBgPath != null) {
      try {
        final file = File(_customBgPath!);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (e) {
        if (kDebugMode) print('Failed to delete custom background: $e');
      }
    }
    _update(() {
      _customBgPath = null;
    });
    _createSticker();
  }

  /// Finds the group that contains a character, by display name or id.
  String? _findGroupForCharacter(String character) {
    for (final entry in PjskGenerator.groupMembers.entries) {
      if (entry.value.contains(character)) return entry.key;
    }
    return null;
  }
}
