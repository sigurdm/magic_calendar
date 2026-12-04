import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/dornach_boundaries.dart';
import '../../services/ephemeris_service.dart';
import '../theme/goethean_palette.dart';
import '../theme/system_font_cache.dart';
import 'organic_vessel_container.dart';

/// Widget displaying planetary positions across the zodiac ribbon.
final class PlanetaryRibbon extends StatefulWidget {
  /// Notifier for currently selected date/time.
  final ValueListenable<DateTime> timeNotifier;

  /// Ephemeris service.
  final EphemerisService ephemeris;

  /// Height of ribbon widget.
  final double height;

  /// Creates a [PlanetaryRibbon].
  const PlanetaryRibbon({
    super.key,
    required this.timeNotifier,
    required this.ephemeris,
    this.height = 64,
  });

  @override
  State<PlanetaryRibbon> createState() => _PlanetaryRibbonState();
}

final class _PlanetaryRibbonState extends State<PlanetaryRibbon> {
  int? _lastBucket;
  final ValueNotifier<({List<PlanetInfo> planets, double centerLongitude})>
  _ribbonState = ValueNotifier((planets: const [], centerLongitude: 0.0));

  @override
  void initState() {
    super.initState();
    widget.timeNotifier.addListener(_onTimeChanged);
    _computeForTime(widget.timeNotifier.value);
  }

  @override
  void didUpdateWidget(covariant PlanetaryRibbon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.timeNotifier != widget.timeNotifier) {
      oldWidget.timeNotifier.removeListener(_onTimeChanged);
      widget.timeNotifier.addListener(_onTimeChanged);
    }
    if (oldWidget.ephemeris != widget.ephemeris ||
        oldWidget.timeNotifier != widget.timeNotifier) {
      _lastBucket = null;
      _computeForTime(widget.timeNotifier.value);
    }
  }

  @override
  void dispose() {
    widget.timeNotifier.removeListener(_onTimeChanged);
    _ribbonState.dispose();
    super.dispose();
  }

  void _onTimeChanged() {
    _computeForTime(widget.timeNotifier.value);
  }

  void _computeForTime(DateTime time) {
    // Quantize to 30-minute buckets (Moon moves ~0.27° = <1px in 30 min) so
    // live timeline scrubbing doesn't hammer Sweph or repaint on every frame.
    final bucket = time.millisecondsSinceEpoch ~/ 1800000;
    if (_lastBucket == bucket && _ribbonState.value.planets.isNotEmpty) {
      return;
    }
    _lastBucket = bucket;
    final quantizedTime = DateTime.fromMillisecondsSinceEpoch(
      bucket * 1800000,
      isUtc: time.isUtc,
    );
    final planets = widget.ephemeris.getPlanets(quantizedTime);
    double moonLon = 0.0;
    for (final p in planets) {
      if (p.name == 'Moon') {
        moonLon = p.longitude;
        break;
      }
    }
    final quantizedCenterLon = (moonLon * 20.0).round() / 20.0;
    _ribbonState.value = (
      planets: planets,
      centerLongitude: quantizedCenterLon,
    );
  }

  @override
  Widget build(BuildContext context) {
    final safeHeight = widget.height.isFinite && widget.height > 0
        ? widget.height
        : 0.0;
    return RepaintBoundary(
      child: SizedBox(
        height: safeHeight + 8,
        width: double.infinity,
        child: OrganicVesselContainer.inset(
          padding: const EdgeInsets.all(4),
          accentColor: GoetheanPalette.aspectGold,
          seed: 4.2,
          // Keep the dynamic ribbon in its own inner RepaintBoundary so
          // updating planetary positions never repaints the outer vessel blurs.
          child: RepaintBoundary(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child:
                  ValueListenableBuilder<
                    ({List<PlanetInfo> planets, double centerLongitude})
                  >(
                    valueListenable: _ribbonState,
                    builder: (context, data, _) {
                      return CustomPaint(
                        isComplex: true,
                        size: Size(double.infinity, safeHeight),
                        painter: RibbonPainter(
                          planets: data.planets,
                          centerLongitude: data.centerLongitude,
                          repaint: SystemFontCache.repaintListenable,
                        ),
                      );
                    },
                  ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Painter for drawing constellation boundaries and planet markers.
final class RibbonPainter extends CustomPainter {
  /// List of planets to draw.
  final List<PlanetInfo> planets;

  /// Center longitude reference.
  final double centerLongitude;

  /// Whether to render feathered watercolor washes, ecliptic sine wave, and planet halos.
  final bool organicFlow;

  /// Whether to use the Goethean nature palette for zodiac elements.
  final bool warmPalette;

  static int _zodiacCacheFontEpoch = -1;
  static final Map<(String, bool, bool), TextPainter> _zodiacPainterCache = {};
  static final Map<Color, Paint> _planetHaloPaintCache = {};
  static final Map<Color, Paint> _planetFillPaintCache = {};
  static final Map<(Color, double), Paint> _flatBandPaintCache = {};

  /// Number of cached zodiac label [TextPainter]s currently stored in memory.
  @visibleForTesting
  static int get cachedZodiacPainterCount => _zodiacPainterCache.length;

  /// Clears cached zodiac label [TextPainter]s and disposes their paragraphs.
  @visibleForTesting
  static void clearTextCaches() {
    for (final painter in _zodiacPainterCache.values) {
      painter.dispose();
    }
    _zodiacPainterCache.clear();
  }

  static final Paint _eclipticWavePaint = Paint()
    ..color = GoetheanPalette.aspectGold.withValues(alpha: 0.26)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.4;

  static final Paint _refLineOrganicPaint = Paint()
    ..color = GoetheanPalette.aspectGold.withValues(alpha: 0.35)
    ..strokeWidth = 1.4;

  static final Paint _refLineFlatPaint = Paint()
    ..color = Colors.white12
    ..strokeWidth = 1.0;

  static final Paint _symbolShadowStrokePaint = Paint()
    ..color = const Color(0x99140F0A)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.9
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  static final Paint _symbolShadowFillPaint = Paint()
    ..color = const Color(0x99140F0A)
    ..style = PaintingStyle.fill;

  static final Paint _symbolWarmStrokePaint = Paint()
    ..color = const Color(0xFFF6ECD8)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.45
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  static final Paint _symbolWarmFillPaint = Paint()
    ..color = const Color(0xFFF6ECD8)
    ..style = PaintingStyle.fill;

  static final Paint _symbolWhiteStrokePaint = Paint()
    ..color = Colors.white
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.45
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  static final Paint _symbolWhiteFillPaint = Paint()
    ..color = Colors.white
    ..style = PaintingStyle.fill;

  // Pre-built vector astronomical glyphs centered around (0, 0) in a ~11x11 px
  // coordinate box so planetary symbols render identically and immediately on
  // all platforms (including Flutter Web without external symbol fonts).
  static final Path _sunStrokePath = Path()
    ..addOval(Rect.fromCircle(center: Offset.zero, radius: 4.8));

  static final Path _sunFillPath = Path()
    ..addOval(Rect.fromCircle(center: Offset.zero, radius: 1.5));

  // Waxing crescent (☽): outer circle centered at (-2.0, 0) r=5.2 through
  // horns (-4.0, ±4.8) and outer belly (+3.2, 0); inner semicircle centered
  // at (-4.0, 0) r=4.8 through inner belly (+0.8, 0).
  static final Path _moonFillPath = Path()
    ..moveTo(-4.0, -4.8)
    ..arcToPoint(
      const Offset(-4.0, 4.8),
      radius: const Radius.circular(5.2),
      largeArc: true,
      clockwise: true,
    )
    ..arcToPoint(
      const Offset(-4.0, -4.8),
      radius: const Radius.circular(4.8),
      largeArc: false,
      clockwise: false,
    )
    ..close();

  static final Path _mercuryStrokePath = Path()
    ..addArc(
      Rect.fromCircle(center: const Offset(0, -6.1), radius: 2.8),
      0.12 * math.pi,
      0.76 * math.pi,
    )
    ..addOval(Rect.fromCircle(center: const Offset(0, -0.5), radius: 2.8))
    ..moveTo(0, 2.3)
    ..lineTo(0, 5.9)
    ..moveTo(-2.5, 4.1)
    ..lineTo(2.5, 4.1);

  static final Path _venusStrokePath = Path()
    ..addOval(Rect.fromCircle(center: const Offset(0, -1.9), radius: 3.3))
    ..moveTo(0, 1.4)
    ..lineTo(0, 5.8)
    ..moveTo(-2.7, 3.7)
    ..lineTo(2.7, 3.7);

  static final Path _marsStrokePath = Path()
    ..addOval(Rect.fromCircle(center: const Offset(-1.3, 1.4), radius: 3.3))
    ..moveTo(1.03, -0.93)
    ..lineTo(4.6, -4.5)
    ..moveTo(1.7, -4.5)
    ..lineTo(4.6, -4.5)
    ..lineTo(4.6, -1.6);

  static final Path _jupiterStrokePath = Path()
    ..moveTo(-3.9, -2.5)
    ..cubicTo(-3.7, -5.6, -0.3, -5.6, -0.3, -2.5)
    ..cubicTo(-0.3, -0.3, -2.5, 0.9, -4.3, 1.6)
    ..lineTo(4.4, 1.6)
    ..moveTo(2.0, -4.4)
    ..lineTo(2.0, 5.6);

  static final Path _saturnStrokePath = Path()
    ..moveTo(-4.3, -3.5)
    ..lineTo(-0.2, -3.5)
    ..moveTo(-2.2, -5.6)
    ..lineTo(-2.2, 4.2)
    ..moveTo(-2.2, -0.2)
    ..cubicTo(-0.3, -2.3, 2.7, -1.6, 2.3, 1.0)
    ..cubicTo(1.9, 3.1, 0.7, 4.8, 2.3, 5.4)
    ..cubicTo(3.1, 5.7, 3.9, 5.2, 4.3, 4.4);

  static final Path _unknownPlanetFillPath = Path()
    ..addOval(Rect.fromCircle(center: Offset.zero, radius: 2.0));

  static const Map<String, double> _planetYOffsets = {
    'Moon': -9.0,
    'Venus': -6.0,
    'Jupiter': -3.0,
    'Sun': 0.0,
    'Saturn': 3.0,
    'Mars': 6.0,
    'Mercury': 9.0,
  };

  /// Creates a [RibbonPainter].
  const RibbonPainter({
    required this.planets,
    required this.centerLongitude,
    this.organicFlow = true,
    this.warmPalette = true,
    super.repaint,
  });

  static TextPainter _getZodiacPainter(
    String label,
    bool warmOrOrganic,
    bool organicFlow,
  ) {
    final currentEpoch = SystemFontCache.epoch;
    if (_zodiacCacheFontEpoch != currentEpoch) {
      clearTextCaches();
      _zodiacCacheFontEpoch = currentEpoch;
    }
    final key = (label, warmOrOrganic, organicFlow);
    if (_zodiacPainterCache[key] case final cached?) {
      return cached;
    }
    final textPainter = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          fontFamily: 'Outfit',
          color: warmOrOrganic
              ? const Color(0xFFE8DCC8).withValues(alpha: 0.45)
              : Colors.white24,
          fontSize: 9,
          letterSpacing: organicFlow ? 0.8 : 0.0,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: ui.TextDirection.ltr,
    )..layout();
    _zodiacPainterCache[key] = textPainter;
    return textPainter;
  }

  /// Paints the classical astronomical glyph for [planetName] centered at [center].
  @visibleForTesting
  static void paintPlanetGlyph(
    Canvas canvas,
    String planetName,
    Offset center, {
    required bool warmOrOrganic,
    double scale = 1.0,
  }) {
    final strokePaint = warmOrOrganic
        ? _symbolWarmStrokePaint
        : _symbolWhiteStrokePaint;
    final fillPaint = warmOrOrganic
        ? _symbolWarmFillPaint
        : _symbolWhiteFillPaint;

    canvas.save();
    canvas.translate(center.dx, center.dy);
    if (scale != 1.0) {
      canvas.scale(scale, scale);
    }

    switch (planetName) {
      case 'Sun':
        canvas.drawPath(_sunStrokePath, _symbolShadowStrokePaint);
        canvas.drawPath(_sunFillPath, _symbolShadowFillPaint);
        canvas.drawPath(_sunStrokePath, strokePaint);
        canvas.drawPath(_sunFillPath, fillPaint);
      case 'Moon':
        canvas.drawPath(_moonFillPath, _symbolShadowStrokePaint);
        canvas.drawPath(_moonFillPath, fillPaint);
      case 'Mercury':
        canvas.drawPath(_mercuryStrokePath, _symbolShadowStrokePaint);
        canvas.drawPath(_mercuryStrokePath, strokePaint);
      case 'Venus':
        canvas.drawPath(_venusStrokePath, _symbolShadowStrokePaint);
        canvas.drawPath(_venusStrokePath, strokePaint);
      case 'Mars':
        canvas.drawPath(_marsStrokePath, _symbolShadowStrokePaint);
        canvas.drawPath(_marsStrokePath, strokePaint);
      case 'Jupiter':
        canvas.drawPath(_jupiterStrokePath, _symbolShadowStrokePaint);
        canvas.drawPath(_jupiterStrokePath, strokePaint);
      case 'Saturn':
        canvas.drawPath(_saturnStrokePath, _symbolShadowStrokePaint);
        canvas.drawPath(_saturnStrokePath, strokePaint);
      default:
        canvas.drawPath(_unknownPlanetFillPath, _symbolShadowStrokePaint);
        canvas.drawPath(_unknownPlanetFillPath, fillPaint);
    }

    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 ||
        size.height <= 0 ||
        !size.width.isFinite ||
        !size.height.isFinite) {
      return;
    }

    const double visibleRange = 360.0;
    final double degreeWidth = size.width / visibleRange;
    final double safeCenterLon = centerLongitude.isFinite
        ? centerLongitude
        : 0.0;
    final double startLon = safeCenterLon - 180.0;
    final bool warmOrOrganic = organicFlow || warmPalette;

    double getX(double lon) {
      double relativeLon = (lon - startLon) % 360.0;
      if (relativeLon < 0) {
        relativeLon += 360.0;
      }
      return relativeLon * degreeWidth;
    }

    final count = dornachBoundaries.length;
    for (int i = 0; i < count; i++) {
      final boundary = dornachBoundaries[i];
      final nextBoundary = dornachBoundaries[(i + 1) % count];
      final baseColor = _getColorForElement(boundary.element);
      final nextColor = _getColorForElement(nextBoundary.element);
      final alpha = organicFlow ? 0.20 : 0.10;

      final double x1 = getX(boundary.startDegree);
      final double x2 = getX(boundary.endDegree);

      Paint buildBandPaint(double left, double width) {
        if (!organicFlow || width <= 4) {
          final flatKey = (baseColor, alpha);
          return _flatBandPaintCache[flatKey] ??= (Paint()
            ..color = baseColor.withValues(alpha: alpha)
            ..style = PaintingStyle.fill);
        }
        final rect = Rect.fromLTWH(left, 0, width, size.height);
        return Paint()
          ..shader = LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              baseColor.withValues(alpha: alpha * 0.95),
              baseColor.withValues(alpha: alpha * 1.15),
              Color.lerp(baseColor, nextColor, 0.5)!.withValues(alpha: alpha),
            ],
            stops: const [0.0, 0.72, 1.0],
          ).createShader(rect);
      }

      if (x2 < x1) {
        final w1 = size.width - x1;
        canvas.drawRect(
          Rect.fromLTWH(x1, 0, w1, size.height),
          buildBandPaint(x1, w1),
        );
        canvas.drawRect(
          Rect.fromLTWH(0, 0, x2, size.height),
          buildBandPaint(0, x2),
        );
      } else {
        final w = x2 - x1;
        canvas.drawRect(
          Rect.fromLTWH(x1, 0, w, size.height),
          buildBandPaint(x1, w),
        );
      }

      double blockWidth = (boundary.endDegree - boundary.startDegree) % 360.0;
      if (blockWidth < 0) {
        blockWidth += 360.0;
      }

      if (blockWidth * degreeWidth > 15) {
        final label = boundary.name.substring(0, 3).toUpperCase();
        final textPainter = _getZodiacPainter(
          label,
          warmOrOrganic,
          organicFlow,
        );

        double labelX = x1 + (blockWidth * degreeWidth - textPainter.width) / 2;
        labelX = labelX % size.width;
        if (labelX < 0) {
          labelX += size.width;
        }

        textPainter.paint(canvas, Offset(labelX, size.height - 13.5));
      }
    }

    // Draw flowing golden ecliptic sine wave when organicFlow is enabled
    if (organicFlow) {
      final eclipticPath = Path();
      for (double x = 0; x <= size.width; x += 4.0) {
        final lonRad = ((startLon + x / degreeWidth) * math.pi) / 180.0;
        final y = (size.height * 0.46) - math.sin(lonRad) * 9.5;
        if (x == 0) {
          eclipticPath.moveTo(x, y);
        } else {
          eclipticPath.lineTo(x, y);
        }
      }
      canvas.drawPath(eclipticPath, _eclipticWavePaint);
    }

    final double heightScale = (size.height / 64.0).clamp(0.65, 1.25);
    final double glyphScale = (size.height / 64.0).clamp(0.72, 1.15);
    final double baseY = size.height * 0.52;
    final double orbRadius = (organicFlow ? 4.2 : 3.8) * heightScale;
    final double haloRadius = 8.2 * heightScale;
    final double symbolGap = 13.5 * heightScale;
    final double minOrbY = math.min(orbRadius + 2.0, size.height * 0.5);
    final double maxOrbY = math.max(minOrbY, size.height - 15.0);
    final double minSymbolY = math.min(6.5 * glyphScale, size.height * 0.5);
    final double maxSymbolY = math.max(minSymbolY, size.height - 18.0);
    final bool canMirrorSeam = size.width >= 24.0;

    for (final planet in planets) {
      if (!planet.longitude.isFinite) {
        continue;
      }
      final x = getX(planet.longitude);

      if (x < -20 || x > size.width + 20) {
        continue;
      }

      final yOffset = (_planetYOffsets[planet.name] ?? 0.0) * heightScale;
      final y = (baseY + yOffset).clamp(minOrbY, maxOrbY);
      final symbolY = (y - symbolGap).clamp(minSymbolY, maxSymbolY);
      final pColor = _getPlanetColor(planet.name);

      void paintMarkerAt(double drawX) {
        if (organicFlow) {
          // Soft watercolor halo around each planet orb
          final haloPaint = _planetHaloPaintCache[pColor] ??= (Paint()
            ..color = pColor.withValues(alpha: 0.35)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.0));
          canvas.drawCircle(Offset(drawX, y), haloRadius, haloPaint);
        }

        final fillPaint = _planetFillPaintCache[pColor] ??= (Paint()
          ..color = pColor
          ..style = PaintingStyle.fill);

        canvas.drawCircle(Offset(drawX, y), orbRadius, fillPaint);

        paintPlanetGlyph(
          canvas,
          planet.name,
          Offset(drawX, symbolY),
          warmOrOrganic: warmOrOrganic,
          scale: glyphScale,
        );
      }

      paintMarkerAt(x);
      // Mirror planets near the 0°/360° seam so glyphs never clip mid-stroke.
      if (canMirrorSeam) {
        if (x < 12.0) {
          paintMarkerAt(x + size.width);
        } else if (x > size.width - 12.0) {
          paintMarkerAt(x - size.width);
        }
      }
    }

    canvas.drawLine(
      Offset(size.width / 2, 0),
      Offset(size.width / 2, size.height),
      organicFlow ? _refLineOrganicPaint : _refLineFlatPaint,
    );
  }

  Color _getColorForElement(String element) {
    if (warmPalette || organicFlow) {
      switch (element) {
        case 'Earth':
          return GoetheanPalette.rootEarth;
        case 'Water':
          return GoetheanPalette.leafWater;
        case 'Air':
          return GoetheanPalette.flowerAir;
        case 'Fire':
          return GoetheanPalette.fruitWarmth;
        default:
          return GoetheanPalette.neutralRest;
      }
    }
    switch (element) {
      case 'Earth':
        return const Color(0xFF8D6E63);
      case 'Water':
        return const Color(0xFF66BB6A);
      case 'Air':
        return const Color(0xFFAB47BC);
      case 'Fire':
        return const Color(0xFFFFA726);
      default:
        return Colors.grey;
    }
  }

  Color _getPlanetColor(String name) {
    switch (name) {
      case 'Sun':
        return const Color(0xFFFBC02D);
      case 'Moon':
        return const Color(0xFFFFF9C4);
      case 'Mercury':
        return const Color(0xFFB0BEC5);
      case 'Venus':
        return const Color(0xFF81C784);
      case 'Mars':
        return const Color(0xFFE57373);
      case 'Jupiter':
        return const Color(0xFFFFB74D);
      case 'Saturn':
        return const Color(0xFFA1887F);
      default:
        return Colors.white;
    }
  }

  static bool _samePlanets(List<PlanetInfo> a, List<PlanetInfo> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      final pa = a[i];
      final pb = b[i];
      if (pa.name != pb.name || (pa.longitude - pb.longitude).abs() > 0.02) {
        return false;
      }
    }
    return true;
  }

  @override
  bool shouldRepaint(covariant RibbonPainter oldDelegate) {
    return (oldDelegate.centerLongitude - centerLongitude).abs() > 0.01 ||
        oldDelegate.organicFlow != organicFlow ||
        oldDelegate.warmPalette != warmPalette ||
        !_samePlanets(oldDelegate.planets, planets);
  }
}
