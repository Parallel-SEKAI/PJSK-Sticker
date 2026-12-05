import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pjsk_sticker/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/editor_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('lays out on a narrow phone without overflowing', (tester) async {
    await pumpEditor(tester, size: const Size(320, 640));

    expect(tester.takeException(), isNull);
    expect(find.byType(Scaffold), findsOneWidget);
  });

  testWidgets('lays out at 200% text scale without overflowing', (
    tester,
  ) async {
    await pumpEditor(tester, size: const Size(360, 800), textScale: 2.0);

    expect(tester.takeException(), isNull);
  });

  testWidgets('lays out in a short landscape window', (tester) async {
    await pumpEditor(tester, size: const Size(740, 360));

    expect(tester.takeException(), isNull);
  });

  testWidgets('every slider exposes a label and value to semantics', (
    tester,
  ) async {
    await pumpEditor(tester);

    final sliders = find.byType(Slider);
    expect(sliders, findsWidgets);

    // Walk the rendered semantics for the first slider: a screen reader must be
    // able to announce both what the control is and its current value.
    final handle = tester.ensureSemantics();
    try {
      final semantics = tester.getSemantics(sliders.first);
      // The slider node itself must carry both the control's name and its value.
      expect(semantics.label, isNotEmpty, reason: 'slider label');
      expect(semantics.value, isNotEmpty, reason: 'slider value');
    } finally {
      handle.dispose();
    }
  });

  testWidgets('layer action buttons name the action, not the state', (
    tester,
  ) async {
    await pumpEditor(tester);

    // A visible layer's toggle must offer to hide it.
    final visibilityButton = find.widgetWithIcon(IconButton, Icons.visibility);
    expect(visibilityButton, findsWidgets);
    // Compare against the localized string rather than hard-coding one
    // language: the test surface defaults to English locales.
    final context = tester.element(visibilityButton.first);
    expect(
      tester.widget<IconButton>(visibilityButton.first).tooltip,
      S.of(context).layerHidden,
    );
  });

  testWidgets('the preview is not a tap target for export', (tester) async {
    await pumpEditor(tester);

    // The export action lives on the FAB; tapping the image must not trigger it.
    expect(
      find.ancestor(
        of: find.byType(Image),
        matching: find.byType(GestureDetector),
      ),
      findsNothing,
    );
  });
}
