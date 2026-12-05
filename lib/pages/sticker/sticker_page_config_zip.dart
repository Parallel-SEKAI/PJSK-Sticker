part of '../sticker.dart';

extension _StickerPageConfigZip on _StickerPageState {
  /// 导出配置 ZIP
  Future<void> _exportConfigZip() async {
    if (!mounted) return;

    // 1. 弹出对话框让用户输入贴纸名称
    final TextEditingController nameController = TextEditingController(
      text:
          _currentLayer.content.isNotEmpty
              ? _currentLayer.content
              : 'my_sticker',
    );

    final String? stickerName = await showDialog<String>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(S.of(context).exportConfigZip),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(S.of(context).exportConfigZipHint),
                const SizedBox(height: 16),
                TextField(
                  controller: nameController,
                  decoration: InputDecoration(
                    labelText: S.of(context).stickerName,
                    hintText: S.of(context).stickerNameHint,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(S.of(context).cancel),
              ),
              TextButton(
                onPressed: () {
                  final name = nameController.text.trim();
                  Navigator.pop(context, name.isEmpty ? 'my_sticker' : name);
                },
                child: Text(S.of(context).confirm),
              ),
            ],
          ),
    );

    if (stickerName == null) return;

    try {
      // 2. 准备导出数据
      String? characterId;
      int? imageId;
      Uint8List? customBgBytes;

      // 判断是内置底图还是自定义底图
      if (_customBgPath != null) {
        // 自定义底图：读取文件
        final file = File(_customBgPath!);
        if (await file.exists()) {
          customBgBytes = await file.readAsBytes();
        }
      } else {
        // 内置底图：提取 characterId 和 imageId
        characterId = _character;
        if (_selectedSticker != -1) {
          imageId = _selectedSticker;
        }
      }

      // 3. 调用核心服务导出
      final Uint8List zipBytes = StickerConfigArchive.exportSingleSticker(
        packName: stickerName,
        stickerId: 'sticker_${DateTime.now().millisecondsSinceEpoch}',
        stickerName: stickerName,
        characterId: characterId ?? 'emu',
        imageId: imageId ?? 1,
        layers: _layers,
        customBackgroundBytes: customBgBytes,
      );

      // 4. 保存文件
      if (!mounted) return;
      final String? outputPath = await FilePicker.platform.saveFile(
        dialogTitle: S.of(context).exportConfigZip,
        fileName: '$stickerName.pjsksticker.zip',
        type: FileType.custom,
        allowedExtensions: ['zip'],
        bytes: zipBytes,
      );

      if (outputPath != null && mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(S.of(context).exportSuccess)));
      }
    } catch (e) {
      if (kDebugMode) print('Export config zip failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.of(context).exportFailed(e.toString()))),
        );
      }
    }
  }

  /// 导入配置 ZIP
  ///
  /// The archive is parsed and its background staged *before* anything is
  /// committed, so a broken package leaves the current draft untouched.
  Future<void> _importConfigZip() async {
    if (!mounted) return;

    File? stagedBackground;
    try {
      // 1. 选择文件
      final FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['zip'],
        withData: true,
      );

      if (result == null || result.files.isEmpty) return;

      final PlatformFile file = result.files.first;
      final bytes = file.bytes;
      if (bytes == null) {
        throw const ConfigParseException('Could not read the selected file');
      }

      // 2. Parse and validate the archive.
      final importResult = StickerConfigArchive.importFromZip(bytes);
      final stickers = importResult['stickers'];
      if (stickers is! List || stickers.isEmpty) {
        throw const ConfigParseException('The archive contains no stickers');
      }
      final stickerData = stickers.first;
      if (stickerData is! Map<String, dynamic>) {
        throw const ConfigParseException('Malformed sticker entry');
      }

      final rawLayers = stickerData['layers'];
      if (rawLayers is! List || rawLayers.isEmpty) {
        throw const ConfigParseException('The sticker has no text layers');
      }

      // 3. Stage the custom background under a temporary name. It only becomes
      // the live background once the import has been committed.
      final rawBackground = stickerData['customBackgroundBytes'];
      if (rawBackground is Uint8List) {
        // A readable-looking payload is not enough: the renderer would fall back
        // to Miku while the import still reported success. Decode it first, the
        // same way the manual picker validates its image.
        if (!isValidImageBytes(rawBackground)) {
          throw const ConfigParseException(
            'The custom background is not a supported image',
          );
        }
        final appDir = await getApplicationDocumentsDirectory();
        stagedBackground = File(
          '${appDir.path}/custom_bg_importing_'
          '${DateTime.now().microsecondsSinceEpoch}.png',
        );
        await stagedBackground.writeAsBytes(rawBackground, flush: true);
      }

      final payload = StickerConfigPayload(
        character: (stickerData['characterId'] as String?) ?? 'emu',
        selectedSticker: (stickerData['imageId'] as int?) ?? -1,
        layers: [
          for (final layer in rawLayers)
            if (layer is TextLayer) layer.sanitized(),
        ],
      );
      if (payload.layers.isEmpty) {
        throw const ConfigParseException('The sticker has no usable layers');
      }

      if (!mounted) return;
      await _applyImportedConfig(payload, stagedBackground?.path);
      // Ownership of the staged file moved to the document.
      stagedBackground = null;

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(S.of(context).importSuccess)));
      }
    } catch (e) {
      if (kDebugMode) print('Import config zip failed: $e');
      // Never leave a staged file behind when the import did not commit.
      if (stagedBackground != null) {
        try {
          if (await stagedBackground.exists()) await stagedBackground.delete();
        } catch (cleanupError) {
          if (kDebugMode) print('Cleanup failed: $cleanupError');
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.of(context).importFailed(e.toString()))),
        );
      }
    }
  }

  /// Applies a fully parsed config in one step.
  Future<void> _applyImportedConfig(
    StickerConfigPayload payload,
    String? customBackgroundPath,
  ) async {
    _update(() {
      _layers = payload.layers;
      _currentLayerId = _layers.first.id;
      _contextController.text = _currentLayer.content;

      if (customBackgroundPath != null) {
        // Imported image wins; a built-in character cannot also be active.
        _customBgPath = customBackgroundPath;
        _character = payload.character;
        _selectedSticker = -1;
      } else {
        _customBgPath = null;
        _character = payload.character;
        _selectedSticker = payload.selectedSticker;
      }
      _selectedCharacter = payload.character;
      _selectedGroup = _findGroupForCharacter(payload.character);
    });

    await _createSticker();
  }

  /// 显示配置管理对话框（包含 URI 和 ZIP 两种方式）
  Future<void> _showConfigManagementDialog() async {
    if (!mounted) return;

    showDialog(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(S.of(context).configManagement),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.link),
                  title: Text(S.of(context).exportImportConfig),
                  subtitle: Text(S.of(context).exportImportHint),
                  onTap: () {
                    Navigator.pop(context);
                    _exportImportConfig();
                  },
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.folder_zip),
                  title: Text(S.of(context).exportConfigZip),
                  subtitle: Text(S.of(context).exportConfigZipHint),
                  onTap: () {
                    Navigator.pop(context);
                    _exportConfigZip();
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.upload_file),
                  title: Text(S.of(context).importConfigZip),
                  subtitle: Text(S.of(context).importConfigZipHint),
                  onTap: () {
                    Navigator.pop(context);
                    _importConfigZip();
                  },
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(S.of(context).close),
              ),
            ],
          ),
    );
  }
}
