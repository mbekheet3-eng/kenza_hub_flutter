import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/screens/splash_screen.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('splash animation assembles icon-mark K with ENZA',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: KenzaSplashAnimation(
              progress: AlwaysStoppedAnimation<double>(1),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // The K is the app-icon mark image, followed by E, N, Z, A.
    expect(find.byType(Image), findsOneWidget);
    for (final letter in ['E', 'N', 'Z', 'A']) {
      expect(find.text(letter), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('splash animation starts before letters settle',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: KenzaSplashAnimation(
              progress: AlwaysStoppedAnimation<double>(0),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final opacities = tester
        .widgetList<Opacity>(find.byType(Opacity))
        .map((widget) => widget.opacity);
    expect(opacities.every((opacity) => opacity == 0), isTrue);
    expect(tester.takeException(), isNull);
  });
}
