import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:magic_calendar/main.dart';
import 'package:magic_calendar/src/core/models/models.dart';
import 'package:magic_calendar/src/ui/components/psaligrafi_shadowbox_card.dart';

import 'support/fakes.dart';

CalendarInfo _sampleInfo({
  PlantQuality quality = PlantQuality.leaf,
  bool isGrayDay = false,
  bool isSpecial = false,
  String message = '',
  bool isMoonAscending = true,
}) {
  return CalendarInfo(
    quality: quality,
    isSpecial: isSpecial,
    isGrayDay: isGrayDay,
    message: message,
    sapFlow: isMoonAscending ? 'Rising' : 'Falling',
    vitality: 'Optimal',
    isMoonAscending: isMoonAscending,
    moonPhase: const MoonPhaseInfo(
      phaseAngle: 0.4,
      illuminatedFraction: 0.35,
      isWaxing: true,
    ),
    planets: const [],
  );
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('PsaligrafiShadowboxCard', () {
    testWidgets('adapts cleanly across phone, tablet, and desktop widths', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final morning = DateTime(2026, 6, 14, 8, 0);

      for (final width in const [360.0, 720.0, 1120.0]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: width,
                  child: PsaligrafiShadowboxCard(
                    info: _sampleInfo(quality: PlantQuality.leaf),
                    selectedTime: morning,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final box = tester.getSize(find.byType(PsaligrafiShadowboxCard));
        expect(box.width, closeTo(width, 0.5));
        expect(box.height, inInclusiveRange(220.0, 260.0));
        expect(find.text('WATER'), findsOneWidget);
        expect(find.text('LEAF DAY'), findsOneWidget);
      }
    });

    testWidgets('renders all elements, gray day, and special alignment', (
      tester,
    ) async {
      final cases = [
        (_sampleInfo(quality: PlantQuality.root), 'EARTH', 'ROOT DAY'),
        (_sampleInfo(quality: PlantQuality.leaf), 'WATER', 'LEAF DAY'),
        (_sampleInfo(quality: PlantQuality.flower), 'AIR', 'FLOWER DAY'),
        (_sampleInfo(quality: PlantQuality.fruit), 'FIRE', 'FRUIT DAY'),
        (
          _sampleInfo(quality: PlantQuality.none, isGrayDay: true),
          'COSMIC REST',
          'GRAY DAY',
        ),
        (
          _sampleInfo(
            quality: PlantQuality.flower,
            isSpecial: true,
            message: 'Special Trine: Venus & Moon',
          ),
          'SPECIAL ALIGNMENT',
          'SPECIAL TRINE',
        ),
      ];

      for (final (info, expectedOverline, expectedTitle) in cases) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 800,
                child: PsaligrafiShadowboxCard(
                  info: info,
                  selectedTime: DateTime(2026, 6, 14, 12, 30),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text(expectedOverline), findsOneWidget);
        expect(find.text(expectedTitle), findsOneWidget);
      }
    });

    testWidgets('updates cleanly across diurnal day and night timestamps', (
      tester,
    ) async {
      final times = [
        DateTime(2026, 6, 14, 7, 30),
        DateTime(2026, 6, 14, 12, 30),
        DateTime(2026, 6, 14, 18, 0),
        DateTime(2026, 6, 14, 23, 0),
      ];

      for (final time in times) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 900,
                child: PsaligrafiShadowboxCard(
                  info: _sampleInfo(
                    quality: PlantQuality.fruit,
                    isMoonAscending: false,
                  ),
                  selectedTime: time,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('FRUIT DAY'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets(
      'supports editorialSplit, centeredPlate, and none artwork layouts',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1100, 800);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final info = _sampleInfo(quality: PlantQuality.flower);
        await tester.runAsync(() => precachePsaligrafiAssets(info));

        for (final layout in PsaligrafiArtworkLayout.values) {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 960,
                  child: PsaligrafiShadowboxCard(
                    info: info,
                    selectedTime: DateTime(2026, 6, 14, 8, 15),
                    artworkLayout: layout,
                  ),
                ),
              ),
            ),
          );
          await tester.pump();

          expect(find.text('FLOWER DAY'), findsOneWidget);
          expect(tester.takeException(), isNull);

          final cardRect = tester.getRect(find.byType(PsaligrafiShadowboxCard));
          final titleWidget = tester.widget<Text>(find.text('FLOWER DAY'));
          final titleRect = tester.getRect(find.text('FLOWER DAY'));

          if (layout == PsaligrafiArtworkLayout.editorialSplit) {
            expect(titleWidget.textAlign, TextAlign.left);
            expect(titleRect.right, lessThan(cardRect.center.dx + 40.0));
          } else {
            expect(titleWidget.textAlign, TextAlign.center);
            expect(
              (titleRect.center.dx - cardRect.center.dx).abs(),
              lessThan(12.0),
            );
          }
        }

        // On compact phone widths (< 580px), editorialSplit automatically
        // collapses back to centered typography over the watermark wash.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 400,
                  child: PsaligrafiShadowboxCard(
                    info: info,
                    selectedTime: DateTime(2026, 6, 14, 8, 15),
                    artworkLayout: PsaligrafiArtworkLayout.editorialSplit,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final compactCard = tester.getRect(
          find.byType(PsaligrafiShadowboxCard),
        );
        final compactTitle = tester.widget<Text>(find.text('FLOWER DAY'));
        final compactTitleRect = tester.getRect(find.text('FLOWER DAY'));
        expect(compactTitle.textAlign, TextAlign.center);
        expect(
          (compactTitleRect.center.dx - compactCard.center.dx).abs(),
          lessThan(12.0),
        );
      },
    );

    testWidgets(
      'CalendarHomePage renders PsaligrafiShadowboxCard with centeredPlate by default',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1024, 900);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MyApp(
            ephemeris: FakeEphemerisService(),
            weather: FakeWeatherService(),
          ),
        );
        await tester.pumpAndSettle();

        final cardFinder = find.byType(PsaligrafiShadowboxCard);
        expect(cardFinder, findsOneWidget);
        final card = tester.widget<PsaligrafiShadowboxCard>(cardFinder);
        expect(card.artworkLayout, PsaligrafiArtworkLayout.centeredPlate);
        // Full-width minus 16px horizontal padding on each side.
        expect(tester.getSize(cardFinder).width, closeTo(1024 - 32, 1.0));
      },
    );

    testWidgets(
      'bakes shadowbox backdrop to a cached image and debounces updates cleanly',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(900, 600);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        String activePainterName() {
          final customPaint = tester.widget<CustomPaint>(
            find.descendant(
              of: find.byType(PsaligrafiShadowboxCard),
              matching: find.byType(CustomPaint),
            ),
          );
          return customPaint.painter.runtimeType.toString();
        }

        final morning = DateTime(2026, 6, 14, 9, 0);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 820,
                child: PsaligrafiShadowboxCard(
                  info: _sampleInfo(quality: PlantQuality.leaf),
                  selectedTime: morning,
                  artworkLayout: PsaligrafiArtworkLayout.none,
                ),
              ),
            ),
          ),
        );
        // Let async shader resolution and immediate post-frame initial bake settle.
        await tester.pumpAndSettle();
        expect(activePainterName(), '_BakedPsaligrafiPainter');

        // Switching element immediately renders live (never stale), then re-bakes after debounce.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 820,
                child: PsaligrafiShadowboxCard(
                  info: _sampleInfo(quality: PlantQuality.fruit),
                  selectedTime: morning,
                  artworkLayout: PsaligrafiArtworkLayout.none,
                ),
              ),
            ),
          ),
        );
        expect(activePainterName(), '_PsaligrafiPainter');

        // Debounce timer (150ms) fires and re-bakes cleanly.
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump();
        expect(activePainterName(), '_BakedPsaligrafiPainter');

        // Switching again and unmounting mid-debounce must cancel timer & dispose cleanly.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 820,
                child: PsaligrafiShadowboxCard(
                  info: _sampleInfo(quality: PlantQuality.root),
                  selectedTime: morning,
                  artworkLayout: PsaligrafiArtworkLayout.none,
                ),
              ),
            ),
          ),
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 250));
      },
    );

    testWidgets(
      'holds off baking until centeredPlate botanical artwork settles, then bakes',
      (tester) async {
        tester.view.devicePixelRatio = 2.0;
        tester.view.physicalSize = const Size(1600, 1200);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        String activePainterName() {
          final customPaint = tester.widget<CustomPaint>(
            find.descendant(
              of: find.byType(PsaligrafiShadowboxCard),
              matching: find.byType(CustomPaint),
            ),
          );
          return customPaint.painter.runtimeType.toString();
        }

        final morning = DateTime(2026, 6, 14, 10, 0);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 760,
                child: PsaligrafiShadowboxCard(
                  info: _sampleInfo(quality: PlantQuality.flower),
                  selectedTime: morning,
                  artworkLayout: PsaligrafiArtworkLayout.centeredPlate,
                ),
              ),
            ),
          ),
        );
        // On the very first frame before artwork & post-frame bake settle,
        // live painter renders cleanly without blanking.
        expect(activePainterName(), '_PsaligrafiPainter');

        // Wait for async artwork decode + post-frame bake to complete.
        await tester.pumpAndSettle();
        expect(activePainterName(), '_BakedPsaligrafiPainter');
      },
    );

    test('moves nocturnal moonlight across the papercut from lunar hour angle and phase', () {
      CalendarInfo infoWithMoon({
        required double illuminatedFraction,
        required bool isWaxing,
      }) {
        return CalendarInfo(
          quality: PlantQuality.leaf,
          isSpecial: false,
          isGrayDay: false,
          message: '',
          sapFlow: 'Rising',
          vitality: 'Optimal',
          isMoonAscending: true,
          moonPhase: MoonPhaseInfo(
            illuminatedFraction: illuminatedFraction,
            isWaxing: isWaxing,
            phaseAngle: 0.0,
          ),
          planets: const [],
        );
      }

      // Full Moon sweeps East (left) -> Lunar Transit (overhead) -> West (right) all night.
      final fullMoon = infoWithMoon(illuminatedFraction: 1.0, isWaxing: false);
      final moonrise = PsaligrafiShadowboxCard.debugComputeLighting(
        DateTime(2026, 6, 14, 20, 30),
        fullMoon,
      );
      final transit = PsaligrafiShadowboxCard.debugComputeLighting(
        DateTime(2026, 6, 14, 0, 30),
        fullMoon,
      );
      final moonset = PsaligrafiShadowboxCard.debugComputeLighting(
        DateTime(2026, 6, 14, 4, 30),
        fullMoon,
      );
      expect(moonrise.isDay, isFalse);
      expect(moonrise.lx, lessThan(-0.5));
      expect(moonrise.moonlightStrength, greaterThan(0.8));

      expect(transit.isDay, isFalse);
      expect(transit.lx.abs(), lessThan(0.05));
      expect(transit.ly, lessThan(-0.85));
      expect(transit.moonlightStrength, closeTo(1.0, 0.02));

      expect(moonset.isDay, isFalse);
      expect(moonset.lx, greaterThan(0.5));
      expect(moonset.moonlightStrength, greaterThan(0.8));

      // First Quarter shines in the western evening sky, then sets after midnight.
      final firstQuarter = infoWithMoon(
        illuminatedFraction: 0.5,
        isWaxing: true,
      );
      final fqEvening = PsaligrafiShadowboxCard.debugComputeLighting(
        DateTime(2026, 6, 14, 21, 30),
        firstQuarter,
      );
      final fqLateNight = PsaligrafiShadowboxCard.debugComputeLighting(
        DateTime(2026, 6, 14, 2, 30),
        firstQuarter,
      );
      expect(fqEvening.lx, greaterThan(0.3));
      expect(fqEvening.moonlightStrength, greaterThan(0.5));
      expect(fqLateNight.moonlightStrength, 0.0);
      expect(fqLateNight.lx, 0.0);

      // Last Quarter is below the horizon in the evening and rises in the East before dawn.
      final lastQuarter = infoWithMoon(
        illuminatedFraction: 0.5,
        isWaxing: false,
      );
      final lqEvening = PsaligrafiShadowboxCard.debugComputeLighting(
        DateTime(2026, 6, 14, 21, 30),
        lastQuarter,
      );
      final lqPreDawn = PsaligrafiShadowboxCard.debugComputeLighting(
        DateTime(2026, 6, 14, 3, 30),
        lastQuarter,
      );
      expect(lqEvening.moonlightStrength, 0.0);
      expect(lqPreDawn.lx, lessThan(-0.3));
      expect(lqPreDawn.moonlightStrength, greaterThan(0.5));

      // New Moon settles into calm ambient starlight; daytime keeps moonlight at 0.
      final newMoon = infoWithMoon(illuminatedFraction: 0.0, isWaxing: true);
      final newMoonNight = PsaligrafiShadowboxCard.debugComputeLighting(
        DateTime(2026, 6, 14, 0, 30),
        newMoon,
      );
      expect(newMoonNight.isDay, isFalse);
      expect(newMoonNight.moonlightStrength, 0.0);
      expect(newMoonNight.lx, 0.0);

      final noonDay = PsaligrafiShadowboxCard.debugComputeLighting(
        DateTime(2026, 6, 14, 12, 30),
        fullMoon,
      );
      expect(noonDay.isDay, isTrue);
      expect(noonDay.moonlightStrength, 0.0);
      expect(noonDay.daylightFactor, greaterThan(0.5));

      // Continuous across moonrise/moonset fade edges (no hard directional snap).
      // For First Quarter (elongation 90°) with solarNoon 12:30, lunar hour angle
      // hits +98° (fade edge) at solar hour angle 188° ≈ 01:02 (next calendar day).
      final justBeforeSet = PsaligrafiShadowboxCard.debugComputeLighting(
        DateTime(2026, 6, 15, 0, 58),
        firstQuarter,
      );
      final rightAtSetEdge = PsaligrafiShadowboxCard.debugComputeLighting(
        DateTime(2026, 6, 15, 1, 2),
        firstQuarter,
      );
      final justAfterSet = PsaligrafiShadowboxCard.debugComputeLighting(
        DateTime(2026, 6, 15, 1, 6),
        firstQuarter,
      );
      expect((justBeforeSet.lx - rightAtSetEdge.lx).abs(), lessThan(0.05));
      expect((rightAtSetEdge.lx - justAfterSet.lx).abs(), lessThan(0.05));
      expect(justAfterSet.moonlightStrength, 0.0);

      // Explicit DiurnalRhythmInfo with solarNoon on a different calendar date
      // than `time` still wraps cleanly to overhead lunar transit.
      final diurnalSolarNoon = DateTime(2026, 6, 14, 13, 10);
      final fullMoonWithDiurnal = CalendarInfo(
        quality: PlantQuality.leaf,
        isSpecial: false,
        isGrayDay: false,
        message: '',
        sapFlow: 'Rising',
        vitality: 'Optimal',
        isMoonAscending: true,
        moonPhase: const MoonPhaseInfo(
          illuminatedFraction: 1.0,
          isWaxing: false,
          phaseAngle: 180.0,
        ),
        planets: const [],
        diurnalRhythm: DiurnalRhythmInfo.fromSunTimes(
          time: DateTime(2026, 6, 15, 1, 10),
          sunrise: DateTime(2026, 6, 14, 4, 30),
          sunset: DateTime(2026, 6, 14, 21, 50),
          solarNoon: diurnalSolarNoon,
        ),
      );
      final crossDayTransit = PsaligrafiShadowboxCard.debugComputeLighting(
        DateTime(2026, 6, 15, 1, 10),
        fullMoonWithDiurnal,
      );
      expect(crossDayTransit.isDay, isFalse);
      expect(crossDayTransit.lx.abs(), lessThan(0.05));
      expect(crossDayTransit.ly, lessThan(-0.85));
      expect(crossDayTransit.moonlightStrength, closeTo(1.0, 0.02));
    });
  });
}
