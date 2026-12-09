import 'package:material_ui/material_ui.dart';

import '../config/app_colors.dart';
import 'auth_gate.dart';

/// Animated splash: a straight upright K, then E, N, Z and A slide in
/// one after another from the right until KENZA is complete,
/// followed by the red-to-blue underline from the approved preview.
class KenzaSplashScreen extends StatefulWidget {
  const KenzaSplashScreen({super.key});

  /// Total splash animation time before moving on to the app.
  static const Duration animationDuration = Duration(milliseconds: 4000);

  @override
  State<KenzaSplashScreen> createState() => _KenzaSplashScreenState();
}

class _KenzaSplashScreenState extends State<KenzaSplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: KenzaSplashScreen.animationDuration,
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _goToApp();
        }
      });
    _controller.forward();
  }

  void _goToApp() {
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        pageBuilder: (_, __, ___) => const AuthGate(),
        transitionDuration: const Duration(milliseconds: 350),
        transitionsBuilder: (_, animation, __, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Center(
        child: KenzaSplashAnimation(progress: _controller),
      ),
    );
  }
}

/// The KENZA assembly animation, driven by [progress] from 0 to 1.
/// Kept separate from the screen so it can be widget-tested directly.
class KenzaSplashAnimation extends StatelessWidget {
  const KenzaSplashAnimation({super.key, required this.progress});

  final Animation<double> progress;

  static const List<String> _letters = <String>['K', 'E', 'N', 'Z', 'A'];
  static const double _wordWidth = 260;

  /// Eased 0..1 value for the item entering at [index]
  /// (0 = K, 1..4 = E, N, Z, A).
  double _itemValue(double t, int index) {
    final start = 0.05 + index * 0.11;
    const span = 0.22;
    final raw = ((t - start) / span).clamp(0.0, 1.0);
    return Curves.easeOutCubic.transform(raw);
  }

  Widget _entering(double t, int index, Widget child) {
    final value = _itemValue(t, index);
    return Opacity(
      opacity: (value * 2.5).clamp(0.0, 1.0),
      child: Transform.translate(
        // Slide in from the right, settling into the word.
        offset: Offset((1 - value) * 420, 0),
        child: Transform.scale(
          scale: 1.15 - 0.15 * value,
          child: child,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Kenza',
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: AnimatedBuilder(
            animation: progress,
            builder: (context, _) {
              final t = progress.value;
              final underline = Curves.easeOutCubic
                  .transform(((t - 0.68) / 0.2).clamp(0.0, 1.0));
              return SizedBox(
                width: _wordWidth,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            for (var i = 0; i < _letters.length; i++)
                              _entering(
                                t,
                                i,
                                Text(
                                  _letters[i],
                                  style: TextStyle(
                                    fontSize: 74,
                                    height: 1,
                                    fontWeight: FontWeight.w900,
                                    // Straight upright K in red; the rest
                                    // of KENZA stays blue.
                                    color: i == 0
                                        ? AppColors.primary
                                        : AppColors.secondary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 18),
                    Container(
                      width: _wordWidth * underline,
                      height: 5,
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [AppColors.primary, AppColors.secondary],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
