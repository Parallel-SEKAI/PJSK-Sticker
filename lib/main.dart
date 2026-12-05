import 'package:flutter/material.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:pjsk_sticker/font_manager.dart';
import 'package:pjsk_sticker/l10n/app_localizations.dart';
import 'package:pjsk_sticker/pages/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Images are saved through MediaStore on Android, which needs no runtime
  // storage permission, so startup no longer blocks on a permission prompt.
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
