import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cacao_app_prototype/core/staff_session.dart';
import 'package:cacao_app_prototype/main.dart';

void main() {
  testWidgets('Unconfigured platform cannot enter Home', (
    WidgetTester tester,
  ) async {
    // Build our app and trigger a frame.
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authUserProvider.overrideWith((ref) => Stream.value(null))],
        child: const CacaoApp(),
      ),
    );
    await tester.pump();

    // Advance time past the initial 1-second delay and animation
    await tester.pump(const Duration(milliseconds: 3500));
    await tester.pumpAndSettle();

    // Verify that the title and login elements exist
    expect(
      find.text('This platform is not configured for sign-in.'),
      findsOneWidget,
    );
  });
}
