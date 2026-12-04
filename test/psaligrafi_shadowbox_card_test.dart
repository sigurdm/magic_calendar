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
  });
}
