import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:magic_calendar/src/services/ephemeris_service.dart';
import 'package:magic_calendar/src/ui/components/curved_text.dart';
import 'package:magic_calendar/src/ui/components/planetary_ribbon.dart';
import 'package:magic_calendar/src/ui/painters/infinite_timeline_painter.dart';
import 'package:magic_calendar/src/ui/theme/system_font_cache.dart';

final class _FakeEphemerisService implements EphemerisService {
  List<PlanetInfo> planets;

  _FakeEphemerisService(this.planets);

  @override
  List<PlanetInfo> getPlanets(DateTime time) => planets;

  @override
  SunriseSunsetInfo getSunriseSunset(DateTime date, double lat, double lon) =>
      SunriseSunsetInfo(
        sunrise: DateTime.utc(date.year, date.month, date.day, 4, 30),
        noon: DateTime.utc(date.year, date.month, date.day, 12, 30),
        sunset: DateTime.utc(date.year, date.month, date.day, 20, 30),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FontRepaintSpyPainter extends CustomPainter {
  int paintCount = 0;

  _FontRepaintSpyPainter() : super(repaint: SystemFontCache.repaintListenable);

  @override
  void paint(Canvas canvas, Size size) {
    paintCount++;
  }

  @override
  bool shouldRepaint(covariant _FontRepaintSpyPainter oldDelegate) => false;
}

const List<PlanetInfo> _allClassicalPlanets = <PlanetInfo>[
  PlanetInfo(name: 'Sun', longitude: 15.0),
  PlanetInfo(name: 'Moon', longitude: 180.0),
  PlanetInfo(name: 'Mercury', longitude: 65.0),
  PlanetInfo(name: 'Venus', longitude: 120.0),
  PlanetInfo(name: 'Mars', longitude: 235.0),
  PlanetInfo(name: 'Jupiter', longitude: 290.0),
  PlanetInfo(name: 'Saturn', longitude: 358.0),
];

void main() {
  group('RibbonPainter vector planetary glyphs', () {
    testWidgets(
      'paints all seven classical planet glyphs, unknown fallback, and seam wrap cleanly',
      (tester) async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);

        // Include planets right next to the 0°/360° seam (centerLongitude=180 => startLon=0)
        // plus an unknown body to verify the fallback dot path.
        const planets = <PlanetInfo>[
          ..._allClassicalPlanets,
          PlanetInfo(name: 'Chiron', longitude: 1.5),
          PlanetInfo(name: 'Ceres', longitude: 359.0),
        ];

        final painter = RibbonPainter(
          planets: planets,
          centerLongitude: 180.0,
          repaint: SystemFontCache.repaintListenable,
        );

        expect(
          () => painter.paint(canvas, const Size(800, 64)),
          returnsNormally,
        );
        expect(
          () => painter.paint(canvas, const Size(320, 40)),
          returnsNormally,
        );
        expect(
          () => painter.paint(canvas, const Size(16, 10)),
          returnsNormally,
        );
        expect(() => painter.paint(canvas, Size.zero), returnsNormally);
        expect(
          () => painter.paint(canvas, const Size(double.nan, 64)),
          returnsNormally,
        );

        final picture = recorder.endRecording();
        final byteData = await tester.runAsync(() async {
          final image = await picture.toImage(800, 64);
          try {
            return await image.toByteData(format: ui.ImageByteFormat.rawRgba);
          } finally {
            image.dispose();
          }
        });
        expect(byteData, isNotNull);

        // Verify non-transparent pixels exist in the Moon glyph region (centered at x=400,
        // upper half of the 64px ribbon, strictly below the top edge y=0).
        final bytes = byteData!.buffer.asUint8List();
        var moonGlyphPixels = 0;
        for (int y = 4; y <= 18; y++) {
          for (int x = 392; x <= 408; x++) {
            final alpha = bytes[(y * 800 + x) * 4 + 3];
            if (alpha > 128) moonGlyphPixels++;
          }
        }
        expect(
          moonGlyphPixels,
          greaterThan(15),
          reason: 'Moon vector glyph should be visible inside y=4..18 without top clipping',
        );

        // Verify the vector planet glyphs render opaque light pixels even when
        // painted on a clean transparent canvas without any text font loaded.
        for (final name in const [
          'Sun',
          'Moon',
          'Mercury',
          'Venus',
          'Mars',
          'Jupiter',
          'Saturn',
          'Unknown',
        ]) {
          final glyphBytes = await tester.runAsync(() async {
            final glyphRecorder = ui.PictureRecorder();
            final glyphCanvas = Canvas(glyphRecorder);
            RibbonPainter.paintPlanetGlyph(
              glyphCanvas,
              name,
              const Offset(16, 16),
              warmOrOrganic: true,
            );
            final glyphPicture = glyphRecorder.endRecording();
            final glyphImage = await glyphPicture.toImage(32, 32);
            try {
              return (await glyphImage.toByteData(
                format: ui.ImageByteFormat.rawRgba,
              ))!.buffer.asUint8List();
            } finally {
              glyphImage.dispose();
              glyphPicture.dispose();
            }
          });

          var litPixels = 0;
          for (int i = 0; i < glyphBytes!.length; i += 4) {
            // Warm parchment ivory (#F6ECD8) has high red/green/blue and alpha.
            if (glyphBytes[i] > 200 &&
                glyphBytes[i + 1] > 200 &&
                glyphBytes[i + 3] > 200) {
              litPixels++;
            }
          }
          expect(
            litPixels,
            greaterThan(6),
            reason: 'Vector glyph for $name must render visible ink pixels',
          );
        }

        picture.dispose();
      },
    );

    testWidgets(
      'PlanetaryRibbon renders and invalidates TextPainter caches on systemFonts change',
      (tester) async {
        RibbonPainter.clearTextCaches();
        CurvedTextPainter.clearCache();
        InfiniteTimelinePainter.clearTextPainterCache();

        final timeNotifier = ValueNotifier<DateTime>(
          DateTime.utc(2026, 6, 15, 12, 0),
        );
        addTearDown(timeNotifier.dispose);

        final ephemeris = _FakeEphemerisService(_allClassicalPlanets);
        final arcPath = Path()
          ..moveTo(0, 20)
          ..lineTo(140, 20);
        final repaintSpy = _FontRepaintSpyPainter();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  PlanetaryRibbon(
                    timeNotifier: timeNotifier,
                    ephemeris: ephemeris,
                  ),
                  SizedBox(
                    width: 160,
                    height: 40,
                    child: CurvedText(
                      text: 'MOON',
                      path: arcPath,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  RepaintBoundary(
                    child: CustomPaint(
                      size: const Size(20, 20),
                      painter: repaintSpy,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        final initialRibbonCacheCount = RibbonPainter.cachedZodiacPainterCount;
        expect(initialRibbonCacheCount, greaterThan(0));
        expect(CurvedTextPainter.cachedGlyphRunCount, equals(1));
        final paintCountBefore = repaintSpy.paintCount;

        // Populate InfiniteTimelinePainter's text cache across multiple dates
        // so cache size exceeds a single-window paint.
        for (int dayOffset = 0; dayOffset < 6; dayOffset++) {
          final timelinePainter = InfiniteTimelinePainter(
            centerTime: DateTime.utc(2026, 6, 10 + dayOffset * 2, 12, 0),
            hourWidth: 14.0,
            intervals: const [],
            weatherData: const [],
            ephemeris: ephemeris,
            latitude: 55.6761,
            longitude: 12.5683,
            repaint: SystemFontCache.repaintListenable,
          );
          final rec = ui.PictureRecorder();
          timelinePainter.paint(Canvas(rec), const Size(400, 200));
          rec.endRecording().dispose();
        }
        final initialTimelineCacheCount =
            InfiniteTimelinePainter.cachedTextPainterCount;
        expect(initialTimelineCacheCount, greaterThan(10));

        final epochBefore = SystemFontCache.epoch;

        // Simulate Flutter Web finishing async download of fallback/Google fonts.
        await PaintingBinding.instance.handleSystemMessage(<String, dynamic>{
          'type': 'fontsChange',
        });
        expect(SystemFontCache.epoch, equals(epochBefore + 1));

        // Repaint a different CurvedText string and non-organic RibbonPainter
        // before pumping the mounted tree: if stale entries were not evicted,
        // cache counts would grow instead of replacing old entries.
        final curvedRec = ui.PictureRecorder();
        CurvedTextPainter(
          text: 'SUN',
          path: arcPath,
          style: const TextStyle(fontSize: 12),
        ).paint(Canvas(curvedRec), const Size(160, 40));
        curvedRec.endRecording().dispose();
        expect(
          CurvedTextPainter.cachedGlyphRunCount,
          equals(1),
          reason: 'Old MOON entry should have been evicted on fontsChange',
        );

        final flatRibbonRec = ui.PictureRecorder();
        const RibbonPainter(
          planets: _allClassicalPlanets,
          centerLongitude: 180.0,
          organicFlow: false,
          warmPalette: false,
        ).paint(Canvas(flatRibbonRec), const Size(800, 64));
        flatRibbonRec.endRecording().dispose();
        expect(
          RibbonPainter.cachedZodiacPainterCount,
          equals(initialRibbonCacheCount),
          reason: 'Old organic zodiac entries should have been evicted on fontsChange',
        );

        // Repainting timeline painter at a distinct date should replace rather
        // than accumulate on top of pre-fontsChange entries.
        final timelineLater = InfiniteTimelinePainter(
          centerTime: DateTime.utc(2026, 7, 1, 12, 0),
          hourWidth: 14.0,
          intervals: const [],
          weatherData: const [],
          ephemeris: ephemeris,
          latitude: 55.6761,
          longitude: 12.5683,
          repaint: SystemFontCache.repaintListenable,
        );
        final rec2 = ui.PictureRecorder();
        timelineLater.paint(Canvas(rec2), const Size(400, 200));
        rec2.endRecording().dispose();
        expect(
          InfiniteTimelinePainter.cachedTextPainterCount,
          lessThan(initialTimelineCacheCount),
          reason: 'Pre-fontsChange timeline entries should have been evicted instead of accumulated',
        );

        // Pumping verifies RepaintBoundary-wrapped painters actually repaint on fontsChange.
        await tester.pump();
        expect(repaintSpy.paintCount, greaterThan(paintCountBefore));
        expect(tester.takeException(), isNull);
      },
    );
  });
}
