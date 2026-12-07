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
  TransitionEnvelope? transitionEnvelope,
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
    transitionEnvelope: transitionEnvelope,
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
        await tester.pumpAndSettle();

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

        // Switching element immediately renders live (never stale), stays live
        // through the 780ms organic morph animation, then re-bakes after debounce.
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

        // Mid-morph (300ms): must remain live so animation avoids toImageSync stalls.
        await tester.pump(const Duration(milliseconds: 300));
        expect(activePainterName(), '_PsaligrafiPainter');

        // Finish the 780ms morph + 150ms post-settle debounce -> re-bakes cleanly.
        await tester.pump(const Duration(milliseconds: 520));
        await tester.pump();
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

    test(
      'computes staggered depth-wave botanical morph growth monotonically',
      () {
        final start = PsaligrafiShadowboxCard.debugComputeMorphGrowth(0.0);
        final end = PsaligrafiShadowboxCard.debugComputeMorphGrowth(1.0);
        for (int k = 0; k < 5; k++) {
          expect(start.fromGrowth[k], closeTo(1.0, 1e-6));
          expect(start.toGrowth[k], closeTo(0.0, 1e-6));
          expect(end.fromGrowth[k], closeTo(0.0, 1e-6));
          expect(end.toGrowth[k], closeTo(1.0, 1e-6));
        }

        // Innermost sheet (k = 4) leads outermost canopy (k = 0).
        final early = PsaligrafiShadowboxCard.debugComputeMorphGrowth(0.35);
        expect(early.fromGrowth[4], lessThan(early.fromGrowth[0]));
        expect(early.toGrowth[4], greaterThan(early.toGrowth[0]));

        // Midpoint keeps a rich botanical duet rather than an empty cut gap.
        final mid = PsaligrafiShadowboxCard.debugComputeMorphGrowth(0.50);
        expect(mid.fromGrowth[2], greaterThan(0.50));
        expect(mid.toGrowth[2], greaterThan(0.50));

        // Monotonic across the entire 0.0..1.0 transition for every sheet.
        var prev = start;
        for (int i = 1; i <= 40; i++) {
          final next = PsaligrafiShadowboxCard.debugComputeMorphGrowth(
            i / 40.0,
          );
          for (int k = 0; k < 5; k++) {
            expect(
              next.fromGrowth[k],
              lessThanOrEqualTo(prev.fromGrowth[k] + 1e-9),
            );
            expect(
              next.toGrowth[k],
              greaterThanOrEqualTo(prev.toGrowth[k] - 1e-9),
            );
          }
          prev = next;
        }
      },
    );

    testWidgets(
      'morphs continuously across astronomical cusp TransitionEnvelope and settles cleanly',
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

        final morning = DateTime(2026, 6, 14, 10, 0);

        Future<void> pumpCusp(double progress) async {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 820,
                  child: PsaligrafiShadowboxCard(
                    info: _sampleInfo(
                      quality: progress < 0.5
                          ? PlantQuality.leaf
                          : PlantQuality.fruit,
                      transitionEnvelope: TransitionEnvelope(
                        isTransition: true,
                        fromQuality: PlantQuality.leaf,
                        toQuality: PlantQuality.fruit,
                        progress: progress,
                        description: 'Transitioning from Leaf to Fruit',
                        distanceToBoundary: (0.5 - progress).abs() * 1.5,
                      ),
                    ),
                    selectedTime: morning,
                    artworkLayout: PsaligrafiArtworkLayout.none,
                  ),
                ),
              ),
            ),
          );
        }

        await pumpCusp(0.20);
        await tester.pump();
        expect(find.text('WATER → FIRE'), findsOneWidget);
        expect(find.text('LEAF → FRUIT'), findsOneWidget);
        expect(
          find.text('Cusp transition · 20% · Ascending moon'),
          findsOneWidget,
        );

        await pumpCusp(0.48);
        await tester.pump();
        expect(find.text('WATER → FIRE'), findsOneWidget);
        expect(find.text('LEAF → FRUIT'), findsOneWidget);
        expect(
          find.text('Cusp transition · 48% · Ascending moon'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        // Pausing mid-cusp still bakes the hybrid morphed frame after debounce.
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump();
        expect(activePainterName(), '_BakedPsaligrafiPainter');

        // Exiting the cusp forward at 0.30 continues smoothly from morphT == 0.30
        // with zero discontinuity on any sheet.
        await pumpCusp(0.30);
        await tester.pump();
        final beforeExitForward = PsaligrafiShadowboxCard.debugMorphStateOf(
          tester.element(find.byType(PsaligrafiShadowboxCard)),
        )!;
        expect(beforeExitForward.morphT, closeTo(0.30, 1e-6));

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
        final afterExitForward = PsaligrafiShadowboxCard.debugMorphStateOf(
          tester.element(find.byType(PsaligrafiShadowboxCard)),
        )!;
        expect(afterExitForward.fromQuality, PlantQuality.leaf);
        expect(afterExitForward.toQuality, PlantQuality.fruit);
        expect(
          afterExitForward.morphT,
          closeTo(beforeExitForward.morphT, 1e-6),
        );
        for (int k = 0; k < 5; k++) {
          expect(
            afterExitForward.fromGrowth[k],
            closeTo(beforeExitForward.fromGrowth[k], 1e-6),
          );
          expect(
            afterExitForward.toGrowth[k],
            closeTo(beforeExitForward.toGrowth[k], 1e-6),
          );
        }
        await tester.pumpAndSettle();
        expect(find.text('FIRE'), findsOneWidget);
        expect(find.text('FRUIT DAY'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump();
        expect(activePainterName(), '_BakedPsaligrafiPainter');

        // Re-enter cusp at 0.30 and exit BACKWARD to Leaf: endpoints stay fixed
        // and morphT rewinds from 0.30 -> 0.0 with zero jump on any sheet.
        await pumpCusp(0.30);
        await tester.pump();
        final beforeExitBack = PsaligrafiShadowboxCard.debugMorphStateOf(
          tester.element(find.byType(PsaligrafiShadowboxCard)),
        )!;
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
        final afterExitBack = PsaligrafiShadowboxCard.debugMorphStateOf(
          tester.element(find.byType(PsaligrafiShadowboxCard)),
        )!;
        expect(afterExitBack.fromQuality, PlantQuality.leaf);
        expect(afterExitBack.toQuality, PlantQuality.fruit);
        expect(afterExitBack.morphT, closeTo(beforeExitBack.morphT, 1e-6));
        for (int k = 0; k < 5; k++) {
          expect(
            afterExitBack.fromGrowth[k],
            closeTo(beforeExitBack.fromGrowth[k], 1e-6),
          );
          expect(
            afterExitBack.toGrowth[k],
            closeTo(beforeExitBack.toGrowth[k], 1e-6),
          );
        }
        await tester.pump(const Duration(milliseconds: 80));
        final midExitBack = PsaligrafiShadowboxCard.debugMorphStateOf(
          tester.element(find.byType(PsaligrafiShadowboxCard)),
        )!;
        expect(midExitBack.morphT, lessThan(afterExitBack.morphT));
        await tester.pumpAndSettle();
        expect(find.text('WATER'), findsOneWidget);
        expect(find.text('LEAF DAY'), findsOneWidget);

        // Exiting a cusp directly to an unrelated third quality still morphs
        // smoothly (does not collapse when resetting controller value to 0).
        await pumpCusp(0.30);
        await tester.pump();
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
        await tester.pump(const Duration(milliseconds: 350));
        final thirdMid = PsaligrafiShadowboxCard.debugMorphStateOf(
          tester.element(find.byType(PsaligrafiShadowboxCard)),
        )!;
        expect(thirdMid.fromQuality, PlantQuality.leaf);
        expect(thirdMid.toQuality, PlantQuality.root);
        expect(thirdMid.morphT, inExclusiveRange(0.1, 0.9));
        await tester.pumpAndSettle();
        expect(find.text('EARTH'), findsOneWidget);
        expect(find.text('ROOT DAY'), findsOneWidget);
      },
    );

    testWidgets(
      'morphs cleanly across consecutive jumps in a row without snapping',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(900, 600);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final morning = DateTime(2026, 6, 14, 10, 0);

        Widget buildCard(PlantQuality quality) {
          return MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 820,
                child: PsaligrafiShadowboxCard(
                  info: _sampleInfo(quality: quality),
                  selectedTime: morning,
                  artworkLayout: PsaligrafiArtworkLayout.none,
                ),
              ),
            ),
          );
        }

        await tester.pumpWidget(buildCard(PlantQuality.root));
        await tester.pumpAndSettle();

        // Jump 1: Root -> Flower
        await tester.pumpWidget(buildCard(PlantQuality.flower));
        await tester.pump(const Duration(milliseconds: 350));
        final jump1 = PsaligrafiShadowboxCard.debugMorphStateOf(
          tester.element(find.byType(PsaligrafiShadowboxCard)),
        )!;
        expect(jump1.fromQuality, PlantQuality.root);
        expect(jump1.toQuality, PlantQuality.flower);
        expect(jump1.morphT, inExclusiveRange(0.1, 0.9));
        await tester.pumpAndSettle();
        expect(find.text('FLOWER DAY'), findsOneWidget);

        // Jump 2: Flower -> Leaf (previously snapped when value=0 fired dismissed)
        await tester.pumpWidget(buildCard(PlantQuality.leaf));
        await tester.pump(const Duration(milliseconds: 350));
        final jump2 = PsaligrafiShadowboxCard.debugMorphStateOf(
          tester.element(find.byType(PsaligrafiShadowboxCard)),
        )!;
        expect(jump2.fromQuality, PlantQuality.flower);
        expect(jump2.toQuality, PlantQuality.leaf);
        expect(jump2.morphT, inExclusiveRange(0.1, 0.9));
        await tester.pumpAndSettle();
        expect(find.text('LEAF DAY'), findsOneWidget);

        // Jump 3: Leaf -> Fruit
        await tester.pumpWidget(buildCard(PlantQuality.fruit));
        await tester.pump(const Duration(milliseconds: 350));
        final jump3 = PsaligrafiShadowboxCard.debugMorphStateOf(
          tester.element(find.byType(PsaligrafiShadowboxCard)),
        )!;
        expect(jump3.fromQuality, PlantQuality.leaf);
        expect(jump3.toQuality, PlantQuality.fruit);
        expect(jump3.morphT, inExclusiveRange(0.1, 0.9));
        await tester.pumpAndSettle();
        expect(find.text('FRUIT DAY'), findsOneWidget);
      },
    );

    testWidgets(
      'reverses mid-morph smoothly without sheet pops and honors morphDuration: Duration.zero',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(900, 600);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final morning = DateTime(2026, 6, 14, 10, 0);

        Widget buildCard(
          PlantQuality quality, {
          Duration morphDuration = const Duration(milliseconds: 780),
        }) {
          return MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 820,
                child: PsaligrafiShadowboxCard(
                  info: _sampleInfo(quality: quality),
                  selectedTime: morning,
                  artworkLayout: PsaligrafiArtworkLayout.none,
                  morphDuration: morphDuration,
                ),
              ),
            ),
          );
        }

        await tester.pumpWidget(buildCard(PlantQuality.root));
        await tester.pumpAndSettle();
        expect(find.text('ROOT DAY'), findsOneWidget);

        // Start Root -> Flower morph, then reverse back to Root halfway through.
        await tester.pumpWidget(buildCard(PlantQuality.flower));
        await tester.pump(const Duration(milliseconds: 350));
        final beforeReverse = PsaligrafiShadowboxCard.debugMorphStateOf(
          tester.element(find.byType(PsaligrafiShadowboxCard)),
        )!;
        expect(beforeReverse.fromQuality, PlantQuality.root);
        expect(beforeReverse.toQuality, PlantQuality.flower);
        expect(beforeReverse.morphT, inExclusiveRange(0.1, 0.9));

        await tester.pumpWidget(buildCard(PlantQuality.root));
        final rightAfterReverse = PsaligrafiShadowboxCard.debugMorphStateOf(
          tester.element(find.byType(PsaligrafiShadowboxCard)),
        )!;
        // Endpoints remain fixed and all 5 sheet growth values are C0 continuous.
        expect(rightAfterReverse.fromQuality, PlantQuality.root);
        expect(rightAfterReverse.toQuality, PlantQuality.flower);
        expect(rightAfterReverse.morphT, closeTo(beforeReverse.morphT, 1e-6));
        for (int k = 0; k < 5; k++) {
          expect(
            rightAfterReverse.fromGrowth[k],
            closeTo(beforeReverse.fromGrowth[k], 1e-6),
          );
          expect(
            rightAfterReverse.toGrowth[k],
            closeTo(beforeReverse.toGrowth[k], 1e-6),
          );
        }

        await tester.pump(const Duration(milliseconds: 120));
        final rewinding = PsaligrafiShadowboxCard.debugMorphStateOf(
          tester.element(find.byType(PsaligrafiShadowboxCard)),
        )!;
        expect(rewinding.morphT, lessThan(rightAfterReverse.morphT));
        expect(tester.takeException(), isNull);
        await tester.pumpAndSettle();
        expect(find.text('EARTH'), findsOneWidget);
        expect(find.text('ROOT DAY'), findsOneWidget);

        // With Duration.zero, quality jumps switch immediately without morphing.
        await tester.pumpWidget(
          buildCard(PlantQuality.fruit, morphDuration: Duration.zero),
        );
        await tester.pump();
        expect(find.text('FIRE'), findsOneWidget);
        expect(find.text('FRUIT DAY'), findsOneWidget);
      },
    );

    test('keeps Root Day botanical papercut paths strictly clear of safeTextRect across all widths', () {
      final widths = <double>[
        for (double w = 320.0; w <= 1200.0; w += 5.0) w,
        459.0,
        460.0,
        539.0,
        540.0,
        819.0,
        820.0,
      ];
      for (final width in widths) {
        final size = Size(width, PsaligrafiShadowboxCard.heightFor(width));
        final built = PsaligrafiShadowboxCard.debugBuildBotanicalPaths(
          size,
          PlantQuality.root,
        );
        final safePath = Path()..addRect(built.safeTextRect);
        for (int k = 0; k < built.botanicalPaths.length; k++) {
          final overlap = Path.combine(
            PathOperation.intersect,
            built.botanicalPaths[k],
            safePath,
          );
          expect(
            overlap.getBounds().isEmpty,
            isTrue,
            reason:
                'Root layer $k overlapped safeTextRect (${overlap.getBounds()}) at width=$width (safe=${built.safeTextRect})',
          );
        }
      }
    });
  });
}
