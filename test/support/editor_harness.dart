import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pjsk_sticker/l10n/app_localizations.dart';
import 'package:pjsk_sticker/pages/sticker.dart';

/// Pumps the sticker editor with localization and a surface large enough that
/// the controls driven by tests are laid out.
Future<void> pumpEditor(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1200, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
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
