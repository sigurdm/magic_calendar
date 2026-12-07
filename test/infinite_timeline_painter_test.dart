import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:magic_calendar/src/services/ephemeris_service.dart';
import 'package:magic_calendar/src/ui/painters/infinite_timeline_painter.dart';

import 'support/fakes.dart';

void main() {
  group(
    'InfiniteTimelinePainter Transition Envelopes & Gray Day Feathering',
    () {
      test('paints soft gradient transitions between qualities and feathered Gray Day without error', () {
        final base = DateTime(2026, 6, 21);
        final intervals = [
          CalendarInterval(
            start: base,
            end: base.add(const Duration(hours: 6)),
            quality: PlantQuality.fruit,
            isGrayDay: false,
            message: 'Fruit',
          ),
          CalendarInterval(
            start: base.add(const Duration(hours: 6)),
            end: base.add(const Duration(hours: 12)),
            quality: PlantQuality.root,
            isGrayDay: false,
            message: 'Root',
          ),
          CalendarInterval(
            start: base.add(const Duration(hours: 12)),
            end: base.add(const Duration(hours: 18)),
            quality: PlantQuality.none,
            isGrayDay: true,
            message: 'Gray Day',
          ),
          CalendarInterval(
            start: base.add(const Duration(hours: 18)),
            end: base.add(const Duration(hours: 24)),
            quality: PlantQuality.flower,
            isGrayDay: false,
            message: 'Flower',
          ),
        ];

        final painter = InfiniteTimelinePainter(
          centerTime: base.add(const Duration(hours: 12)),
          hourWidth: 20.0,
          intervals: intervals,
          weatherData: [],
          ephemeris: FakeEphemerisService(
            sunTimesAt: plainDaylight,
            moonPhase: const MoonPhaseInfo(
              illuminatedFraction: 0.5,
              isWaxing: false,
              phaseAngle: 90.0,
            ),
          ),
          latitude: 47.4814,
          longitude: 7.6178,
          showBiodynamicOverlay: true,
        );

        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        const size = Size(800, 200);

        expect(() => painter.paint(canvas, size), returnsNormally);
        recorder.endRecording().dispose();
      });

      test('paints isolated Gray Day with feathered entry and exit', () {
        final base = DateTime(2026, 6, 21);
        final intervals = [
          CalendarInterval(
            start: base.add(const Duration(hours: 4)),
            end: base.add(const Duration(hours: 10)),
            quality: PlantQuality.none,
            isGrayDay: true,
            message: 'Isolated Gray Day',
          ),
        ];

        final painter = InfiniteTimelinePainter(
          centerTime: base.add(const Duration(hours: 7)),
          hourWidth: 15.0,
          intervals: intervals,
          weatherData: [],
          ephemeris: FakeEphemerisService(
            sunTimesAt: plainDaylight,
            moonPhase: const MoonPhaseInfo(
              illuminatedFraction: 0.5,
              isWaxing: false,
              phaseAngle: 90.0,
            ),
          ),
          latitude: 47.4814,
          longitude: 7.6178,
        );

        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        const size = Size(600, 200);

        expect(() => painter.paint(canvas, size), returnsNormally);
        recorder.endRecording().dispose();
      });

      test(
        'paints zoom-adaptive sunlight strip across zoom scales without error',
        () {
          final base = DateTime(2026, 6, 21);
          final zoomLevels = [0.5, 1.0, 2.5, 5.0, 10.0, 25.0, 50.0];

          for (final hw in zoomLevels) {
            final painter = InfiniteTimelinePainter(
              centerTime: base,
              hourWidth: hw,
              intervals: [],
              weatherData: [],
              ephemeris: FakeEphemerisService(
                sunTimesAt: plainDaylight,
                moonPhase: const MoonPhaseInfo(
                  illuminatedFraction: 0.5,
                  isWaxing: false,
                  phaseAngle: 90.0,
                ),
              ),
              latitude: 54.9037,
              longitude: 10.6074,
            );

            final recorder = ui.PictureRecorder();
            final canvas = Canvas(recorder);
            const size = Size(1000, 250);

            expect(
              () => painter.paint(canvas, size),
              returnsNormally,
              reason: 'Failed at hourWidth: $hw',
            );
            recorder.endRecording().dispose();
          }
        },
      );

      test('inspects rendered pixel colors of sunlight strip', () async {
        final base = DateTime(2026, 9, 4, 12, 0); // Noon
        final painter = InfiniteTimelinePainter(
          centerTime: base,
          hourWidth: 10.0,
          intervals: [],
          weatherData: [],
          ephemeris: FakeEphemerisService(
            sunTimesAt: plainDaylight,
            moonPhase: const MoonPhaseInfo(
              illuminatedFraction: 0.5,
              isWaxing: false,
              phaseAngle: 90.0,
            ),
          ),
          latitude: 54.9037,
          longitude: 10.6074,
        );

        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        const size = Size(1000, 200);

        painter.paint(canvas, size);
        final picture = recorder.endRecording();
        final image = await picture.toImage(1000, 200);
        final byteData = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        expect(byteData, isNotNull);

        // Center pixel is at x=500, y=37
        final index = (37 * 1000 + 500) * 4;
        final r = byteData!.getUint8(index);
        final g = byteData.getUint8(index + 1);
        final b = byteData.getUint8(index + 2);
        final a = byteData.getUint8(index + 3);
        debugPrint('Rendered center pixel at (500, 37): rgba($r, $g, $b, $a)');
      });
    },
  );

  group('InfiniteTimelinePainter Weather Sun vs Clouds', () {
    test('classifySkyCondition distinguishes sun, partly cloudy, overcast, and night', () {
      expect(
        InfiniteTimelinePainter.classifySkyCondition(
          cloudCover: 0.0,
          isDaytime: true,
        ),
        TimelineSkyCondition.clearDay,
      );
      expect(
        InfiniteTimelinePainter.classifySkyCondition(
          cloudCover: 25.0,
          isDaytime: true,
        ),
        TimelineSkyCondition.clearDay,
      );
      expect(
        InfiniteTimelinePainter.classifySkyCondition(
          cloudCover: 15.0,
          isDaytime: false,
        ),
        TimelineSkyCondition.clearNight,
      );
      expect(
        InfiniteTimelinePainter.classifySkyCondition(
          cloudCover: 26.0,
          isDaytime: true,
        ),
        TimelineSkyCondition.partlyCloudyDay,
      );
      expect(
        InfiniteTimelinePainter.classifySkyCondition(
          cloudCover: 75.0,
          isDaytime: true,
        ),
        TimelineSkyCondition.partlyCloudyDay,
      );
      expect(
        InfiniteTimelinePainter.classifySkyCondition(
          cloudCover: 50.0,
          isDaytime: false,
        ),
        TimelineSkyCondition.partlyCloudyNight,
      );
      expect(
        InfiniteTimelinePainter.classifySkyCondition(
          cloudCover: 15.0,
          isDaytime: true,
          precipitation: 0.4,
        ),
        TimelineSkyCondition.partlyCloudyDay,
      );
      expect(
        InfiniteTimelinePainter.classifySkyCondition(
          cloudCover: 76.0,
          isDaytime: true,
        ),
        TimelineSkyCondition.overcast,
      );
      expect(
        InfiniteTimelinePainter.classifySkyCondition(
          cloudCover: 100.0,
          isDaytime: false,
        ),
        TimelineSkyCondition.overcast,
      );
      expect(
        InfiniteTimelinePainter.classifySkyCondition(
          cloudCover: double.nan,
          isDaytime: true,
        ),
        TimelineSkyCondition.clearDay,
      );
    });

    test('selectWeatherLabelIndices retains 6-hourly offset forecast points across zoom levels', () {
      // Simulate Yr.no 6-hourly forecast points shifted to local 01, 07, 13, 19
      // (matching Denmark CET UTC+1) and 02, 08, 14, 20 (matching CEST UTC+2).
      for (final offsetHours in [1, 2]) {
        final baseDay = DateTime(2026, 12, 10);
        final weatherData = <WeatherDataPoint>[
          for (int day = 0; day < 5; day++)
            for (final utcHour in [0, 6, 12, 18])
              WeatherDataPoint(
                time: baseDay.add(
                  Duration(days: day, hours: utcHour + offsetHours),
                ),
                temperature: 4.5,
                windSpeed: 4.0,
                windDirection: 180.0,
                cloudCover: 50.0,
                precipitation: 0.0,
              ),
        ];
        final centerTime = DateTime(2026, 12, 12, 12);

        // Mobile 7-day overview (1 icon/day near local midday)
        final mobileIndices = InfiniteTimelinePainter.selectWeatherLabelIndices(
          weatherData: weatherData,
          startIndex: 0,
          endIndex: weatherData.length,
          centerTime: centerTime,
          centerX: 200.0,
          canvasWidth: 400.0,
          hourWidth: 400.0 / (7 * 24),
        );
        expect(mobileIndices, hasLength(5));
        for (final idx in mobileIndices) {
          expect(weatherData[idx].time.hour, equals(12 + offsetHours));
        }

        // Desktop 7-day overview (2 icons/day near local midnight and midday)
        final desktopIndices =
            InfiniteTimelinePainter.selectWeatherLabelIndices(
              weatherData: weatherData,
              startIndex: 0,
              endIndex: weatherData.length,
              centerTime: centerTime,
              centerX: 640.0,
              canvasWidth: 1280.0,
              hourWidth: 1280.0 / (7 * 24),
            );
        expect(desktopIndices, hasLength(10));

        // Zoomed-in 3-hour slot scale over 6-hourly data must not duplicate points
        final zoomedIndices = InfiniteTimelinePainter.selectWeatherLabelIndices(
          weatherData: weatherData,
          startIndex: 0,
          endIndex: weatherData.length,
          centerTime: centerTime,
          centerX: 640.0,
          canvasWidth: 1280.0,
          hourWidth: 30.0,
        );
        expect(zoomedIndices, isNotEmpty);
        expect(zoomedIndices.toSet().length, equals(zoomedIndices.length));
      }
    });

    test('renders distinct golden sun pixels on clear daytime vs cool cloud pixels on overcast', () async {
      Future<({int warmPixels, int coolCloudPixels})> sampleCenterSkyBox({
        required DateTime centerTime,
        required double cloudCover,
      }) async {
        final weatherData = <WeatherDataPoint>[
          for (int h = -12; h <= 12; h++)
            WeatherDataPoint(
              time: centerTime.add(Duration(hours: h)),
              temperature: 4.0,
              windSpeed: 3.0,
              windDirection: 180.0,
              cloudCover: cloudCover,
              precipitation: 0.0,
            ),
        ];
        final painter = InfiniteTimelinePainter(
          centerTime: centerTime,
          hourWidth: 12.0,
          intervals: const [],
          weatherData: weatherData,
          ephemeris: FakeEphemerisService(sunTimesAt: plainDaylight),
          latitude: 54.9037,
          longitude: 10.6074,
        );

        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        const width = 400;
        const height = 200;
        canvas.drawRect(
          const Rect.fromLTWH(0, 0, 400, 200),
          Paint()..color = const Color(0xFF191715),
        );
        painter.paint(canvas, const Size(400, 200));
        final picture = recorder.endRecording();
        final image = await picture.toImage(width, height);
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        image.dispose();
        picture.dispose();

        int warmPixels = 0;
        int coolCloudPixels = 0;
        // Inspect the sky icon + glow region centered around (200, 75.5): x=192..208, y=67..88
        for (int y = 67; y <= 88; y++) {
          for (int x = 192; x <= 208; x++) {
            final offset = (y * width + x) * 4;
            final r = bytes.getUint8(offset);
            final g = bytes.getUint8(offset + 1);
            final b = bytes.getUint8(offset + 2);
            if (r - b >= 35 && g - b >= 20) {
              warmPixels++;
            } else if (b >= r && b >= 110 && g >= 110) {
              coolCloudPixels++;
            }
          }
        }
        return (warmPixels: warmPixels, coolCloudPixels: coolCloudPixels);
      }

      final sunnyNoon = await sampleCenterSkyBox(
        centerTime: DateTime(2026, 12, 8, 12),
        cloudCover: 5.0,
      );
      final partlyCloudyNoon = await sampleCenterSkyBox(
        centerTime: DateTime(2026, 12, 8, 12),
        cloudCover: 50.0,
      );
      final overcastNoon = await sampleCenterSkyBox(
        centerTime: DateTime(2026, 12, 8, 12),
        cloudCover: 100.0,
      );
      final clearMidnight = await sampleCenterSkyBox(
        centerTime: DateTime(2026, 12, 8, 0),
        cloudCover: 5.0,
      );

      // Clear sunny noon paints prominent warm golden sun & sunshine glow, no overcast cloud.
      expect(sunnyNoon.warmPixels, greaterThan(40));
      expect(sunnyNoon.coolCloudPixels, equals(0));

      // Partly cloudy noon paints BOTH warm sun rays AND cool/bright cloud body.
      expect(partlyCloudyNoon.warmPixels, greaterThan(10));
      expect(partlyCloudyNoon.coolCloudPixels, greaterThan(15));

      // Overcast noon paints cool grey/slate cloud pixels and zero golden sunshine.
      expect(overcastNoon.warmPixels, equals(0));
      expect(overcastNoon.coolCloudPixels, greaterThan(30));

      // Clear midnight does not leak daytime golden sun glow into night.
      expect(clearMidnight.warmPixels, lessThan(sunnyNoon.warmPixels ~/ 3));
    });

    test('resolveTemperatureLabelY never intersects sky icon band or precipitation badge across temperatures', () {
      const skyIconBottom = 82.0;
      const precipPillTop = 103.0; // _precipLabelY (103.5) - 0.5
      const textHeight = 12.6;

      // Sweep temperatures from -10°C (tempLineY=112) to 35°C (tempLineY=87)
      for (double tempLineY = 87.0; tempLineY <= 112.0; tempLineY += 1.5) {
        final rainTop = InfiniteTimelinePainter.resolveTemperatureLabelY(
          tempLineY: tempLineY,
          textHeight: textHeight,
          hasRain: true,
        );
        final rainBottom = rainTop + textHeight;
        expect(
          rainTop,
          greaterThan(skyIconBottom),
          reason: 'tempLineY=$tempLineY overlapped sky icon band',
        );
        expect(
          rainBottom,
          lessThan(precipPillTop),
          reason: 'tempLineY=$tempLineY overlapped precipitation pill',
        );

        final dryTop = InfiniteTimelinePainter.resolveTemperatureLabelY(
          tempLineY: tempLineY,
          textHeight: textHeight,
          hasRain: false,
        );
        expect(dryTop, greaterThan(skyIconBottom));
        expect(dryTop + textHeight, lessThan(115.0));
      }
    });

    test('handles mixed bounded and polar midnight-sun days in the same view', () async {
      // Near Tromsø (69.65°N) across May 19 (bounded) -> May 20 (midnight sun).
      final center = DateTime(2026, 5, 20, 0); // Midnight on polar day
      final ephemeris = FakeEphemerisService(
        sunTimesAt: (date) {
          if (date.day < 20) {
            return SunriseSunsetInfo(
              sunrise: DateTime(date.year, date.month, date.day, 1, 30),
              noon: DateTime(date.year, date.month, date.day, 12),
              sunset: DateTime(date.year, date.month, date.day, 23, 0),
            );
          }
          // Polar day: no sunrise/sunset
          return SunriseSunsetInfo(noon: date);
        },
      );
      final weatherData = <WeatherDataPoint>[
        for (int h = -24; h <= 24; h++)
          WeatherDataPoint(
            time: center.add(Duration(hours: h)),
            temperature: 8.0,
            windSpeed: 2.0,
            windDirection: 90.0,
            cloudCover: 5.0,
            precipitation: 0.0,
          ),
      ];

      final painter = InfiniteTimelinePainter(
        centerTime: center,
        hourWidth: 12.0,
        intervals: const [],
        weatherData: weatherData,
        ephemeris: ephemeris,
        latitude: 69.65,
        longitude: 18.96,
      );

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, 400, 200),
        Paint()..color = const Color(0xFF191715),
      );
      painter.paint(canvas, const Size(400, 200));
      final picture = recorder.endRecording();
      final image = await picture.toImage(400, 200);
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      image.dispose();
      picture.dispose();

      // Center (x=200) is 00:00 on May 20 (polar midnight sun): must show warm sun pixels!
      int warmPixels = 0;
      for (int y = 67; y <= 88; y++) {
        for (int x = 192; x <= 208; x++) {
          final offset = (y * 400 + x) * 4;
          final r = bytes.getUint8(offset);
          final g = bytes.getUint8(offset + 1);
          final b = bytes.getUint8(offset + 2);
          if (r - b >= 35 && g - b >= 20) {
            warmPixels++;
          }
        }
      }
      expect(warmPixels, greaterThan(40));
    });
  });
}
