import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pjsk_sticker/l10n/app_localizations.dart';
import 'package:pjsk_sticker/pages/sticker.dart';

/// Pumps the sticker editor with localization at a given window size.
///
/// Editor controls are laid out below the preview, so the default 800x600 test
/// surface is too small; callers pass an explicit size instead.
Future<void> pumpEditor(
  WidgetTester tester, {
  Size size = const Size(1200, 2400),
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        );
      },
      home: const StickerPage(),
    ),
  );
  await settleEditor(tester);
}

/// Advances a fixed number of frames.
///
/// The editor schedules debounced renders and timers, so `pumpAndSettle` never
/// settles; fixed pumping is the reliable way to observe the settled UI here.
Future<void> settleEditor(WidgetTester tester, {int frames = 8}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
