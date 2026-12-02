part of '../sticker.dart';

extension _StickerPageConfig on _StickerPageState {
  Uri _saveAsUri() {
    final Map<String, dynamic> params = {
      'character': _character,
      'layers_json': jsonEncode(_layers.map((l) => l.toJson()).toList()),
    };

    if (_selectedSticker != -1) {
      params['character_index'] = _selectedSticker.toString();
    }

    return _StickerPageState._apiBaseUrl.replace(queryParameters: params);
  }

  /// Parses a shared config URI into a draft, without touching the document.
  ///
  /// Throws [ConfigParseException] when the payload is unusable, so the caller
  /// can keep the current draft intact instead of applying half of it.
  StickerConfigPayload _parseUriConfig(Uri uri) {
    return parseStickerConfigUri(
      uri,
      fallbackCharacter: _character,
      fallbackSelectedSticker: _selectedSticker,
      fonts: PjskGenerator.fonts,
    );
  }

  /// Applies a parsed config, or reports why it could not be applied.
  void _reloadFromUri(Uri uri) {
    final StickerConfigPayload payload;
    try {
      payload = _parseUriConfig(uri);
    } on ConfigParseException catch (error) {
      if (kDebugMode) print('Config URI rejected: ${error.message}');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.of(context).configFormatError)),
        );
      }
      return;
    }

    _update(() {
      _character = payload.character;
      _selectedSticker = payload.selectedSticker;
      _layers = payload.layers;
      _currentLayerId = _layers.first.id;
      _contextController.text = _currentLayer.content;
    });
    _createSticker();
  }

  // ignore: unused_element
  Future<void> _exportImportConfig() async {
    if (!mounted) return;
    final TextEditingController configController = TextEditingController(
      text: _saveAsUri().toString(),
    );
    showAdaptiveDialog(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(S.of(context).exportImportConfig),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(S.of(context).exportImportHint),
                const SizedBox(height: 8),
                TextField(
                  controller: configController,
                  maxLines: 5,
                  decoration: InputDecoration(
                    hintText: S.of(context).pasteConfigHint,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
            ),
            actions: [
              if (Platform.isAndroid)
                TextButton(
                  onPressed:
                      () async => await SharePlus.instance.share(
                        ShareParams(
                          text: S
                              .of(context)
                              .shareEmojiText(configController.text),
                          title: S.of(context).shareConfigTitle,
                        ),
                      ),
                  child: Text(S.of(context).share),
                ),
              TextButton(
                onPressed: () {
                  configController.text = _saveAsUri().toString();
                  Clipboard.setData(ClipboardData(text: configController.text));
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(S.of(context).copied)));
                },
                child: Text(S.of(context).copy),
              ),
              TextButton(
                onPressed: () async {
                  final ClipboardData? raw = await Clipboard.getData(
                    Clipboard.kTextPlain,
                  );
                  if (raw?.text != null) {
                    final match = _urlReg.firstMatch(raw!.text!);
                    if (match != null) configController.text = match.group(0)!;
                  }
                },
                child: Text(S.of(context).paste),
              ),
              TextButton(
                onPressed: () {
                  final String text = configController.text.trim();
                  if (text.isNotEmpty) {
                    try {
                      final Uri uri = Uri.parse(text);
                      Navigator.pop(context);
                      _reloadFromUri(uri);
                    } catch (_) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(S.of(context).configFormatError),
                        ),
                      );
                    }
                  }
                },
                child: Text(S.of(context).importAction),
              ),
            ],
          ),
    );
  }
}
