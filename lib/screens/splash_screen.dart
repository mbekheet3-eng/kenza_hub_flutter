import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../config/app_colors.dart';
import '../services/deep_link_service.dart';
import 'auth_gate.dart';

/// Animated splash: "Kenza" is written left to right in a freehand brush
/// script, like handwriting — the K in Kanza red, "enza" in Kanza blue,
/// on white. A small loading arc appears near the bottom once the writing
/// is nearly done. Drawn entirely in code, so it adds no asset weight.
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
    _controller =
        AnimationController(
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
    // Open any product deep link that arrived during the splash.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => DeepLinkService.markAppReady(),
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
      body: KenzaSplashAnimation(progress: _controller),
    );
  }
}

/// The brush-writing animation, driven by [progress] from 0 to 1.
/// Kept separate from the screen so it can be widget-tested directly.
class KenzaSplashAnimation extends StatelessWidget {
  const KenzaSplashAnimation({super.key, required this.progress});

  final Animation<double> progress;

  // Design box the stroke coordinates below are authored in.
  static const double _boxWidth = 560;
  static const double _boxHeight = 260;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Kenza',
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: AnimatedBuilder(
          animation: progress,
          builder: (context, _) {
            final t = progress.value;
            return LayoutBuilder(
              builder: (context, constraints) {
                final wordWidth = math.min(constraints.maxWidth * 0.84, 520.0);
                final wordHeight = wordWidth * _boxHeight / _boxWidth;
                return Stack(
                  children: [
                    Center(
                      child: CustomPaint(
                        size: Size(wordWidth, wordHeight),
                        painter: _BrushKenzaPainter(t),
                      ),
                    ),
                    // Loading arc near the bottom, fading in as the
                    // writing finishes (from ~2.55s of the 4s splash).
                    if (t > 0.6375)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 104,
                        child: Center(
                          child: CustomPaint(
                            size: const Size(52, 52),
                            painter: _LoadingArcPainter(t),
                          ),
                        ),
                      ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// One brush stroke: centreline control points, colour and width scale.
class _Stroke {
  const _Stroke(this.points, this.color, [this.widthScale = 1.0]);

  final List<Offset> points;
  final Color color;
  final double widthScale;
}

/// Brush-script "Kenza" strokes in writing order, left to right.
/// Baseline ~ y=195, lowercase top ~ y=105, capital K rises to y=25.
const List<_Stroke> _strokes = <_Stroke>[
  // K stem: entry swash, tall stem down to the baseline with a foot flick.
  _Stroke(<Offset>[
    Offset(38, 150),
    Offset(58, 96),
    Offset(76, 44),
    Offset(88, 26),
    Offset(84, 74),
    Offset(76, 132),
    Offset(70, 182),
    Offset(74, 198),
    Offset(92, 196),
  ], AppColors.primary),
  // K upper arm: in from the right down to the stem.
  _Stroke(<Offset>[
    Offset(150, 52),
    Offset(126, 78),
    Offset(102, 108),
    Offset(84, 132),
  ], AppColors.primary),
  // K leg: out from the junction, sweeping down-right with a tail.
  _Stroke(<Offset>[
    Offset(92, 126),
    Offset(116, 156),
    Offset(140, 188),
    Offset(158, 200),
    Offset(172, 194),
  ], AppColors.primary),
  // e: crossbar, open eye loop, open bowl. Thinner brush so the eye
  // stays open and the letter reads clearly as an e.
  _Stroke(
    <Offset>[
      Offset(192, 146),
      Offset(216, 140),
      Offset(240, 140),
      Offset(244, 124),
      Offset(232, 106),
      Offset(212, 106),
      Offset(198, 124),
      Offset(194, 154),
      Offset(200, 182),
      Offset(220, 197),
      Offset(244, 193),
      Offset(258, 178),
    ],
    AppColors.secondary,
    0.72,
  ),
  // n: stem down, back up, arch over, down with an exit flick.
  _Stroke(<Offset>[
    Offset(272, 196),
    Offset(276, 150),
    Offset(280, 112),
    Offset(284, 196),
    Offset(292, 146),
    Offset(306, 114),
    Offset(326, 106),
    Offset(340, 122),
    Offset(342, 160),
    Offset(340, 194),
    Offset(352, 198),
    Offset(362, 190),
  ], AppColors.secondary),
  // z: top curve, diagonal down, bottom curve with a tail.
  _Stroke(<Offset>[
    Offset(378, 122),
    Offset(396, 106),
    Offset(420, 104),
    Offset(432, 114),
    Offset(414, 146),
    Offset(392, 178),
    Offset(382, 194),
    Offset(402, 200),
    Offset(426, 194),
    Offset(436, 184),
  ], AppColors.secondary),
  // a: bowl, then stem down with an exit swash.
  _Stroke(<Offset>[
    Offset(504, 118),
    Offset(482, 108),
    Offset(464, 124),
    Offset(460, 156),
    Offset(468, 184),
    Offset(488, 196),
    Offset(506, 186),
    Offset(512, 150),
    Offset(514, 116),
    Offset(516, 158),
    Offset(518, 192),
    Offset(530, 200),
    Offset(548, 188),
  ], AppColors.secondary),
];

/// Smooths control points with a Catmull-Rom spline, as in the preview.
List<Offset> _smooth(List<Offset> points, {int samplesPerSegment = 16}) {
  final pts = <Offset>[points.first, ...points, points.last];
  final out = <Offset>[];
  for (var i = 1; i < pts.length - 2; i++) {
    final p0 = pts[i - 1], p1 = pts[i], p2 = pts[i + 1], p3 = pts[i + 2];
    for (var j = 0; j < samplesPerSegment; j++) {
      final t = j / samplesPerSegment;
      final t2 = t * t, t3 = t2 * t;
      out.add(
        Offset(
          0.5 *
              ((2 * p1.dx) +
                  (-p0.dx + p2.dx) * t +
                  (2 * p0.dx - 5 * p1.dx + 4 * p2.dx - p3.dx) * t2 +
                  (-p0.dx + 3 * p1.dx - 3 * p2.dx + p3.dx) * t3),
          0.5 *
              ((2 * p1.dy) +
                  (-p0.dy + p2.dy) * t +
                  (2 * p0.dy - 5 * p1.dy + 4 * p2.dy - p3.dy) * t2 +
                  (-p0.dy + 3 * p1.dy - 3 * p2.dy + p3.dy) * t3),
        ),
      );
    }
  }
  out.add(points.last);
  return out;
}

double _polylineLength(List<Offset> pts) {
  var length = 0.0;
  for (var i = 0; i < pts.length - 1; i++) {
    length += (pts[i + 1] - pts[i]).distance;
  }
  return length;
}

class _BrushKenzaPainter extends CustomPainter {
  _BrushKenzaPainter(this.progress);

  /// Overall splash progress, 0 to 1 over 4 seconds.
  final double progress;

  // Writing runs from 0.15s to 3.0s of the 4s splash.
  static const double _writeStart = 0.15 / 4;
  static const double _writeEnd = 3.0 / 4;

  static final List<List<Offset>> _smoothed = <List<Offset>>[
    for (final stroke in _strokes) _smooth(stroke.points),
  ];
  static final List<double> _lengths = <double>[
    for (final pts in _smoothed) _polylineLength(pts),
  ];
  static final double _totalLength = _lengths.fold(
    0.0,
    (sum, length) => sum + length,
  );

  double get _writeFraction {
    final raw = ((progress - _writeStart) / (_writeEnd - _writeStart)).clamp(
      0.0,
      1.0,
    );
    // Smoothstep ease, matching the approved preview.
    return raw * raw * (3 - 2 * raw);
  }

  /// Brush width: thin on upstrokes, thick on downstrokes, tapered ends.
  double _brushWidth(Offset from, Offset to, double prog, double scale) {
    final delta = to - from;
    final seg = delta.distance == 0 ? 1.0 : delta.distance;
    final down = math.max(0.0, delta.dy / seg);
    final width = 17 + 19 * down;
    final taper =
        math.min(1.0, prog * 7 + 0.25) * math.min(1.0, (1 - prog) * 9 + 0.3);
    return math.max(3.0, width * taper * scale);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / KenzaSplashAnimation._boxWidth;
    canvas.scale(scale);
    var budget = _totalLength * _writeFraction;
    for (var s = 0; s < _strokes.length && budget > 0; s++) {
      final pts = _smoothed[s];
      final stroke = _strokes[s];
      final total = _lengths[s];
      final target = math.min(total, budget);
      budget -= total;
      final paint = Paint()
        ..color = stroke.color
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      var acc = 0.0;
      for (var i = 0; i < pts.length - 1; i++) {
        final seg = (pts[i + 1] - pts[i]).distance;
        if (acc >= target) break;
        final done = seg == 0 ? 1.0 : math.min(1.0, (target - acc) / seg);
        final end = Offset.lerp(pts[i], pts[i + 1], done)!;
        paint.strokeWidth = _brushWidth(
          pts[i],
          pts[i + 1],
          acc / total,
          stroke.widthScale,
        );
        canvas.drawLine(pts[i], end, paint);
        acc += seg;
      }
    }
  }

  @override
  bool shouldRepaint(_BrushKenzaPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class _LoadingArcPainter extends CustomPainter {
  _LoadingArcPainter(this.progress);

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    // Fade in over ~0.35s from 2.55s, rotating as it goes.
    final fade = ((progress * 4 - 2.55) / 0.35).clamp(0.0, 1.0);
    final paint = Paint()
      ..color = AppColors.secondary.withValues(alpha: fade)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    final start = (progress * 4 * 260) % 360;
    canvas.drawArc(
      Offset.zero & size,
      start * math.pi / 180,
      115 * math.pi / 180,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(_LoadingArcPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
