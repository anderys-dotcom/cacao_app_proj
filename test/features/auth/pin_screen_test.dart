import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:cacao_app_prototype/features/auth/presentation/pin_entry_screen.dart';
import 'package:cacao_app_prototype/features/auth/presentation/pin_controls.dart';
import 'package:cacao_app_prototype/features/auth/presentation/pin_setup_screen.dart';

void main() {
  testWidgets('PIN setup shows saving state and a retry message on timeout', (tester) async {
    final pending = Completer<void>();
    await tester.pumpWidget(MaterialApp(
      home: PinSetupScreen(onSetup: (_) => pending.future),
    ));
    for (var attempt = 0; attempt < 2; attempt++) {
      for (final digit in ['0', '1', '2', '3']) {
        await tester.tap(find.text(digit));
      }
      await tester.pump();
    }
    expect(find.text('Saving PIN…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    pending.completeError(TimeoutException('storage delayed'));
    await tester.pumpAndSettle();
    expect(find.text('Saving took too long. Please try again.'), findsOneWidget);
    expect(find.text('Create a PIN'), findsOneWidget);
  });

  testWidgets('PIN screens scroll on a short phone', (tester) async {
    tester.view.physicalSize = const Size(360, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: PinEntryScreen(
          length: 6,
          name: 'Maria',
          email: 'maria@example.com',
          attempts: 0,
          onEnter: (_, _) async => true,
          onSwitch: () async {},
          onForgot: () async {},
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Forgot PIN?'));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      MaterialApp(home: PinSetupScreen(onSetup: (_) async {})),
    );
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('0'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('PIN keypad fits a small phone and submits six digits', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String? submitted;
    await tester.pumpWidget(
      MaterialApp(
        home: PinEntryScreen(
          length: 6,
          name: 'Maria',
          email: 'maria@example.com',
          attempts: 0,
          onEnter: (pin, _) async {
            submitted = pin;
            return true;
          },
          onSwitch: () async {},
          onForgot: () async {},
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Welcome back, Maria'), findsOneWidget);
    for (final digit in ['0', '0', '1', '2', '3', '4']) {
      await tester.tap(find.text(digit));
    }
    await tester.pump();
    expect(submitted, '001234');
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('PIN setup uses the same keypad for create and confirm', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: PinSetupScreen(
          onSetup: (pin) async {
            saved = pin;
          },
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    for (var attempt = 0; attempt < 2; attempt++) {
      for (final digit in ['0', '1', '2', '3']) {
        await tester.tap(find.text(digit));
      }
      await tester.pump();
    }
    expect(saved, '0123');
  });

  testWidgets(
    'wrong PIN shows an error, then resets status on the next digit',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PinEntryScreen(
            length: 4,
            name: '',
            email: 'jane@gmail.com',
            attempts: 0,
            onEnter: (_, _) async => false,
            onSwitch: () async {},
            onForgot: () async {},
          ),
        ),
      );
      expect(find.text('Welcome back, j****@gmail.com'), findsOneWidget);
      for (final digit in ['1', '2', '3', '4']) {
        await tester.tap(find.text(digit));
      }
      await tester.pump();
      expect(find.text('Wrong PIN. 4 attempts left.'), findsOneWidget);
      expect(tester.widget<PinDots>(find.byType(PinDots)).wrong, isTrue);
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 10));
      await tester.tap(find.text('1'));
      await tester.pump();
      expect(find.text('Enter your PIN'), findsOneWidget);
      await tester.tap(find.text('Need Help?'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Contact your cooperative administrator for help signing in.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('PIN screen uses a dark surface in device dark mode', (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpWidget(
      MaterialApp(
        home: PinEntryScreen(
          length: 4,
          name: 'Maria',
          email: null,
          attempts: 0,
          onEnter: (_, _) async => true,
          onSwitch: () async {},
          onForgot: () async {},
        ),
      ),
    );
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      const Color(0xFF171512),
    );
  });

  testWidgets('backspace removes one digit and long press clears all', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PinEntryScreen(
          length: 4,
          name: 'Maria',
          email: null,
          attempts: 0,
          onEnter: (_, _) async => true,
          onSwitch: () async {},
          onForgot: () async {},
        ),
      ),
    );
    await tester.tap(find.text('1'));
    await tester.tap(find.text('2'));
    await tester.pump();
    expect(tester.widget<PinDots>(find.byType(PinDots)).filled, 2);
    await tester.tap(find.byTooltip('Backspace, long press to clear'));
    await tester.pump();
    expect(tester.widget<PinDots>(find.byType(PinDots)).filled, 1);
    await tester.longPress(find.byTooltip('Backspace, long press to clear'));
    await tester.pump();
    expect(tester.widget<PinDots>(find.byType(PinDots)).filled, 0);
  });
}
