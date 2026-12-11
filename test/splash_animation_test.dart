import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/screens/splash_screen.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('splash writes Kenza in brush script, no image or text letters', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: KenzaSplashAnimation(
            progress: AlwaysStoppedAnimation<double>(1),
          ),
        ),
      ),
    );
    await tester.pump();

    // The word is drawn in code: no image asset, no text letters.
    expect(find.byType(Image), findsNothing);
    for (final letter in ['K', 'E', 'N', 'Z', 'A', 'Kenza']) {
      expect(find.text(letter), findsNothing);
    }
    // Word painter plus the loading arc once writing is done.
    expect(
      find.descendant(
        of: find.byType(KenzaSplashAnimation),
        matching: find.byType(CustomPaint),
      ),
      findsNWidgets(2),
    );
    expect(
      KenzaSplashScreen.animationDuration,
      const Duration(milliseconds: 4000),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('splash starts blank and shows no loading arc yet', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: KenzaSplashAnimation(
            progress: AlwaysStoppedAnimation<double>(0),
          ),
        ),
      ),
    );
    await tester.pump();

    // Only the word painter is present; the arc appears near the end.
    expect(
      find.descendant(
        of: find.byType(KenzaSplashAnimation),
        matching: find.byType(CustomPaint),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
