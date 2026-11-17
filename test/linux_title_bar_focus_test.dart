import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/presentation/widgets/custom_title_bar.dart';
import 'package:window_manager/window_manager.dart';

void main() {
  testWidgets('Linux close hover follows window focus', (tester) async {
    const channel = MethodChannel('window_manager');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'isMaximized') return false;
      if (call.method == 'isFocused') return true;
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: LinuxTitleBar(
            title: 'Test',
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            isUbuntuFuture: Future.value(false),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    for (final icon in [Icons.keyboard_arrow_down, Icons.keyboard_arrow_up]) {
      final button = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, icon),
      );
      expect(
        button.style!.overlayColor!.resolve({WidgetState.hovered}),
        Colors.white,
      );
      expect(
        button.style!.foregroundColor!.resolve({WidgetState.hovered}),
        Colors.black,
      );
    }

    Color hoverColor() {
      final button = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.close),
      );
      return button.style!.overlayColor!.resolve({WidgetState.hovered})!;
    }

    Color hoverIconColor() {
      final button = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.close),
      );
      return button.style!.foregroundColor!.resolve({WidgetState.hovered})!;
    }

    final focusedColor = hoverColor();
    expect(hoverIconColor(), Colors.black);
    for (final listener in windowManager.listeners) {
      listener.onWindowBlur();
    }
    await tester.pump();
    expect(
      HSLColor.fromColor(hoverColor()).lightness,
      lessThan(HSLColor.fromColor(focusedColor).lightness),
    );
    expect(hoverIconColor(), Colors.black);

    for (final listener in windowManager.listeners) {
      listener.onWindowFocus();
    }
    await tester.pump();
    expect(hoverColor(), focusedColor);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        home: Scaffold(
          body: LinuxTitleBar(
            title: 'Test',
            backgroundColor: Colors.white,
            foregroundColor: Colors.black,
            isUbuntuFuture: Future.value(false),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final icon in [Icons.keyboard_arrow_down, Icons.keyboard_arrow_up]) {
      final button = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, icon),
      );
      expect(
        button.style!.overlayColor!.resolve({WidgetState.hovered}),
        Colors.black,
      );
      expect(
        button.style!.foregroundColor!.resolve({WidgetState.hovered}),
        Colors.white,
      );
    }
    expect(hoverIconColor(), Colors.white);
  });
}
