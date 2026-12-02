import 'dart:io';

import 'package:flutter/material.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:pjsk_sticker/font_manager.dart';
import 'package:pjsk_sticker/l10n/app_localizations.dart';
import 'package:pjsk_sticker/pages/app.dart';
import 'package:permission_handler/permission_handler.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isAndroid) {
    await requestStoragePermission();
  }
  await _runStartupStep('Font initialization', FontManager.instance.init);
  runApp(const MyApp());
}

Future<void> _runStartupStep(String name, Future<void> Function() run) async {
  try {
    await run();
  } catch (error, stackTrace) {
    debugPrint('$name failed: $error');
    debugPrintStack(stackTrace: stackTrace);
  }
}

/// 请求存储权限的异步函数
Future<void> requestStoragePermission() async {
  for (final permission in [Permission.photos, Permission.storage]) {
    await _runStartupStep('Requesting $permission', () async {
      if (await permission.isDenied) {
        await permission.request();
      }
    });
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return DynamicColorBuilder(
      builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
        ColorScheme lightColorScheme;
        ColorScheme darkColorScheme;

        if (lightDynamic != null && darkDynamic != null) {
          lightColorScheme = lightDynamic.harmonized();
          darkColorScheme = darkDynamic.harmonized();
        } else {
          lightColorScheme = ColorScheme.fromSeed(seedColor: Color(0xFFDDAACC));
          darkColorScheme = ColorScheme.fromSeed(
            seedColor: Color(0xFFDDAACC),
            brightness: Brightness.dark,
          );
        }

        return MaterialApp(
          title: 'PJSK Sticker',
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          theme: ThemeData(colorScheme: lightColorScheme),
          darkTheme: ThemeData(colorScheme: darkColorScheme),
          home: AppPage(),
        );
      },
    );
  }
}
