import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pjsk_sticker/editor/editor_history.dart';
import 'package:pjsk_sticker/editor/preference_save_exception.dart';
import 'package:pjsk_sticker/editor/sticker_config_payload.dart';
import 'package:pjsk_sticker/editor/sticker_config_uri.dart';
import 'package:pjsk_sticker/editor/sticker_draft.dart';
import 'package:pjsk_sticker/editor/sticker_render_scheduler.dart';
import 'package:pjsk_sticker/editor/sticker_selection.dart';
import 'package:pjsk_sticker/font_manager.dart';
import 'package:pjsk_sticker/image_validation.dart';
import 'package:pjsk_sticker/l10n/app_localizations.dart';
import 'package:pjsk_sticker/pages/settings.dart';
import 'package:pjsk_sticker/sticker.dart';
import 'package:pjsk_sticker/sticker_config_archive.dart';
import 'package:pjsk_sticker/sticker_image_save_service.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'sticker/sticker_page_config.dart';
part 'sticker/sticker_page_config_zip.dart';
part 'sticker/sticker_page_logic.dart';
part 'sticker/sticker_page_layers.dart';
part 'sticker/sticker_page_picker.dart';
part 'sticker/sticker_page_sections.dart';

class StickerPage extends StatefulWidget {
  const StickerPage({super.key});
  @override
  State<StickerPage> createState() => _StickerPageState();
}

class _StickerPageState extends State<StickerPage> {
  static const String kRandom = '__random__';

  // --- 1. 常量与 Keys ---
  static final Uri _apiBaseUrl = Uri.parse(
    "https://api.parallel-sekai.org/pjsk-sticker",
  );
  final RegExp _urlReg = RegExp(
    _apiBaseUrl.toString() + r"[\w\-._~:/?#[\]@!$&'()*+,;=%]+",
    caseSensitive: false,
  );

  late final Map<String, GlobalKey> _groupKeys = {
    kRandom: GlobalKey(),
    for (var g in PjskGenerator.groups) g: GlobalKey(),
  };
  late final Map<String, GlobalKey> _characterKeys = {
    for (var charList in PjskGenerator.groupMembers.values)
      for (var char in charList) char: GlobalKey(),
  };
  final Map<String, GlobalKey> _stickerKeys = {};

  // --- 2. 状态变量 ---
  final TextEditingController _contextController = TextEditingController();
  String? _selectedGroup;
  String? _selectedCharacter = "emu";
  int _selectedSticker = 12;
  String _character = "emu";
  Uint8List? _byteData;
  String? _customBgPath;

  late final StickerRenderScheduler _renderScheduler;

  /// Whether the saved document has been read into this page.
  ///
  /// The final save on dispose must not run before that: it would capture the
  /// placeholder defaults and overwrite the user's saved work.
  bool _documentRestored = false;
  final StickerSelectionResolver _selectionResolver = StickerSelectionResolver();
  final EditorHistory _history = EditorHistory();

  List<TextLayer> _layers = [TextLayer(content: "わんだほーい")];
  String? _currentLayerId;

  TextLayer get _currentLayer {
    if (_layers.isEmpty) {
      _layers = [TextLayer(content: "わんだほーい")];
      _currentLayerId = _layers.first.id;
    }
    return _layers.firstWhere(
      (l) => l.id == _currentLayerId,
      orElse: () => _layers.first,
    );
  }

  // --- 3. 生命周期与持久化 ---
  @override
  void initState() {
    super.initState();
    _renderScheduler = StickerRenderScheduler(
      render: _renderDraft,
      onCommitted: (draft, bytes) {
        if (!mounted) return;
        _update(() => _byteData = bytes);
      },
    );
    _currentLayerId = _layers.first.id;
    _loadPreferences();
  }

  @override
  void dispose() {
    // Best-effort final save, but only once the document was actually loaded:
    // closing the page mid-restore would otherwise persist the placeholders.
    if (_documentRestored) {
      _saveInBackground(_captureDraft());
    }
    _renderScheduler.dispose();
    _contextController.dispose();
    super.dispose();
  }

  void _update(VoidCallback fn) => setState(fn);

  // --- 9. 主构建方法 ---
  @override
  Widget build(BuildContext context) {
    final themeColor = _getThemeColor();
    final customTheme = Theme.of(context).copyWith(
      colorScheme: ColorScheme.fromSeed(
        seedColor: themeColor,
        brightness: Theme.of(context).brightness,
      ),
    );

    final currentLayer = _currentLayer;

    return Theme(
      data: customTheme,
      child: Shortcuts(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.keyZ, control: true): _UndoIntent(),
          SingleActivator(LogicalKeyboardKey.keyZ, meta: true): _UndoIntent(),
          SingleActivator(
            LogicalKeyboardKey.keyZ,
            control: true,
            shift: true,
          ): _RedoIntent(),
          SingleActivator(
            LogicalKeyboardKey.keyZ,
            meta: true,
            shift: true,
          ): _RedoIntent(),
        },
        child: Actions(
          actions: {
            _UndoIntent: CallbackAction<_UndoIntent>(
              onInvoke: (_) {
                _undo();
                return null;
              },
            ),
            _RedoIntent: CallbackAction<_RedoIntent>(
              onInvoke: (_) {
                _redo();
                return null;
              },
            ),
          },
          child: Focus(
            autofocus: true,
            child: Scaffold(
              appBar: AppBar(
                title: Text(S.of(context).appTitle),
                actions: [
                  IconButton(
                    icon: const Icon(Icons.undo),
                    onPressed: _history.canUndo ? _undo : null,
                    tooltip: S.of(context).undo,
                  ),
                  IconButton(
                    icon: const Icon(Icons.redo),
                    onPressed: _history.canRedo ? _redo : null,
                    tooltip: S.of(context).redo,
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh),
                    onPressed: _showResetDialog,
                    tooltip: S.of(context).reset,
                  ),
                  IconButton(
                    icon: const Icon(Icons.share),
                    onPressed: _showConfigManagementDialog,
                    tooltip: S.of(context).configManagement,
                  ),
                  IconButton(
                    icon: const Icon(Icons.settings),
                    onPressed: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (ctx) => const SettingsPage(),
                        ),
                      );
                      setState(() {});
                      _createSticker();
                    },
                    tooltip: S.of(context).settings,
                  ),
                ],
              ),
              body: Column(
                children: [
                  _buildPreviewArea(customTheme.colorScheme),
                  Expanded(
                    flex: 3,
                    child: ListView(
                      padding: const EdgeInsets.all(12),
                      children: [
                        _buildResourceCard(
                          customTheme.colorScheme,
                          themeColor,
                        ),
                        const SizedBox(height: 12),
                        _buildTextInputCard(
                          customTheme.colorScheme,
                          currentLayer,
                        ),
                        const SizedBox(height: 12),
                        _buildCommonAdjustCard(
                          customTheme.colorScheme,
                          currentLayer,
                        ),
                        const SizedBox(height: 12),
                        _buildAdvancedCard(
                          customTheme.colorScheme,
                          currentLayer,
                        ),
                        const SizedBox(height: 64),
                      ],
                    ),
                  ),
                ],
              ),
              floatingActionButton: FloatingActionButton.extended(
                onPressed: _handleImageTap,
                label: Text(S.of(context).exportImage),
                icon: const Icon(Icons.download),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Requests an undo of the last document change.
class _UndoIntent extends Intent {
  const _UndoIntent();
}

/// Requests a redo of the last undone change.
class _RedoIntent extends Intent {
  const _RedoIntent();
}
