import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../../core/garden/field_journal_entry.dart';
import '../../core/garden/garden_profile.dart';
import '../../services/ephemeris_service.dart';
import '../../services/weather_service.dart';
import '../painters/infinite_timeline_painter.dart';
import '../theme/goethean_palette.dart';
import '../theme/system_font_cache.dart';

/// Controller for programmatic interaction with [TimeScrollView].
final class TimeScrollController {
  _TimeScrollViewState? _state;

  /// Scrolls the timeline to the current date and time.
  void scrollToNow() => _state?._scrollToNow();

  /// Scrolls the timeline to a specific date and time.
  void scrollToTime(DateTime time) => _state?._scrollToTime(time);
}

/// Interactive timeline scroll view showing celestial events, biodynamic qualities, and weather.
final class TimeScrollView extends StatefulWidget {
  /// Ephemeris service dependency.
  final EphemerisService ephemeris;

  /// Weather service dependency.
  final WeatherService weatherService;

  /// Callback fired when user selects a time on the timeline.
  final ValueChanged<DateTime> onTimeSelected;

  /// Optional controller.
  final TimeScrollController? controller;

  /// Latitude coordinate.
  final double latitude;

  /// Longitude coordinate.
  final double longitude;

  /// Whether to show biodynamic prep overlay indicators on timeline.
  final bool showBiodynamicOverlay;

  /// Optional callback dispatched whenever visible weather observations or forecasts change.
  final ValueChanged<List<WeatherDataPoint>>? onWeatherDataChanged;

  /// Logged biodynamic field journal entries rendered as markers on the timeline.
  final List<FieldJournalEntry> journalEntries;

  /// Optional callback invoked when the user taps a journal marker on the timeline.
  final ValueChanged<FieldJournalEntry>? onJournalEntryTapped;

  /// Planned garden tasks rendered as dashed succession markers on the timeline.
  final List<QueuedGardenTask> queuedTasks;

  /// Optional callback invoked when the user taps a planned task marker on the timeline.
  final ValueChanged<QueuedGardenTask>? onPlannedTaskTapped;

  /// Creates a [TimeScrollView].
  const TimeScrollView({
    super.key,
    required this.ephemeris,
    required this.weatherService,
    required this.onTimeSelected,
    this.onWeatherDataChanged,
    this.journalEntries = const [],
    this.onJournalEntryTapped,
    this.queuedTasks = const [],
    this.onPlannedTaskTapped,
    this.controller,
    this.latitude = 54.9037,
    this.longitude = 10.6074,
    this.showBiodynamicOverlay = false,
  });

  @override
  State<TimeScrollView> createState() => _TimeScrollViewState();
}

final class _TimeScrollViewState extends State<TimeScrollView>
    with SingleTickerProviderStateMixin {
  late DateTime _centerTime;
  late DateTime _baseTime;
  double _panOffset = 0.0;
  late final ValueNotifier<double> _panOffsetNotifier = ValueNotifier<double>(
    0.0,
  );
  double _viewportWidth = 400.0;
  double _hourWidth = 400.0 / (7 * 24);
  final double _minHourWidth = 0.5;
  final double _maxHourWidth = 500.0;
  bool _initialZoomSet = false;

  double _baseScaleHourWidth = 400.0 / (7 * 24);

  List<CalendarInterval> _visibleIntervals = [];
  List<WeatherDataPoint> _weatherData = [];
  DateTime? _cachedStart;
  DateTime? _cachedEnd;

  bool _isLoading = false;
  Timer? _updateTimer;
  int _updateRequestId = 0;

  late AnimationController _momentumController;
  double _lastMomentumValue = 0.0;

  ui.Image? _rootImage;
  ui.Image? _leafImage;
  ui.Image? _flowerImage;
  ui.Image? _fruitImage;
  ui.Image? _noneImage;
  ui.Image? _grayDayImage;

  InfiniteTimelinePainter? _cachedPainter;

  Future<void> _loadIcons() async {
    final images = await Future.wait<ui.Image>([
      _loadAssetImage('assets/icons/root.png'),
      _loadAssetImage('assets/icons/leaf.png'),
      _loadAssetImage('assets/icons/flower.png'),
      _loadAssetImage('assets/icons/fruit.png'),
      _loadAssetImage('assets/icons/none.png'),
      _loadAssetImage('assets/icons/gray_day.png'),
    ]);
    if (!mounted) {
      for (final img in images) {
        img.dispose();
      }
      return;
    }
    _rootImage = images[0];
    _leafImage = images[1];
    _flowerImage = images[2];
    _fruitImage = images[3];
    _noneImage = images[4];
    _grayDayImage = images[5];
    _cachedPainter = null;
    setState(() {});
  }

  Future<ui.Image> _loadAssetImage(String path) async {
    final data = await rootBundle.load(path);
    final codec = await ui.instantiateImageCodec(
      data.buffer.asUint8List(),
      targetWidth: 96,
    );
    final frameInfo = await codec.getNextFrame();
    codec.dispose();
    return frameInfo.image;
  }

  @override
  void initState() {
    super.initState();
    widget.controller?._state = this;
    _centerTime = DateTime.now();
    _baseTime = _centerTime;

    _momentumController = AnimationController.unbounded(vsync: this);
    _momentumController.addListener(_handleMomentumTick);

    _scheduleUpdate(immediate: true);
    _loadIcons();
  }

  void _handleMomentumTick() {
    if (!_momentumController.isAnimating) {
      return;
    }
    final delta = _momentumController.value - _lastMomentumValue;
    _lastMomentumValue = _momentumController.value;
    _applyPanDelta(delta);
  }

  bool get _needsDataRefresh =>
      _cachedStart == null ||
      _cachedEnd == null ||
      _centerTime.difference(_cachedStart!).inDays < 30 ||
      _cachedEnd!.difference(_centerTime).inDays < 30;

  /// Horizontal pan overhang on each side of the viewport. Capped at 480 px
  /// so wide desktop viewports avoid recording and replaying 3x-wide offscreen
  /// timeline geometry while still keeping smooth drag room before recentering.
  static double _panBufferFor(double viewportWidth) =>
      math.min(viewportWidth * 0.5, 480.0);

  void _applyPanDelta(double dx) {
    if (dx == 0 || !dx.isFinite || _hourWidth <= 0) {
      return;
    }
    _panOffset += dx;
    final secondsOffset = (-_panOffset / _hourWidth * 3600.0).toInt();
    final nextCenterTime = _baseTime.add(Duration(seconds: secondsOffset));
    final timeChanged = nextCenterTime != _centerTime;
    _centerTime = nextCenterTime;

    final panBuffer = _panBufferFor(_viewportWidth);
    if (_panOffset.abs() > panBuffer) {
      _cachedPainter = null;
      setState(() {
        _baseTime = _centerTime;
        _panOffset = 0.0;
        _panOffsetNotifier.value = 0.0;
      });
    } else {
      _panOffsetNotifier.value = _panOffset;
    }
    if (timeChanged) {
      widget.onTimeSelected(_centerTime);
      _scheduleUpdate();
    }
  }

  void _scheduleUpdate({bool immediate = false}) {
    if (immediate) {
      _updateTimer?.cancel();
      _updateTimer = null;
      _performUpdate();
      return;
    }
    if (!_needsDataRefresh) {
      if (_updateTimer != null) {
        _updateTimer!.cancel();
        _updateTimer = null;
      }
      return;
    }
    _updateTimer?.cancel();
    _updateTimer = Timer(const Duration(milliseconds: 100), _performUpdate);
  }

  List<CalendarInterval> _mergeIntervals(
    List<CalendarInterval> list1,
    List<CalendarInterval> list2,
  ) {
    final combined = [...list1, ...list2];
    if (combined.isEmpty) {
      return [];
    }
    combined.sort((a, b) => a.start.compareTo(b.start));

    final List<CalendarInterval> merged = [];
    for (final interval in combined) {
      if (merged.isEmpty) {
        merged.add(interval);
      } else {
        final last = merged.last;
        if (interval.start.isBefore(last.end) ||
            interval.start.isAtSameMomentAs(last.end)) {
          if (last.quality == interval.quality &&
              last.isGrayDay == interval.isGrayDay &&
              last.isSpecial == interval.isSpecial &&
              last.message == interval.message) {
            final maxEnd = interval.end.isAfter(last.end)
                ? interval.end
                : last.end;
            merged[merged.length - 1] = CalendarInterval(
              start: last.start,
              end: maxEnd,
              quality: last.quality,
              isGrayDay: last.isGrayDay,
              isSpecial: last.isSpecial,
              message: last.message,
            );
          } else if (interval.end.isAfter(last.end)) {
            if (interval.start.isAfter(last.start)) {
              merged.add(interval);
            }
          }
        } else {
          merged.add(interval);
        }
      }
    }
    return merged;
  }

  Future<void> _performUpdate() async {
    if (!mounted) {
      return;
    }

    final range = const Duration(days: 60);
    final start = _centerTime.subtract(range);
    final end = _centerTime.add(range);

    // These are signed margins: how many days of cached data remain on
    // either side of the centre. A negative value means the centre has moved
    // outside the cached range entirely, so it must also trigger a refetch --
    // taking .abs() here made a far-away centre look well-covered.
    if (_cachedStart == null ||
        _centerTime.difference(_cachedStart!).inDays < 30 ||
        _cachedEnd!.difference(_centerTime).inDays < 30) {
      final requestId = ++_updateRequestId;
      if (_visibleIntervals.isEmpty) {
        setState(() => _isLoading = true);
      }

      final intervals = await widget.ephemeris.getIntervals(start, end);
      if (!mounted || requestId != _updateRequestId) {
        return;
      }

      final merged = _mergeIntervals(_visibleIntervals, intervals);

      _cachedPainter = null;
      setState(() {
        _visibleIntervals = merged;
        _cachedStart = merged.isNotEmpty ? merged.first.start : start;
        _cachedEnd = merged.isNotEmpty ? merged.last.end : end;
        _isLoading = false;
      });

      final now = DateTime.now();
      final List<WeatherDataPoint> combinedWeather = [];

      if (start.isBefore(now)) {
        final histEnd = end.isBefore(now) ? end : now;
        try {
          final histWeather = await widget.weatherService.getHistoricalData(
            widget.latitude,
            widget.longitude,
            start,
            histEnd,
          );
          if (!mounted || requestId != _updateRequestId) {
            return;
          }
          combinedWeather.addAll(
            histWeather.where((p) => !p.time.isAfter(now)),
          );
        } catch (e) {
          debugPrint('Error fetching historical weather: $e');
        }
      }

      if (!mounted || requestId != _updateRequestId) {
        return;
      }

      if (end.isAfter(now)) {
        try {
          final forecast = await widget.weatherService.getForecast(
            widget.latitude,
            widget.longitude,
          );
          if (!mounted || requestId != _updateRequestId) {
            return;
          }
          combinedWeather.addAll(
            forecast.where((p) => p.time.isAfter(now) && p.time.isBefore(end)),
          );
        } catch (e) {
          debugPrint('Error fetching forecast: $e');
        }
      }

      combinedWeather.sort((a, b) => a.time.compareTo(b.time));

      if (mounted && requestId == _updateRequestId) {
        _cachedPainter = null;
        setState(() {
          _weatherData = combinedWeather;
        });
        widget.onWeatherDataChanged?.call(combinedWeather);
      }
    }
  }

  @override
  void didUpdateWidget(TimeScrollView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      oldWidget.controller?._state = null;
      widget.controller?._state = this;
    }
    _cachedPainter = null;
    final ephemerisChanged = widget.ephemeris != oldWidget.ephemeris;
    final locationChanged =
        widget.latitude != oldWidget.latitude ||
        widget.longitude != oldWidget.longitude;
    final weatherChanged = widget.weatherService != oldWidget.weatherService;
    if (ephemerisChanged || locationChanged) {
      _visibleIntervals = [];
    }
    if (ephemerisChanged || locationChanged || weatherChanged) {
      _cachedStart = null;
      _cachedEnd = null;
      _scheduleUpdate(immediate: true);
    }
  }

  void _scrollToNow() {
    _momentumController.stop();
    _cachedPainter = null;
    setState(() {
      _centerTime = DateTime.now();
      _baseTime = _centerTime;
      _panOffset = 0.0;
      _panOffsetNotifier.value = 0.0;
    });
    widget.onTimeSelected(_centerTime);
    _scheduleUpdate(immediate: true);
  }

  void _scrollToTime(DateTime time) {
    if (_centerTime.difference(time).inSeconds.abs() < 2) {
      return;
    }
    _momentumController.stop();
    _cachedPainter = null;
    setState(() {
      _centerTime = time;
      _baseTime = _centerTime;
      _panOffset = 0.0;
      _panOffsetNotifier.value = 0.0;
    });
    _scheduleUpdate(immediate: true);
  }

  InfiniteTimelinePainter _resolvePainter() {
    return _cachedPainter ??= InfiniteTimelinePainter(
      centerTime: _baseTime,
      hourWidth: _hourWidth,
      intervals: _visibleIntervals,
      weatherData: _weatherData,
      journalEntries: widget.journalEntries,
      queuedTasks: widget.queuedTasks,
      ephemeris: widget.ephemeris,
      latitude: widget.latitude,
      longitude: widget.longitude,
      showBiodynamicOverlay: widget.showBiodynamicOverlay,
      rootImage: _rootImage,
      leafImage: _leafImage,
      flowerImage: _flowerImage,
      fruitImage: _fruitImage,
      noneImage: _noneImage,
      grayDayImage: _grayDayImage,
      repaint: SystemFontCache.repaintListenable,
    );
  }

  @override
  void dispose() {
    _updateTimer?.cancel();
    _momentumController.dispose();
    _panOffsetNotifier.dispose();
    widget.controller?._state = null;
    _rootImage?.dispose();
    _leafImage?.dispose();
    _flowerImage?.dispose();
    _fruitImage?.dispose();
    _noneImage?.dispose();
    _grayDayImage?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final rawWidth = constraints.maxWidth;
        _viewportWidth = rawWidth.isFinite && rawWidth > 0 ? rawWidth : 0.0;
        if (!_initialZoomSet && _viewportWidth > 0) {
          _hourWidth = (_viewportWidth / (7 * 24)).clamp(
            _minHourWidth,
            _maxHourWidth,
          );
          _baseScaleHourWidth = _hourWidth;
          _initialZoomSet = true;
          _cachedPainter = null;
        }
        final panBuffer = _panBufferFor(_viewportWidth);
        final canvasWidth = _viewportWidth + panBuffer * 2;
        final painter = _resolvePainter();

        return SizedBox(
          height: 200,
          child: Listener(
            onPointerSignal: (pointerSignal) {
              if (pointerSignal is PointerScrollEvent) {
                GestureBinding.instance.pointerSignalResolver.register(
                  pointerSignal,
                  (PointerSignalEvent event) {
                    if (event is PointerScrollEvent) {
                      final zoomFactor = event.scrollDelta.dy > 0 ? 0.9 : 1.1;
                      final nextHourWidth = (_hourWidth * zoomFactor).clamp(
                        _minHourWidth,
                        _maxHourWidth,
                      );
                      if ((nextHourWidth - _hourWidth).abs() > 1e-4 ||
                          _panOffset != 0.0) {
                        _cachedPainter = null;
                        setState(() {
                          _hourWidth = nextHourWidth;
                          _baseTime = _centerTime;
                          _panOffset = 0.0;
                          _panOffsetNotifier.value = 0.0;
                        });
                      }
                    }
                  },
                );
              }
            },
            child: GestureDetector(
              onTapUp: (details) {
                if (widget.journalEntries.isEmpty &&
                    widget.queuedTasks.isEmpty) {
                  return;
                }
                final dy = details.localPosition.dy;
                final inHitBand =
                    (dy >= 4.0 && dy <= 26.0) || (dy >= 128.0 && dy <= 178.0);
                if (!inHitBand) {
                  return;
                }
                final activePainter = _resolvePainter();
                // The buffered canvas is centered inside the viewport and translated by _panOffset.
                final canvasX =
                    panBuffer + details.localPosition.dx - _panOffset;
                final tapOffset = Offset(canvasX, dy);
                final hitSize = Size(canvasWidth, 200);
                if (widget.journalEntries.isNotEmpty) {
                  final hit = activePainter.hitTestJournalEntry(
                    tapOffset,
                    hitSize,
                  );
                  if (hit != null) {
                    _scrollToTime(hit.timestamp);
                    widget.onTimeSelected(hit.timestamp);
                    widget.onJournalEntryTapped?.call(hit);
                    return;
                  }
                }
                if (widget.queuedTasks.isNotEmpty) {
                  final plannedHit = activePainter.hitTestPlannedTask(
                    tapOffset,
                    hitSize,
                  );
                  if (plannedHit != null &&
                      plannedHit.plannedStartDate != null) {
                    final plannedTime = plannedHit.plannedStartDate!;
                    _scrollToTime(plannedTime);
                    widget.onTimeSelected(plannedTime);
                    widget.onPlannedTaskTapped?.call(plannedHit);
                  }
                }
              },
              onScaleStart: (details) {
                _baseScaleHourWidth = _hourWidth;
                _momentumController.stop();
              },
              onScaleUpdate: (details) {
                if (details.scale != 1.0) {
                  final nextHourWidth = (_baseScaleHourWidth * details.scale)
                      .clamp(_minHourWidth, _maxHourWidth);
                  if ((nextHourWidth - _hourWidth).abs() > 1e-4 ||
                      _panOffset != 0.0) {
                    _cachedPainter = null;
                    setState(() {
                      _hourWidth = nextHourWidth;
                      _baseTime = _centerTime;
                      _panOffset = 0.0;
                      _panOffsetNotifier.value = 0.0;
                    });
                  }
                } else {
                  _applyPanDelta(details.focalPointDelta.dx);
                }
              },
              onScaleEnd: (details) {
                final velocity = details.velocity.pixelsPerSecond.dx;
                if (velocity.abs() > 100) {
                  final simulation = FrictionSimulation(0.1, 0.0, velocity);
                  _lastMomentumValue = 0.0;
                  _momentumController.animateWith(simulation);
                }
              },
              child: Container(
                color: Colors.transparent,
                child: Stack(
                  children: [
                    if (_isLoading)
                      const Center(child: CircularProgressIndicator()),
                    IgnorePointer(
                      child: ClipRect(
                        child: ValueListenableBuilder<double>(
                          valueListenable: _panOffsetNotifier,
                          builder: (context, panOffset, child) {
                            return Transform.translate(
                              offset: Offset(panOffset, 0),
                              child: child,
                            );
                          },
                          child: OverflowBox(
                            maxWidth: canvasWidth,
                            minWidth: canvasWidth,
                            child: RepaintBoundary(
                              child: CustomPaint(
                                isComplex: true,
                                willChange: false,
                                size: Size(canvasWidth, 200),
                                painter: painter,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const IgnorePointer(
                      child: RepaintBoundary(
                        child: Align(
                          alignment: Alignment.center,
                          child: SizedBox(
                            width: 24,
                            height: double.infinity,
                            child: CustomPaint(
                              painter: _OrganicPlumbNeedlePainter(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Sculpted golden-brass botanical plumb-needle replacing the flat red debugger line.
final class _OrganicPlumbNeedlePainter extends CustomPainter {
  const _OrganicPlumbNeedlePainter();

  static final Paint _auraPaint = Paint()
    ..color = GoetheanPalette.aspectGold.withValues(alpha: 0.36)
    ..strokeWidth = 6.0
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5.0);

  static Size? _cachedSize;
  static Path? _cachedShaftPath;
  static Paint? _cachedShaftPaint;
  static Path? _cachedFinialPath;
  static Paint? _cachedFinialPaint;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 ||
        size.height <= 0 ||
        !size.width.isFinite ||
        !size.height.isFinite) {
      return;
    }
    final cx = size.width / 2;

    if (_cachedSize != size ||
        _cachedShaftPath == null ||
        _cachedShaftPaint == null ||
        _cachedFinialPath == null ||
        _cachedFinialPaint == null) {
      _cachedSize = size;
      _cachedShaftPath = Path()
        ..moveTo(cx - 1.6, 12)
        ..lineTo(cx + 1.6, 12)
        ..lineTo(cx + 0.5, size.height - 8)
        ..lineTo(cx, size.height)
        ..lineTo(cx - 0.5, size.height - 8)
        ..close();

      _cachedShaftPaint = Paint()
        ..shader = ui.Gradient.linear(
          const Offset(0, 0),
          Offset(0, size.height),
          [
            const Color(0xFFFFF3C4),
            GoetheanPalette.aspectGold,
            const Color(0xFFC88A32),
          ],
          const [0.0, 0.45, 1.0],
        );

      _cachedFinialPath = Path()
        ..moveTo(cx, 0)
        ..cubicTo(cx + 6.5, 3.5, cx + 5.5, 10.5, cx, 14.5)
        ..cubicTo(cx - 5.5, 10.5, cx - 6.5, 3.5, cx, 0)
        ..close();

      _cachedFinialPaint = Paint()
        ..shader = ui.Gradient.radial(
          Offset(cx - 1.5, 5.0),
          8.0,
          [
            const Color(0xFFFFFBE6),
            GoetheanPalette.aspectGold,
            const Color(0xFF9E6B24),
          ],
          const [0.0, 0.55, 1.0],
        );
    }

    // Soft warm sunbeam aura along the needle shaft
    canvas.drawLine(Offset(cx, 6), Offset(cx, size.height - 4), _auraPaint);

    // Tapered brass/gold needle shaft
    canvas.drawPath(_cachedShaftPath!, _cachedShaftPaint!);

    // Sculpted Goetheanum diamond-teardrop finial at the top crown
    canvas.drawPath(_cachedFinialPath!, _cachedFinialPaint!);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
