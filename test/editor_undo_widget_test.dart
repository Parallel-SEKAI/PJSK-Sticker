import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pjsk_sticker/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/editor_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('undo and redo buttons track history availability', (
    tester,
  ) async {
    await pumpEditor(tester);

    double opacityOf(WidgetTester t) =>
        t.widget<Slider>(find.byType(Slider).first).value;

    final undoButton = find.widgetWithIcon(IconButton, Icons.undo);
    final redoButton = find.widgetWithIcon(IconButton, Icons.redo);

    // Nothing edited yet: both directions are unavailable.
    expect(tester.widget<IconButton>(undoButton).onPressed, isNull);
    expect(tester.widget<IconButton>(redoButton).onPressed, isNull);

    final before = opacityOf(tester);
    final slider = find.byType(Slider).first;
    await tester.drag(slider, const Offset(-40, 0));
    await settleEditor(tester);

    expect(opacityOf(tester), isNot(before));
    expect(tester.widget<IconButton>(undoButton).onPressed, isNotNull);

    // Undo restores the original value and enables redo.
    await tester.tap(undoButton);
    await settleEditor(tester);

    expect(opacityOf(tester), closeTo(before, 0.001));
    expect(tester.widget<IconButton>(redoButton).onPressed, isNotNull);

    // Redo re-applies the change.
    await tester.tap(redoButton);
    await settleEditor(tester);

    expect(opacityOf(tester), isNot(before));
  });

  testWidgets('a slider drag collapses into a single undo step', (
    tester,
  ) async {
    await pumpEditor(tester);

    final slider = find.byType(Slider).first;
    final undoButton = find.widgetWithIcon(IconButton, Icons.undo);

    // Several drags on the same control form one continuous action.
    for (var i = 0; i < 3; i++) {
      await tester.drag(slider, const Offset(-15, 0));
      await settleEditor(tester);
    }

    await tester.tap(undoButton);
    await settleEditor(tester);

    // One undo returns to the starting value rather than stepping back once.
    expect(tester.widget<IconButton>(undoButton).onPressed, isNull);
  });

  testWidgets('ctrl+z undoes the last change', (tester) async {
    await pumpEditor(tester);

    final slider = find.byType(Slider).first;
    final before = tester.widget<Slider>(slider).value;

    await tester.drag(slider, const Offset(-40, 0));
    await settleEditor(tester);
    expect(tester.widget<Slider>(slider).value, isNot(before));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settleEditor(tester);

    expect(tester.widget<Slider>(slider).value, closeTo(before, 0.001));
  });

  testWidgets('the app renders the localized undo tooltip', (tester) async {
    await pumpEditor(tester);

    final context = tester.element(find.byType(Scaffold));
    expect(S.of(context).undo, isNotEmpty);
    expect(S.of(context).redo, isNotEmpty);
  });
}
