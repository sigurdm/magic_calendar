import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/models/models.dart';
import 'plant_quality_card.dart';

/// Cached [ui.FragmentProgram] for the cold-pressed cotton paper shader.
ui.FragmentProgram? _papercutPaperProgram;

/// Cached [ui.FragmentProgram] for staining black-background watercolor
/// illustrations cleanly onto the cream archival backplate.
ui.FragmentProgram? _watercolorPlateProgram;

/// App-wide cache of decoded botanical watercolor illustrations (`assets/icons/*.png`).
final Map<String, ui.Image> _botanicalImageCache = {};

/// In-flight asset decode futures keyed by asset path to avoid duplicate work.
final Map<String, Future<ui.Image?>> _botanicalImageLoads = {};

/// Asynchronously loads `shaders/papercut_paper.frag` for matte cotton cardstock
/// rendering across the layered Psaligrafi shadowbox.
Future<ui.FragmentProgram?> loadPapercutPaperShader() async {
  if (_papercutPaperProgram != null) return _papercutPaperProgram;
  try {
    _papercutPaperProgram = await ui.FragmentProgram.fromAsset(
      'shaders/papercut_paper.frag',
    );
    return _papercutPaperProgram;
  } catch (e) {
    debugPrint('Could not load papercut_paper.frag (using fallback): $e');
    return null;
  }
}

/// Asynchronously loads `shaders/watercolor_plate.frag` for compositing the
/// botanical watercolor illustrations directly onto the cream cotton backplate.
Future<ui.FragmentProgram?> loadWatercolorPlateShader() async {
  if (_watercolorPlateProgram != null) return _watercolorPlateProgram;
  try {
    _watercolorPlateProgram = await ui.FragmentProgram.fromAsset(
      'shaders/watercolor_plate.frag',
    );
    return _watercolorPlateProgram;
  } catch (e) {
    debugPrint('Could not load watercolor_plate.frag (using fallback): $e');
    return null;
  }
}

/// Resolves the botanical watercolor asset path for [quality] and [isGrayDay].
String _botanicalAssetPath(PlantQuality quality, bool isGrayDay) {
  if (isGrayDay) return 'assets/icons/gray_day.png';
  switch (quality) {
    case PlantQuality.root:
      return 'assets/icons/root.png';
    case PlantQuality.leaf:
      return 'assets/icons/leaf.png';
    case PlantQuality.flower:
      return 'assets/icons/flower.png';
    case PlantQuality.fruit:
      return 'assets/icons/fruit.png';
    case PlantQuality.none:
      return 'assets/icons/none.png';
  }
}

/// Per-element watercolor calibration on the cream archival backplate.
final class _WatercolorPlateSpec {
  final double pigmentBoost;
  final double heightScale;
  final double aspectScale;
  final double verticalShift;
  final double watermarkOpacity;

  const _WatercolorPlateSpec({
    required this.pigmentBoost,
    required this.heightScale,
    required this.aspectScale,
    required this.verticalShift,
    required this.watermarkOpacity,
  });

  factory _WatercolorPlateSpec.forInfo(PlantQuality quality, bool isGrayDay) {
    if (isGrayDay) {
      return const _WatercolorPlateSpec(
        pigmentBoost: 0.72,
        heightScale: 1.18,
        aspectScale: 1.0,
        verticalShift: 0.0,
        watermarkOpacity: 0.48,
      );
    }
    switch (quality) {
      case PlantQuality.flower:
        // Pale blush peony: boost chroma/depth so petals glow warmly on cream,
        // and tuck the stem base seamlessly behind the lower papercut rim.
        return const _WatercolorPlateSpec(
          pigmentBoost: 0.90,
          heightScale: 1.34,
          aspectScale: 1.0,
          verticalShift: 6.0,
          watermarkOpacity: 0.72,
        );
      case PlantQuality.leaf:
        // Wide sweeping emerald spray: generous horizontal reach with clear tint.
        return const _WatercolorPlateSpec(
          pigmentBoost: 0.36,
          heightScale: 1.34,
          aspectScale: 1.10,
          verticalShift: 0.0,
          watermarkOpacity: 0.56,
        );
      case PlantQuality.root:
        // Tree-root web has ~7% vertical padding inside the square PNG:
        // scale slightly taller so trunk & deep roots tuck cleanly behind both
        // the upper and lower papercut rims with no visible cut edge.
        return const _WatercolorPlateSpec(
          pigmentBoost: 0.14,
          heightScale: 1.50,
          aspectScale: 1.0,
          verticalShift: 6.0,
          watermarkOpacity: 0.42,
        );
      case PlantQuality.fruit:
        // High-contrast golden-crimson fruit: keep radiant in split mode,
        // softer wash behind letters when centered on mobile.
        return const _WatercolorPlateSpec(
          pigmentBoost: 0.22,
          heightScale: 1.32,
          aspectScale: 1.0,
          verticalShift: 2.0,
          watermarkOpacity: 0.44,
        );
      case PlantQuality.none:
        return const _WatercolorPlateSpec(
          pigmentBoost: 0.72,
          heightScale: 1.18,
          aspectScale: 1.0,
          verticalShift: 0.0,
          watermarkOpacity: 0.48,
        );
    }
  }
}

/// Loads and caches the decoded [ui.Image] for [assetPath] from `rootBundle`.
Future<ui.Image?> _loadBotanicalImage(String assetPath) {
  final cached = _botanicalImageCache[assetPath];
  if (cached != null) return Future.value(cached);

  final inFlight = _botanicalImageLoads[assetPath];
  if (inFlight != null) return inFlight;

  final future = () async {
    try {
      final data = await rootBundle.load(assetPath);
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      codec.dispose();
      _botanicalImageCache[assetPath] = frame.image;
      return frame.image;
    } catch (e) {
      debugPrint('Could not load botanical illustration $assetPath: $e');
      return null;
    } finally {
      unawaited(_botanicalImageLoads.remove(assetPath));
    }
  }();

  _botanicalImageLoads[assetPath] = future;
  return future;
}

/// Preloads the shaders and botanical watercolor illustration for [info]
/// (or all elements when [info] is omitted).
Future<void> precachePsaligrafiAssets([CalendarInfo? info]) async {
  await Future.wait([loadPapercutPaperShader(), loadWatercolorPlateShader()]);
  if (info != null) {
    await _loadBotanicalImage(
      _botanicalAssetPath(info.quality, info.isGrayDay),
    );
    return;
  }
  await Future.wait([
    _loadBotanicalImage('assets/icons/leaf.png'),
    _loadBotanicalImage('assets/icons/root.png'),
    _loadBotanicalImage('assets/icons/flower.png'),
    _loadBotanicalImage('assets/icons/fruit.png'),
    _loadBotanicalImage('assets/icons/gray_day.png'),
    _loadBotanicalImage('assets/icons/none.png'),
  ]);
}

/// Placement of the original hand-painted watercolor illustration on the cream
/// archival backplate underneath the five paper-cut layers and their shadows.
enum PsaligrafiArtworkLayout {
  /// Places the vivid, unobstructed watercolor plate alongside the editorial
  /// typography on tablet/desktop (`>= 580px`), smoothly centering it behind
  /// the title on compact phone viewports.
  editorialSplit,

  /// Centers the watercolor plate directly behind the typography across all
  /// widths with a soft cream legibility reserve behind the letters.
  centeredPlate,

  /// Pure dyed cotton cardstock and cream backplate with no underlying painting.
  none,
}

/// Adaptive full-width layered botanical papercut shadowbox (*Psaligrafi*).
///
/// Renders five stacked sheets of matte hand-cut cotton cardstock over a warm
/// archival cream backplate. Paper ledge depths and botanical silhouettes stay
/// at natural physical scale as the viewport widens from phone to desktop,
/// progressively unfolding side wing foliage and mid-span sprigs while keeping
/// the center typography stage unobstructed.
///
/// Real-time directional sunlight (morning East, solar noon, late-afternoon
/// West, and nocturnal moonlight) drives multi-depth cast shadows, 1px sunlit
/// cut-edge highlights, and matte raking cotton-paper illumination.
final class PsaligrafiShadowboxCard extends StatefulWidget {
  /// Biodynamic calendar quality and cosmic context for the selected moment.
  final CalendarInfo info;

  /// Selected timestamp driving the solar/lunar light angle and paper warmth.
  ///
  /// When omitted, captures [DateTime.now] once when the widget is first built.
  final DateTime? selectedTime;

  /// Optional explicit height override.
  ///
  /// When omitted, height adapts compactly and continuously across phone,
  /// tablet, and desktop widths (`228..256px`) so the timeline below stays
  /// visible above the fold.
  final double? height;

  /// Whether to show the subtle editorial subtitle under the main day title.
  final bool showSubtitle;

  /// How the original hand-painted watercolor illustration (`assets/icons/*.png`)
  /// is incorporated onto the cream backplate beneath the papercut layers.
  final PsaligrafiArtworkLayout artworkLayout;

  /// Duration of the organic papercut morph animation when jumping directly
  /// between day qualities outside a continuous [TransitionEnvelope] scrub.
  ///
  /// Set to [Duration.zero] to disable jump animations while keeping continuous
  /// cusp transition morphing active.
  final Duration morphDuration;

  /// Creates a [PsaligrafiShadowboxCard].
  const PsaligrafiShadowboxCard({
    super.key,
    required this.info,
    this.selectedTime,
    this.height,
    this.showSubtitle = true,
    this.artworkLayout = PsaligrafiArtworkLayout.centeredPlate,
    this.morphDuration = const Duration(milliseconds: 780),
  });

  /// Computes the default adaptive height for a given card [width].
  static double heightFor(double width) {
    if (width < 460.0) {
      return (width * 0.60).clamp(228.0, 238.0);
    }
    return 238.0 + ((width - 460.0) / 720.0).clamp(0.0, 1.0) * 18.0;
  }

  /// Exposes computed solar/lunar lighting parameters for unit tests.
  @visibleForTesting
  static ({
    bool isDay,
    double lx,
    double ly,
    double lz,
    double daylightFactor,
    double moonlightStrength,
  })
  debugComputeLighting(DateTime time, CalendarInfo info) {
    final light = _PsaligrafiLightState.compute(time, info);
    return (
      isDay: light.isDay,
      lx: light.lx,
      ly: light.ly,
      lz: light.lz,
      daylightFactor: light.daylightFactor,
      moonlightStrength: light.moonlightStrength,
    );
  }

  /// Exposes per-sheet departing and arriving botanical growth factors for
  /// unit tests at normalized transition progress [morphT] (`0.0..1.0`).
  @visibleForTesting
  static ({List<double> fromGrowth, List<double> toGrowth})
  debugComputeMorphGrowth(double morphT) => _computeMorphGrowth(morphT);

  /// Exposes the active morph endpoints, progress, and per-sheet growth factors
  /// for a mounted [PsaligrafiShadowboxCard] element in widget tests.
  @visibleForTesting
  static ({
    PlantQuality fromQuality,
    PlantQuality toQuality,
    double morphT,
    List<double> fromGrowth,
    List<double> toGrowth,
  })?
  debugMorphStateOf(BuildContext context) {
    final state = context is StatefulElement ? context.state : null;
    if (state is! _PsaligrafiShadowboxCardState) return null;
    return state._debugMorphState();
  }

  /// Exposes the generated botanical paths and [safeTextRect] for geometry tests.
  @visibleForTesting
  static ({Rect safeTextRect, List<Path> botanicalPaths})
  debugBuildBotanicalPaths(
    Size size,
    PlantQuality quality, {
    bool isGrayDay = false,
  }) {
    final geometry = _PsaligrafiGeometry.build(
      size: size,
      fromQuality: quality,
      fromIsGrayDay: isGrayDay,
      toQuality: quality,
      toIsGrayDay: isGrayDay,
      morphT: 0.0,
    );
    return (
      safeTextRect: geometry.safeTextRect,
      botanicalPaths: [for (final s in geometry.sheets) s.botanicalPath],
    );
  }

  @override
  State<PsaligrafiShadowboxCard> createState() =>
      _PsaligrafiShadowboxCardState();
}

typedef _PsaligrafiThemeKey = ({PlantQuality quality, bool isGrayDay});

double _morphSmoothstep(double edge0, double edge1, double x) {
  final t = ((x - edge0) / (edge1 - edge0)).clamp(0.0, 1.0);
  return t * t * (3.0 - 2.0 * t);
}

/// Staggered per-sheet morph progress (`0.0..1.0`) so inner sheets (`k = 4`)
/// initiate metamorphosis first and ripple outward to the foreground canopy (`k = 0`).
double _sheetMorphProgress(double morphT, int layerIndex) {
  final delay = (4 - layerIndex) * 0.05;
  return ((morphT - delay) / 0.80).clamp(0.0, 1.0);
}

/// Computes per-sheet departing and arriving botanical growth factors (`0.0..1.0`)
/// for normalized transition progress [morphT]. Shared by both the path builder
/// and unit tests.
({List<double> fromGrowth, List<double> toGrowth}) _computeMorphGrowth(
  double morphT,
) {
  final clamped = morphT.clamp(0.0, 1.0);
  final fromGrowth = List<double>.generate(5, (k) {
    final s = _morphSmoothstep(0.0, 1.0, _sheetMorphProgress(clamped, k));
    return math.pow(1.0 - s, 0.78).toDouble();
  }, growable: false);
  final toGrowth = List<double>.generate(5, (k) {
    final s = _morphSmoothstep(0.0, 1.0, _sheetMorphProgress(clamped, k));
    return math.pow(s, 0.78).toDouble();
  }, growable: false);
  return (fromGrowth: fromGrowth, toGrowth: toGrowth);
}

final class _PsaligrafiShadowboxCardState extends State<PsaligrafiShadowboxCard>
    with SingleTickerProviderStateMixin {
  static const int _sheetCount = 5;
  static const int _totalShaderLayers = _sheetCount + 1; // 5 sheets + backplate
  static const double _shadowBleed = 44.0;
  static const double _maxBakeDimensionPx = 2560.0;
  static const Duration _rebakeDebounce = Duration(milliseconds: 150);

  List<ui.FragmentShader>? _layerShaders;
  ui.FragmentShader? _fromWatercolorShader;
  ui.FragmentShader? _toWatercolorShader;
  final Map<String, ui.Image> _loadedArtworks = {};
  final Set<String> _pendingArtworkLoads = {};
  bool _shadersReady = false;
  late final DateTime _fallbackTime = DateTime.now();

  late final AnimationController _morphController;
  late _PsaligrafiThemeKey _animFromTheme;
  late _PsaligrafiThemeKey _animToTheme;
  late _PsaligrafiThemeKey _animTargetTheme;
  bool _wasCusp = false;
  _PsaligrafiThemeKey? _lastCuspFrom;
  _PsaligrafiThemeKey? _lastCuspTo;
  double _lastCuspT = 0.0;

  // Cached geometry keyed by rounded viewport dimensions & morph state.
  _PsaligrafiGeometryKey? _cachedGeometryKey;
  _PsaligrafiGeometry? _cachedGeometry;

  // Offscreen baked shadowbox image (drop shadow, 6 cotton-paper shaders,
  // watercolor plate, 7 cast shadows, and centered clarity cushion) so
  // scrolling on Flutter Web composites a single GPU textured quad per frame.
  _PsaligrafiBakeKey? _bakedKey;
  ui.Image? _bakedImage;
  double _bakedScale = 1.0;
  _PsaligrafiBakeKey? _scheduledBakeKey;
  _PendingBakeRequest? _pendingBake;
  bool _postFrameBakePending = false;
  Timer? _bakeDebounceTimer;
  final List<ui.Image> _pendingDisposeImages = [];

  static ({_PsaligrafiThemeKey from, _PsaligrafiThemeKey to, double progress})?
  _extractCusp(CalendarInfo info) {
    if (info.isGrayDay) return null;
    final env = info.transitionEnvelope;
    if (env == null || !env.isTransition) return null;
    if (env.fromQuality == env.toQuality ||
        env.fromQuality == PlantQuality.none ||
        env.toQuality == PlantQuality.none) {
      return null;
    }
    return (
      from: (quality: env.fromQuality, isGrayDay: false),
      to: (quality: env.toQuality, isGrayDay: false),
      progress: env.progress.clamp(0.0, 1.0),
    );
  }

  static _PsaligrafiThemeKey _steadyThemeFor(CalendarInfo info) =>
      (quality: info.quality, isGrayDay: info.isGrayDay);

  @override
  void initState() {
    super.initState();
    _morphController = AnimationController(
      vsync: this,
      duration: widget.morphDuration,
      value: 1.0,
    )..addStatusListener(_onMorphStatusChanged);

    final cusp = _extractCusp(widget.info);
    if (cusp != null) {
      _wasCusp = true;
      _lastCuspFrom = cusp.from;
      _lastCuspTo = cusp.to;
      _lastCuspT = cusp.progress;
      _animFromTheme = cusp.from;
      _animToTheme = cusp.to;
      _animTargetTheme = cusp.progress >= 0.5 ? cusp.to : cusp.from;
      _morphController.value = cusp.progress;
    } else {
      final steady = _steadyThemeFor(widget.info);
      _animFromTheme = steady;
      _animToTheme = steady;
      _animTargetTheme = steady;
    }

    _initShaders();
    _syncArtworksForCurrentMorph();
  }

  void _onMorphStatusChanged(AnimationStatus status) {
    if (!mounted || _wasCusp || _animFromTheme == _animToTheme) return;
    final reachedTarget =
        (status == AnimationStatus.completed &&
            _animTargetTheme == _animToTheme) ||
        (status == AnimationStatus.dismissed &&
            _animTargetTheme == _animFromTheme);
    if (reachedTarget) {
      setState(() {
        _animFromTheme = _animTargetTheme;
        _animToTheme = _animTargetTheme;
      });
    }
  }

  ({
    PlantQuality fromQuality,
    PlantQuality toQuality,
    double morphT,
    List<double> fromGrowth,
    List<double> toGrowth,
  })
  _debugMorphState() {
    final cusp = _extractCusp(widget.info);
    final _PsaligrafiThemeKey fromTheme;
    final _PsaligrafiThemeKey toTheme;
    final double morphT;
    if (cusp != null) {
      fromTheme = cusp.from;
      toTheme = cusp.to;
      morphT = cusp.progress;
    } else if (_animFromTheme != _animToTheme) {
      fromTheme = _animFromTheme;
      toTheme = _animToTheme;
      morphT = _morphController.value.clamp(0.0, 1.0);
    } else {
      final steady = _steadyThemeFor(widget.info);
      fromTheme = steady;
      toTheme = steady;
      morphT = 0.0;
    }
    final growth = _computeMorphGrowth(morphT);
    return (
      fromQuality: fromTheme.quality,
      toQuality: toTheme.quality,
      morphT: morphT,
      fromGrowth: growth.fromGrowth,
      toGrowth: growth.toGrowth,
    );
  }

  Duration _scaledMorphDuration(double fraction) {
    final ms = math.max(
      1,
      (widget.morphDuration.inMilliseconds * fraction.clamp(0.0, 1.0)).round(),
    );
    return Duration(milliseconds: ms);
  }

  @override
  void didUpdateWidget(covariant PsaligrafiShadowboxCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.morphDuration != oldWidget.morphDuration) {
      _morphController.duration = widget.morphDuration;
      if (widget.morphDuration == Duration.zero &&
          _morphController.isAnimating) {
        _morphController.stop();
        _morphController.value = 1.0;
        _animFromTheme = _animTargetTheme;
        _animToTheme = _animTargetTheme;
      }
    }

    final nextCusp = _extractCusp(widget.info);
    final nextSteady = _steadyThemeFor(widget.info);

    if (nextCusp != null) {
      if (_morphController.isAnimating) {
        _morphController.stop();
      }
      _wasCusp = true;
      _lastCuspFrom = nextCusp.from;
      _lastCuspTo = nextCusp.to;
      _lastCuspT = nextCusp.progress;
      _animFromTheme = nextCusp.from;
      _animToTheme = nextCusp.to;
      _animTargetTheme = nextCusp.progress >= 0.5 ? nextCusp.to : nextCusp.from;
      _morphController.value = nextCusp.progress;
    } else if (_wasCusp) {
      final prevFrom = _lastCuspFrom ?? _animFromTheme;
      final prevTo = _lastCuspTo ?? _animToTheme;
      final prevT = _lastCuspT;
      _wasCusp = false;
      _lastCuspFrom = null;
      _lastCuspTo = null;

      if (widget.morphDuration == Duration.zero) {
        _animFromTheme = nextSteady;
        _animToTheme = nextSteady;
        _animTargetTheme = nextSteady;
        _morphController.value = 1.0;
      } else if (nextSteady == prevTo && prevT < 0.99) {
        // Continue forward directly from prevT on the same (prevFrom -> prevTo)
        // endpoints so all staggered sheets stay strictly C0 continuous.
        _cancelPendingBake();
        _animFromTheme = prevFrom;
        _animToTheme = prevTo;
        _animTargetTheme = prevTo;
        _morphController.value = prevT;
        _morphController.animateTo(
          1.0,
          duration: _scaledMorphDuration(1.0 - prevT),
          curve: Curves.easeOutCubic,
        );
      } else if (nextSteady == prevFrom && prevT > 0.01) {
        // Rewind directly from prevT back to 0.0 on the same (prevFrom -> prevTo)
        // endpoints so staggered sheets never pop by swapping endpoints.
        _cancelPendingBake();
        _animFromTheme = prevFrom;
        _animToTheme = prevTo;
        _animTargetTheme = prevFrom;
        _morphController.value = prevT;
        _morphController.animateBack(
          0.0,
          duration: _scaledMorphDuration(prevT),
          curve: Curves.easeOutCubic,
        );
      } else if (nextSteady != prevTo && nextSteady != prevFrom) {
        // Jumping from a cusp directly to an unrelated third quality hands off
        // from whichever cusp side currently dominates (avoiding 3-way blending).
        _cancelPendingBake();
        final dominant = prevT < 0.5 ? prevFrom : prevTo;
        _animFromTheme = dominant;
        _animToTheme = nextSteady;
        _animTargetTheme = nextSteady;
        _morphController.value = 0.0;
        _morphController.animateTo(
          1.0,
          duration: widget.morphDuration,
          curve: Curves.easeInOutCubic,
        );
      } else {
        _animFromTheme = nextSteady;
        _animToTheme = nextSteady;
        _animTargetTheme = nextSteady;
        _morphController.value = 1.0;
      }
    } else if (nextSteady != _animTargetTheme) {
      if (widget.morphDuration == Duration.zero) {
        _animFromTheme = nextSteady;
        _animToTheme = nextSteady;
        _animTargetTheme = nextSteady;
        _morphController.value = 1.0;
      } else if (_animFromTheme != _animToTheme &&
          nextSteady == _animFromTheme) {
        // Reverse in place without swapping endpoints so per-sheet stagger
        // remains strictly continuous.
        _cancelPendingBake();
        final currentT = _morphController.value.clamp(0.0, 1.0);
        _animTargetTheme = _animFromTheme;
        if (currentT <= 0.001) {
          _morphController.stop();
          _animToTheme = _animFromTheme;
        } else {
          _morphController.animateBack(
            0.0,
            duration: _scaledMorphDuration(currentT),
            curve: Curves.easeInOutCubic,
          );
        }
      } else if (_animFromTheme != _animToTheme && nextSteady == _animToTheme) {
        // Re-forward in place toward _animToTheme without swapping endpoints.
        _cancelPendingBake();
        final currentT = _morphController.value.clamp(0.0, 1.0);
        _animTargetTheme = _animToTheme;
        if (currentT >= 0.999) {
          _morphController.stop();
          _animFromTheme = _animToTheme;
        } else {
          _morphController.animateTo(
            1.0,
            duration: _scaledMorphDuration(1.0 - currentT),
            curve: Curves.easeInOutCubic,
          );
        }
      } else {
        // Fresh jump (or interruption by an unrelated third quality, which
        // intentionally hands off from the currently dominant theme to avoid
        // 3-way botanical blending).
        _cancelPendingBake();
        final currentDominant =
            _animFromTheme != _animToTheme && _morphController.value < 0.5
            ? _animFromTheme
            : _animToTheme;
        _animFromTheme = currentDominant;
        _animToTheme = nextSteady;
        _animTargetTheme = nextSteady;
        _morphController.value = 0.0;
        _morphController.animateTo(
          1.0,
          duration: widget.morphDuration,
          curve: Curves.easeInOutCubic,
        );
      }
    }

    if (widget.info.quality != oldWidget.info.quality ||
        widget.info.isGrayDay != oldWidget.info.isGrayDay ||
        widget.info.transitionEnvelope?.isTransition !=
            oldWidget.info.transitionEnvelope?.isTransition ||
        widget.info.transitionEnvelope?.fromQuality !=
            oldWidget.info.transitionEnvelope?.fromQuality ||
        widget.info.transitionEnvelope?.toQuality !=
            oldWidget.info.transitionEnvelope?.toQuality ||
        widget.artworkLayout != oldWidget.artworkLayout) {
      _syncArtworksForCurrentMorph();
    }
  }

  Future<void> _initShaders() async {
    final cachedPaper = _papercutPaperProgram;
    final cachedPlate = _watercolorPlateProgram;
    if (cachedPaper != null) {
      _layerShaders = List.generate(
        _totalShaderLayers,
        (_) => cachedPaper.fragmentShader(),
        growable: false,
      );
    }
    if (cachedPlate != null) {
      _fromWatercolorShader = cachedPlate.fragmentShader();
      _toWatercolorShader = cachedPlate.fragmentShader();
    }
    if (_layerShaders != null &&
        _fromWatercolorShader != null &&
        _toWatercolorShader != null) {
      _shadersReady = true;
      return;
    }

    final results = await Future.wait([
      cachedPaper != null
          ? Future.value(cachedPaper)
          : loadPapercutPaperShader(),
      cachedPlate != null
          ? Future.value(cachedPlate)
          : loadWatercolorPlateShader(),
    ]);
    if (!mounted) return;
    final paperProg = results[0];
    final plateProg = results[1];
    setState(() {
      if (_layerShaders == null && paperProg != null) {
        _layerShaders = List.generate(
          _totalShaderLayers,
          (_) => paperProg.fragmentShader(),
          growable: false,
        );
      }
      if (plateProg != null) {
        _fromWatercolorShader ??= plateProg.fragmentShader();
        _toWatercolorShader ??= plateProg.fragmentShader();
      }
      _shadersReady = true;
    });
  }

  void _syncArtworksForCurrentMorph() {
    if (widget.artworkLayout == PsaligrafiArtworkLayout.none) return;
    _ensureArtworkLoaded(_animFromTheme);
    if (_animToTheme != _animFromTheme) {
      _ensureArtworkLoaded(_animToTheme);
    }
  }

  void _ensureArtworkLoaded(_PsaligrafiThemeKey theme) {
    final path = _botanicalAssetPath(theme.quality, theme.isGrayDay);
    if (_loadedArtworks.containsKey(path)) return;
    final cached = _botanicalImageCache[path];
    if (cached != null) {
      _loadedArtworks[path] = cached;
      return;
    }
    if (_pendingArtworkLoads.contains(path)) return;
    _pendingArtworkLoads.add(path);
    _cancelPendingBake();
    _loadBotanicalImage(path).then((img) {
      _pendingArtworkLoads.remove(path);
      if (!mounted) return;
      setState(() {
        if (img != null) {
          _loadedArtworks[path] = img;
        }
      });
    });
  }

  ui.Image? _artworkForTheme(_PsaligrafiThemeKey theme) {
    if (widget.artworkLayout == PsaligrafiArtworkLayout.none) return null;
    final path = _botanicalAssetPath(theme.quality, theme.isGrayDay);
    return _loadedArtworks[path] ?? _botanicalImageCache[path];
  }

  bool _isArtworkSettledFor(_PsaligrafiThemeKey from, _PsaligrafiThemeKey to) {
    if (widget.artworkLayout == PsaligrafiArtworkLayout.none) return true;
    final fromPath = _botanicalAssetPath(from.quality, from.isGrayDay);
    if (_pendingArtworkLoads.contains(fromPath)) return false;
    if (to != from) {
      final toPath = _botanicalAssetPath(to.quality, to.isGrayDay);
      if (_pendingArtworkLoads.contains(toPath)) return false;
    }
    return true;
  }

  void _cancelPendingBake() {
    _bakeDebounceTimer?.cancel();
    _bakeDebounceTimer = null;
    _pendingBake = null;
    _scheduledBakeKey = null;
  }

  void _deferDisposeImage(ui.Image image) {
    _pendingDisposeImages.add(image);
    if (_pendingDisposeImages.length == 1) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _flushPendingDisposeImages();
      });
    }
  }

  void _flushPendingDisposeImages() {
    if (_pendingDisposeImages.isEmpty) return;
    for (final image in _pendingDisposeImages) {
      image.dispose();
    }
    _pendingDisposeImages.clear();
  }

  void _scheduleBake(
    _PendingBakeRequest request, {
    required bool artworkSettled,
  }) {
    if (!_shadersReady || !artworkSettled || _morphController.isAnimating) {
      return;
    }
    if (request.size.width <= 0 || request.size.height <= 0) return;
    if (_scheduledBakeKey == request.key) return;

    _scheduledBakeKey = request.key;
    _pendingBake = request;

    if (_bakedImage == null) {
      // Initial bake: run immediately after the first settled frame so the
      // cached texture is already warm before the user starts scrolling.
      _bakeDebounceTimer?.cancel();
      _bakeDebounceTimer = null;
      if (!_postFrameBakePending) {
        _postFrameBakePending = true;
        SchedulerBinding.instance.addPostFrameCallback((_) {
          _executePendingBake();
        });
      }
      return;
    }

    // Subsequent changes (timeline scrubbing or window resize): debounce so
    // rapid transitions paint directly without triggering gl.readPixels stalls
    // mid-drag, then bake once settled.
    _bakeDebounceTimer?.cancel();
    _bakeDebounceTimer = Timer(_rebakeDebounce, _executePendingBake);
  }

  void _executePendingBake() {
    _postFrameBakePending = false;
    _bakeDebounceTimer?.cancel();
    _bakeDebounceTimer = null;
    final request = _pendingBake;
    _pendingBake = null;
    if (!mounted || request == null || _morphController.isAnimating) return;
    if (_bakedKey == request.key && _bakedImage != null) return;

    final pixelWidth =
        ((request.size.width + _shadowBleed * 2) * request.bakeScale).ceil();
    final pixelHeight =
        ((request.size.height + _shadowBleed * 2) * request.bakeScale).ceil();
    if (pixelWidth <= 0 || pixelHeight <= 0) return;

    ui.Image? nextImage;
    final recorder = ui.PictureRecorder();
    try {
      final canvas = Canvas(recorder);
      canvas.scale(request.bakeScale);
      canvas.translate(_shadowBleed, _shadowBleed);
      request.painter.paint(canvas, request.size);
      final picture = recorder.endRecording();
      try {
        nextImage = picture.toImageSync(pixelWidth, pixelHeight);
      } finally {
        picture.dispose();
      }
    } catch (e) {
      debugPrint('PsaligrafiShadowboxCard bake failed (using live paint): $e');
      return;
    }

    final previous = _bakedImage;
    setState(() {
      _bakedKey = request.key;
      _bakedImage = nextImage;
      _bakedScale = request.bakeScale;
    });
    if (previous != null) {
      _deferDisposeImage(previous);
    }
  }

  @override
  void dispose() {
    _morphController.removeStatusListener(_onMorphStatusChanged);
    _morphController.dispose();
    _cancelPendingBake();
    _bakedImage?.dispose();
    _bakedImage = null;
    _bakedKey = null;
    _flushPendingDisposeImages();
    final shaders = _layerShaders;
    if (shaders != null) {
      for (final shader in shaders) {
        shader.dispose();
      }
    }
    _fromWatercolorShader?.dispose();
    _toWatercolorShader?.dispose();
    super.dispose();
  }

  _PsaligrafiGeometry _resolveGeometry({
    required Size size,
    required _PsaligrafiThemeKey fromTheme,
    required _PsaligrafiThemeKey toTheme,
    required double morphT,
  }) {
    final bool isMorphing =
        fromTheme != toTheme && morphT > 0.001 && morphT < 0.999;
    final _PsaligrafiThemeKey effectiveFrom = isMorphing
        ? fromTheme
        : (morphT >= 0.999 ? toTheme : fromTheme);
    final _PsaligrafiThemeKey effectiveTo = isMorphing
        ? toTheme
        : effectiveFrom;
    final int qMorphT = isMorphing ? (morphT * 60).round() : 0;

    final _PsaligrafiGeometryKey key = (
      width: size.width.round(),
      height: size.height.round(),
      fromQuality: effectiveFrom.quality,
      fromIsGrayDay: effectiveFrom.isGrayDay,
      toQuality: effectiveTo.quality,
      toIsGrayDay: effectiveTo.isGrayDay,
      qMorphT: qMorphT,
    );
    if (_cachedGeometryKey == key && _cachedGeometry != null) {
      return _cachedGeometry!;
    }
    final built = _PsaligrafiGeometry.build(
      size: size,
      fromQuality: effectiveFrom.quality,
      fromIsGrayDay: effectiveFrom.isGrayDay,
      toQuality: effectiveTo.quality,
      toIsGrayDay: effectiveTo.isGrayDay,
      morphT: isMorphing ? qMorphT / 60.0 : 0.0,
    );
    _cachedGeometryKey = key;
    _cachedGeometry = built;
    return built;
  }

  static Rect _computeArtworkRect({
    required Rect stage,
    required _WatercolorPlateSpec spec,
    required bool useSplitLayout,
    required bool isWide,
  }) {
    final plateH = (stage.height * spec.heightScale).clamp(162.0, 224.0);
    final plateW = plateH * spec.aspectScale;
    if (useSplitLayout) {
      final bayPad = isWide ? 82.0 : 48.0;
      final bayRight = stage.right - bayPad;
      final plateCenterX = math.max(
        stage.center.dx + (isWide ? 112.0 : 76.0),
        bayRight - plateW * 0.46,
      );
      return Rect.fromCenter(
        center: Offset(plateCenterX, stage.center.dy + spec.verticalShift),
        width: plateW,
        height: plateH,
      );
    }
    return Rect.fromCenter(
      center: Offset(stage.center.dx, stage.center.dy + spec.verticalShift),
      width: plateW,
      height: plateH,
    );
  }

  Widget _buildEditorialColumn({
    required _PsaligrafiCopy copy,
    required bool useSplitLayout,
    required bool isCompact,
    required bool isWide,
    required Color overlineColor,
    required Color inkColor,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: useSplitLayout
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        Text(
          copy.overline,
          textAlign: useSplitLayout ? TextAlign.left : TextAlign.center,
          maxLines: 1,
          style: GoogleFonts.cinzel(
            fontSize: isCompact ? 10.5 : 12.0,
            fontWeight: FontWeight.w700,
            letterSpacing: isCompact ? 3.8 : 4.8,
            color: overlineColor,
          ),
        ),
        SizedBox(height: isCompact ? 4.0 : 5.0),
        Text(
          copy.title,
          textAlign: useSplitLayout ? TextAlign.left : TextAlign.center,
          maxLines: 2,
          style: GoogleFonts.cormorantGaramond(
            fontSize: isCompact ? 32.0 : (isWide ? 42.0 : 36.0),
            fontWeight: FontWeight.w700,
            height: 0.98,
            letterSpacing: isCompact ? 2.4 : 3.2,
            color: inkColor,
          ),
        ),
        if (widget.showSubtitle && copy.subtitle.isNotEmpty) ...[
          SizedBox(height: isCompact ? 5.0 : 6.5),
          Text(
            copy.subtitle,
            textAlign: useSplitLayout ? TextAlign.left : TextAlign.center,
            maxLines: 2,
            style: GoogleFonts.cormorantGaramond(
              fontSize: isCompact ? 13.5 : 15.0,
              fontStyle: FontStyle.italic,
              fontWeight: FontWeight.w600,
              height: 1.22,
              color: inkColor.withValues(alpha: 0.84),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    final selectedTime = widget.selectedTime ?? _fallbackTime;
    final light = _PsaligrafiLightState.compute(selectedTime, info);
    final cusp = _extractCusp(info);

    return AnimatedBuilder(
      animation: _morphController,
      builder: (context, _) {
        final _PsaligrafiThemeKey fromTheme;
        final _PsaligrafiThemeKey toTheme;
        final double morphT;
        final bool isCuspTransition;

        if (cusp != null) {
          fromTheme = cusp.from;
          toTheme = cusp.to;
          morphT = cusp.progress;
          isCuspTransition = true;
        } else if (_animFromTheme != _animToTheme) {
          fromTheme = _animFromTheme;
          toTheme = _animToTheme;
          morphT = _morphController.value.clamp(0.0, 1.0);
          isCuspTransition = false;
        } else {
          final steady = _steadyThemeFor(info);
          fromTheme = steady;
          toTheme = steady;
          morphT = 0.0;
          isCuspTransition = false;
        }

        final bool isMorphing =
            fromTheme != toTheme && morphT > 0.001 && morphT < 0.999;
        final _PsaligrafiThemeKey resolvedSingleTheme = morphT >= 0.999
            ? toTheme
            : fromTheme;
        final _PsaligrafiThemeKey effectiveFrom = isMorphing
            ? fromTheme
            : resolvedSingleTheme;
        final _PsaligrafiThemeKey effectiveTo = isMorphing
            ? toTheme
            : resolvedSingleTheme;
        final double effectiveMorphT = isMorphing ? morphT : 0.0;

        final fromPalette = _PsaligrafiPalette.forTheme(
          effectiveFrom.quality,
          effectiveFrom.isGrayDay,
        );
        final toPalette = _PsaligrafiPalette.forTheme(
          effectiveTo.quality,
          effectiveTo.isGrayDay,
        );
        final palette = isMorphing
            ? _PsaligrafiPalette.lerp(fromPalette, toPalette, effectiveMorphT)
            : fromPalette;

        final fromCopy = _PsaligrafiCopy.fromTheme(
          quality: effectiveFrom.quality,
          isGrayDay: effectiveFrom.isGrayDay,
          info: info,
        );
        final toCopy = _PsaligrafiCopy.fromTheme(
          quality: effectiveTo.quality,
          isGrayDay: effectiveTo.isGrayDay,
          info: info,
        );

        return LayoutBuilder(
          builder: (context, constraints) {
            final double width = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 400.0;
            final double height =
                widget.height ?? PsaligrafiShadowboxCard.heightFor(width);

            final size = Size(width, height);
            final geometry = _resolveGeometry(
              size: size,
              fromTheme: effectiveFrom,
              toTheme: effectiveTo,
              morphT: effectiveMorphT,
            );

            final isCompact = width < 440.0;
            final isWide = width >= 760.0;
            final fromArtSpec = _WatercolorPlateSpec.forInfo(
              effectiveFrom.quality,
              effectiveFrom.isGrayDay,
            );
            final toArtSpec = _WatercolorPlateSpec.forInfo(
              effectiveTo.quality,
              effectiveTo.isGrayDay,
            );
            final useSplitLayout =
                widget.artworkLayout ==
                    PsaligrafiArtworkLayout.editorialSplit &&
                width >= 580.0;

            final stage = geometry.innerStageRect;
            final fromArtworkRect = _computeArtworkRect(
              stage: stage,
              spec: fromArtSpec,
              useSplitLayout: useSplitLayout,
              isWide: isWide,
            );
            final toArtworkRect = _computeArtworkRect(
              stage: stage,
              spec: toArtSpec,
              useSplitLayout: useSplitLayout,
              isWide: isWide,
            );

            final Rect textStageRect;
            if (useSplitLayout) {
              final bayPad = isWide ? 82.0 : 48.0;
              final bayLeft = stage.left + bayPad;
              final nearestArtLeft = isMorphing
                  ? math.min(fromArtworkRect.left, toArtworkRect.left)
                  : fromArtworkRect.left;
              final textRight = math.max(
                bayLeft + 140.0,
                nearestArtLeft - (isWide ? 24.0 : 14.0),
              );
              final availableTextW = (textRight - bayLeft).clamp(140.0, 360.0);
              textStageRect = Rect.fromLTRB(
                textRight - availableTextW,
                geometry.safeTextRect.top,
                textRight,
                geometry.safeTextRect.bottom,
              );
            } else {
              textStageRect = geometry.safeTextRect;
            }

            final inkColor = light.isDay
                ? palette.inkColor
                : Color.lerp(palette.inkColor, const Color(0xFF141824), 0.35)!;
            final overlineColor = light.isDay
                ? palette.overlineColor
                : Color.lerp(
                    palette.overlineColor,
                    const Color(0xFF39435E),
                    0.45,
                  )!;

            final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 3.0);
            final totalLogicalW = size.width + _shadowBleed * 2;
            final totalLogicalH = size.height + _shadowBleed * 2;
            final maxScaleForCap =
                _maxBakeDimensionPx / math.max(totalLogicalW, totalLogicalH);
            final bakeScale = math.min(dpr, maxScaleForCap).clamp(1.0, 3.0);

            final fromArtworkImage = _artworkForTheme(effectiveFrom);
            final toArtworkImage = isMorphing
                ? _artworkForTheme(effectiveTo)
                : fromArtworkImage;
            final artworkSettled = _isArtworkSettledFor(
              effectiveFrom,
              effectiveTo,
            );

            final _PsaligrafiBakeKey bakeKey = (
              width: size.width.round(),
              height: size.height.round(),
              scaleKey: (bakeScale * 100).round(),
              fromQuality: effectiveFrom.quality,
              fromIsGrayDay: effectiveFrom.isGrayDay,
              toQuality: effectiveTo.quality,
              toIsGrayDay: effectiveTo.isGrayDay,
              qMorphT: isMorphing ? (effectiveMorphT * 60).round() : 0,
              isDay: light.isDay,
              qLx: (light.lx * 100).round(),
              qLy: (light.ly * 100).round(),
              qLz: (light.lz * 100).round(),
              qDaylight: (light.daylightFactor * 100).round(),
              qMoonlight: (light.moonlightStrength * 100).round(),
              lightColorValue: light.lightColor.toARGB32(),
              artworkLayout: widget.artworkLayout,
              useSplitLayout: useSplitLayout,
              hasPaperShaders: _layerShaders != null,
              hasWatercolorShader: _fromWatercolorShader != null,
              fromArtworkImageId: fromArtworkImage == null
                  ? 0
                  : identityHashCode(fromArtworkImage),
              toArtworkImageId: toArtworkImage == null
                  ? 0
                  : identityHashCode(toArtworkImage),
            );

            final CustomPainter activePainter;
            final cachedBaked = _bakedImage;
            if (!_morphController.isAnimating &&
                cachedBaked != null &&
                _bakedKey == bakeKey) {
              _cancelPendingBake();
              activePainter = _BakedPsaligrafiPainter(
                image: cachedBaked,
                logicalBleed: _shadowBleed,
                bakeScale: _bakedScale,
              );
            } else {
              final livePainter = _PsaligrafiPainter(
                geometry: geometry,
                palette: palette,
                light: light,
                layerShaders: _layerShaders,
                fromWatercolorShader: _fromWatercolorShader,
                toWatercolorShader: _toWatercolorShader,
                fromArtworkImage: fromArtworkImage,
                toArtworkImage: toArtworkImage,
                artworkLayout: widget.artworkLayout,
                fromArtworkRect: fromArtworkRect,
                toArtworkRect: toArtworkRect,
                fromArtworkSpec: fromArtSpec,
                toArtworkSpec: toArtSpec,
                morphT: effectiveMorphT,
                useSplitLayout: useSplitLayout,
              );
              _scheduleBake(
                _PendingBakeRequest(
                  key: bakeKey,
                  painter: livePainter,
                  size: size,
                  bakeScale: bakeScale,
                ),
                artworkSettled: artworkSettled,
              );
              activePainter = livePainter;
            }

            final Widget editorialWidget;
            if (!isMorphing) {
              editorialWidget = _buildEditorialColumn(
                copy: fromCopy,
                useSplitLayout: useSplitLayout,
                isCompact: isCompact,
                isWide: isWide,
                overlineColor: overlineColor,
                inkColor: inkColor,
              );
            } else if (isCuspTransition) {
              final cuspOverline = '${fromCopy.overline} → ${toCopy.overline}';
              final cuspTitle =
                  '${effectiveFrom.quality.displayName.toUpperCase()} → ${effectiveTo.quality.displayName.toUpperCase()}';
              final rhythmTag = info.isMoonAscending
                  ? 'Ascending moon'
                  : 'Descending moon';
              final cuspSubtitle =
                  'Cusp transition · ${(effectiveMorphT * 100).round()}% · $rhythmTag';
              editorialWidget = _buildEditorialColumn(
                copy: _PsaligrafiCopy(
                  overline: cuspOverline,
                  title: cuspTitle,
                  subtitle: cuspSubtitle,
                ),
                useSplitLayout: useSplitLayout,
                isCompact: isCompact,
                isWide: isWide,
                overlineColor: overlineColor,
                inkColor: inkColor,
              );
            } else {
              final fromAlpha =
                  1.0 - _morphSmoothstep(0.14, 0.45, effectiveMorphT);
              final toAlpha = _morphSmoothstep(0.55, 0.86, effectiveMorphT);
              final fromSlideY =
                  -_morphSmoothstep(0.14, 0.45, effectiveMorphT) * 5.0;
              final toSlideY =
                  (1.0 - _morphSmoothstep(0.55, 0.86, effectiveMorphT)) * 5.0;
              editorialWidget = Stack(
                alignment: useSplitLayout
                    ? Alignment.centerLeft
                    : Alignment.center,
                children: [
                  if (fromAlpha > 0.01)
                    Transform.translate(
                      offset: Offset(0, fromSlideY),
                      child: Opacity(
                        opacity: fromAlpha,
                        child: _buildEditorialColumn(
                          copy: fromCopy,
                          useSplitLayout: useSplitLayout,
                          isCompact: isCompact,
                          isWide: isWide,
                          overlineColor: overlineColor,
                          inkColor: inkColor,
                        ),
                      ),
                    ),
                  if (toAlpha > 0.01)
                    Transform.translate(
                      offset: Offset(0, toSlideY),
                      child: Opacity(
                        opacity: toAlpha,
                        child: _buildEditorialColumn(
                          copy: toCopy,
                          useSplitLayout: useSplitLayout,
                          isCompact: isCompact,
                          isWide: isWide,
                          overlineColor: overlineColor,
                          inkColor: inkColor,
                        ),
                      ),
                    ),
                ],
              );
            }

            return RepaintBoundary(
              child: SizedBox(
                width: width,
                height: height,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CustomPaint(
                      isComplex: true,
                      willChange: false,
                      size: size,
                      painter: activePainter,
                    ),
                    // Editorial typography inside the recessed cream paper stage.
                    Positioned.fromRect(
                      rect: textStageRect,
                      child: Align(
                        alignment: useSplitLayout
                            ? Alignment.centerLeft
                            : Alignment.center,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: useSplitLayout
                              ? Alignment.centerLeft
                              : Alignment.center,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: textStageRect.width,
                            ),
                            child: editorialWidget,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Structural cache key for an offscreen baked shadowbox [ui.Image].
typedef _PsaligrafiBakeKey = ({
  int width,
  int height,
  int scaleKey,
  PlantQuality fromQuality,
  bool fromIsGrayDay,
  PlantQuality toQuality,
  bool toIsGrayDay,
  int qMorphT,
  bool isDay,
  int qLx,
  int qLy,
  int qLz,
  int qDaylight,
  int qMoonlight,
  int lightColorValue,
  PsaligrafiArtworkLayout artworkLayout,
  bool useSplitLayout,
  bool hasPaperShaders,
  bool hasWatercolorShader,
  int fromArtworkImageId,
  int toArtworkImageId,
});

/// Pending offscreen bake parameters captured during layout.
final class _PendingBakeRequest {
  final _PsaligrafiBakeKey key;
  final _PsaligrafiPainter painter;
  final Size size;
  final double bakeScale;

  const _PendingBakeRequest({
    required this.key,
    required this.painter,
    required this.size,
    required this.bakeScale,
  });
}

/// Lightweight painter that composites a pre-baked [ui.Image] of the entire
/// shadowbox (drop shadow, cotton-paper shaders, watercolor plate, and cast
/// shadows) in a single `drawImageRect` call with zero per-frame blurs or
/// fragment shader invocations.
final class _BakedPsaligrafiPainter extends CustomPainter {
  static final Paint _blitPaint = Paint()
    ..filterQuality = FilterQuality.low
    ..isAntiAlias = true;

  final ui.Image image;
  final double logicalBleed;
  final double bakeScale;

  const _BakedPsaligrafiPainter({
    required this.image,
    required this.logicalBleed,
    required this.bakeScale,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    final dst = Rect.fromLTWH(
      -logicalBleed,
      -logicalBleed,
      image.width / bakeScale,
      image.height / bakeScale,
    );
    canvas.drawImageRect(image, src, dst, _blitPaint);
  }

  @override
  bool shouldRepaint(covariant _BakedPsaligrafiPainter oldDelegate) {
    return !identical(oldDelegate.image, image) ||
        oldDelegate.logicalBleed != logicalBleed ||
        oldDelegate.bakeScale != bakeScale;
  }
}

/// Structural cache key for the precomputed paper aperture and botanical paths.
typedef _PsaligrafiGeometryKey = ({
  int width,
  int height,
  PlantQuality fromQuality,
  bool fromIsGrayDay,
  PlantQuality toQuality,
  bool toIsGrayDay,
  int qMorphT,
});

/// Six-tone matte archival cotton-paper stack for an element.
///
/// Ordered from outermost sheet (`sheets[0]`) stepping progressively lighter
/// into the recessed shadowbox, ending on the warm cream [backplate].
final class _PsaligrafiPalette {
  final List<Color> sheets; // length 5: index 0 outermost .. 4 innermost
  final Color backplate;
  final Color inkColor;
  final Color overlineColor;
  final Color shadowBase;

  const _PsaligrafiPalette({
    required this.sheets,
    required this.backplate,
    required this.inkColor,
    required this.overlineColor,
    required this.shadowBase,
  });

  static const _PsaligrafiPalette _restPalette = _PsaligrafiPalette(
    sheets: [
      Color(0xFF343230),
      Color(0xFF4D4A46),
      Color(0xFF706B65),
      Color(0xFF9C9790),
      Color(0xFFCAC6BE),
    ],
    backplate: Color(0xFFEEEBE5),
    inkColor: Color(0xFF262422),
    overlineColor: Color(0xFF5D5953),
    shadowBase: Color(0xFF171514),
  );

  factory _PsaligrafiPalette.forTheme(PlantQuality quality, bool isGrayDay) {
    if (isGrayDay) return _restPalette;

    switch (quality) {
      case PlantQuality.leaf:
        return const _PsaligrafiPalette(
          sheets: [
            Color(0xFF363E34),
            Color(0xFF4D5948),
            Color(0xFF6F7E66),
            Color(0xFF9EA991),
            Color(0xFFCACFBD),
          ],
          backplate: Color(0xFFF0E9DA),
          inkColor: Color(0xFF23261F),
          overlineColor: Color(0xFF4F5D48),
          shadowBase: Color(0xFF161A14),
        );
      case PlantQuality.root:
        return const _PsaligrafiPalette(
          sheets: [
            Color(0xFF3E2D25),
            Color(0xFF5E4235),
            Color(0xFF87614E),
            Color(0xFFB4907A),
            Color(0xFFD8C3B1),
          ],
          backplate: Color(0xFFF3EAE0),
          inkColor: Color(0xFF2B1F19),
          overlineColor: Color(0xFF764D3A),
          shadowBase: Color(0xFF1B120E),
        );
      case PlantQuality.flower:
        return const _PsaligrafiPalette(
          sheets: [
            Color(0xFF3A3343),
            Color(0xFF574C65),
            Color(0xFF7C6F8E),
            Color(0xFFA99EB9),
            Color(0xFFD4CDDC),
          ],
          backplate: Color(0xFFF3EFEA),
          inkColor: Color(0xFF26202D),
          overlineColor: Color(0xFF635675),
          shadowBase: Color(0xFF17131D),
        );
      case PlantQuality.fruit:
        return const _PsaligrafiPalette(
          sheets: [
            Color(0xFF452F21),
            Color(0xFF6B482B),
            Color(0xFF986B3A),
            Color(0xFFC59B60),
            Color(0xFFE2CB9F),
          ],
          backplate: Color(0xFFF5EEE1),
          inkColor: Color(0xFF2C2014),
          overlineColor: Color(0xFF875B2A),
          shadowBase: Color(0xFF1C130B),
        );
      case PlantQuality.none:
        return _restPalette;
    }
  }

  static _PsaligrafiPalette lerp(
    _PsaligrafiPalette from,
    _PsaligrafiPalette to,
    double t,
  ) {
    if (t <= 0.0) return from;
    if (t >= 1.0) return to;
    final eased = _morphSmoothstep(0.0, 1.0, t);
    return _PsaligrafiPalette(
      sheets: List<Color>.generate(5, (k) {
        final tk = _morphSmoothstep(0.0, 1.0, _sheetMorphProgress(t, k));
        return Color.lerp(from.sheets[k], to.sheets[k], tk)!;
      }, growable: false),
      backplate: Color.lerp(from.backplate, to.backplate, eased)!,
      inkColor: Color.lerp(from.inkColor, to.inkColor, eased)!,
      overlineColor: Color.lerp(from.overlineColor, to.overlineColor, eased)!,
      shadowBase: Color.lerp(from.shadowBase, to.shadowBase, eased)!,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! _PsaligrafiPalette) return false;
    if (backplate != other.backplate ||
        inkColor != other.inkColor ||
        overlineColor != other.overlineColor ||
        shadowBase != other.shadowBase ||
        sheets.length != other.sheets.length) {
      return false;
    }
    for (int i = 0; i < sheets.length; i++) {
      if (sheets[i] != other.sheets[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAll(sheets),
    backplate,
    inkColor,
    overlineColor,
    shadowBase,
  );
}

/// Editorial copy displayed on the recessed cream cotton backplate.
final class _PsaligrafiCopy {
  final String overline;
  final String title;
  final String subtitle;

  const _PsaligrafiCopy({
    required this.overline,
    required this.title,
    required this.subtitle,
  });

  factory _PsaligrafiCopy.fromTheme({
    required PlantQuality quality,
    required bool isGrayDay,
    required CalendarInfo info,
  }) {
    final String rhythmTag = info.isMoonAscending
        ? 'Ascending moon'
        : 'Descending moon';

    if (isGrayDay) {
      return _PsaligrafiCopy(
        overline: 'COSMIC REST',
        title: 'GRAY DAY',
        subtitle: info.isGrayDay && info.message.isNotEmpty
            ? info.message
            : 'Lunar node pause · Rest soil & tools',
      );
    }

    if (quality == info.quality &&
        !info.isGrayDay &&
        info.message.startsWith('Special')) {
      final heading = info.message.split(':').first.toUpperCase();
      return _PsaligrafiCopy(
        overline: 'SPECIAL ALIGNMENT',
        title: heading,
        subtitle: '$rhythmTag · Heightened cosmic impulse',
      );
    }

    switch (quality) {
      case PlantQuality.root:
        return _PsaligrafiCopy(
          overline: 'EARTH',
          title: 'ROOT DAY',
          subtitle: '$rhythmTag · Grounding impulse for roots & bulbs',
        );
      case PlantQuality.leaf:
        return _PsaligrafiCopy(
          overline: 'WATER',
          title: 'LEAF DAY',
          subtitle: '$rhythmTag · Moist vitality for greens & herbs',
        );
      case PlantQuality.flower:
        return _PsaligrafiCopy(
          overline: 'AIR',
          title: 'FLOWER DAY',
          subtitle: '$rhythmTag · Light impulse for blossoms & aromatics',
        );
      case PlantQuality.fruit:
        return _PsaligrafiCopy(
          overline: 'FIRE',
          title: 'FRUIT DAY',
          subtitle: '$rhythmTag · Warmth impulse for fruits & seeds',
        );
      case PlantQuality.none:
        return _PsaligrafiCopy(
          overline: 'QUIET',
          title: 'REST DAY',
          subtitle: '$rhythmTag · Gentle tending & observation',
        );
    }
  }
}

/// Physical diurnal sunlight / nocturnal moonlight state for the shadowbox.
final class _PsaligrafiLightState {
  final bool isDay;
  final double progress;
  final double lx;
  final double ly;
  final double lz;
  final double daylightFactor;
  final double moonlightStrength;
  final Color lightColor;
  final Color shadowTint;
  final Color edgeHighlightColor;

  const _PsaligrafiLightState({
    required this.isDay,
    required this.progress,
    required this.lx,
    required this.ly,
    required this.lz,
    required this.daylightFactor,
    required this.moonlightStrength,
    required this.lightColor,
    required this.shadowTint,
    required this.edgeHighlightColor,
  });

  static double _wrapSignedDegrees(double degrees) =>
      ((degrees + 180.0) % 360.0) - 180.0;

  static double _smoothstep(double edge0, double edge1, double x) {
    final t = ((x - edge0) / (edge1 - edge0)).clamp(0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
  }

  factory _PsaligrafiLightState.compute(DateTime time, CalendarInfo info) {
    final solar = DiurnalSolarLighting.compute(time, info);
    final diurnal = info.diurnalRhythm;
    final solarNoon =
        diurnal?.solarNoon ?? DateTime(time.year, time.month, time.day, 12, 30);
    final sunrise =
        diurnal?.sunrise ??
        solarNoon.subtract(const Duration(hours: 6, minutes: 15));
    final sunset =
        diurnal?.sunset ?? solarNoon.add(const Duration(hours: 7, minutes: 15));
    final isDay = time.isAfter(sunrise) && time.isBefore(sunset);

    if (isDay) {
      final double progress;
      if (!time.isAfter(solarNoon)) {
        final span = math.max(1, solarNoon.difference(sunrise).inMinutes);
        progress =
            0.5 * (time.difference(sunrise).inMinutes / span).clamp(0.0, 1.0);
      } else {
        final span = math.max(1, sunset.difference(solarNoon).inMinutes);
        progress =
            0.5 +
            0.5 * (time.difference(solarNoon).inMinutes / span).clamp(0.0, 1.0);
      }

      // theta: -0.45*pi at sunrise (left/East), 0 at noon (overhead), +0.45*pi at sunset (right/West).
      final theta = (progress - 0.5) * (math.pi * 0.90);
      final lx = (math.sin(theta) * 0.86).clamp(-0.86, 0.86);
      final ly = -(0.36 + 0.54 * math.cos(theta)).clamp(0.36, 0.90);
      final lz = (0.34 + 0.28 * math.cos(theta)).clamp(0.30, 0.66);

      final Color lightColor;
      final Color shadowTint;
      final Color edgeHighlight;

      if (progress < 0.34) {
        final u = (progress / 0.34).clamp(0.0, 1.0);
        lightColor = Color.lerp(
          const Color(0xFFFFCA78),
          const Color(0xFFFFEAB5),
          u,
        )!;
        shadowTint = const Color(0xFF7B8796);
        edgeHighlight = Color.lerp(
          const Color(0xFFFFE5B8),
          const Color(0xFFFFF5DE),
          u,
        )!;
      } else if (progress <= 0.66) {
        lightColor = const Color(0xFFFFF3D4);
        shadowTint = const Color(0xFF838C88);
        edgeHighlight = const Color(0xFFFFF8E8);
      } else {
        final u = ((progress - 0.66) / 0.34).clamp(0.0, 1.0);
        lightColor = Color.lerp(
          const Color(0xFFFFE4A3),
          const Color(0xFFF6A55D),
          u,
        )!;
        shadowTint = const Color(0xFF7C768F);
        edgeHighlight = Color.lerp(
          const Color(0xFFFFF2D4),
          const Color(0xFFFFD5A0),
          u,
        )!;
      }

      return _PsaligrafiLightState(
        isDay: true,
        progress: progress,
        lx: lx,
        ly: ly,
        lz: lz,
        daylightFactor: solar.daylightFactor.clamp(0.45, 1.0),
        moonlightStrength: 0.0,
        lightColor: lightColor,
        shadowTint: shadowTint,
        edgeHighlightColor: edgeHighlight,
      );
    }

    // Nocturnal moonlight: derive the Moon's astronomical hour angle from
    // solar hour angle and lunar elongation (reconstructed from illumination +
    // waxing/waning so both ephemeris and synthetic MoonPhaseInfo inputs work).
    final solarHourAngleDeg = _wrapSignedDegrees(
      (time.difference(solarNoon).inMinutes / 1440.0) * 360.0,
    );
    final illum = info.moonPhase.illuminatedFraction.clamp(0.0, 1.0);
    final halfElongationDeg =
        math.acos((1.0 - 2.0 * illum).clamp(-1.0, 1.0)) * 180.0 / math.pi;
    final elongationDeg = info.moonPhase.isWaxing
        ? halfElongationDeg
        : (360.0 - halfElongationDeg) % 360.0;
    final lunarHourAngleDeg = _wrapSignedDegrees(
      solarHourAngleDeg - elongationDeg,
    );

    // Smooth fade across moonrise (-98°..-72°) and moonset (+72°..+98°) so
    // moonlight enters from the East and exits to the West without popping.
    final horizonClearanceDeg = 90.0 - lunarHourAngleDeg.abs();
    final elevationFactor = _smoothstep(-8.0, 18.0, horizonClearanceDeg);
    final phaseGlow = math.pow(illum, 0.55).toDouble();
    final moonlightStrength = (phaseGlow * elevationFactor).clamp(0.0, 1.0);

    // Smoothly blend direction and palette from calm overhead starlight toward
    // the directional lunar vector so moonrise, moonset, and thin crescents
    // never jump abruptly across a threshold.
    const starlightColor = Color(0xFF8FA4CC);
    const starlightShadowTint = Color(0xFF47536E);
    const starlightEdgeHighlight = Color(0xFFB5C7E8);

    final moonProgress = ((lunarHourAngleDeg + 95.0) / 190.0).clamp(0.0, 1.0);
    final theta = (moonProgress - 0.5) * (math.pi * 0.90);
    final moonLx = (math.sin(theta) * 0.86).clamp(-0.86, 0.86);
    final moonLy = -(0.34 + 0.54 * math.cos(theta)).clamp(0.34, 0.88);
    final moonLz = (0.36 + 0.28 * math.cos(theta)).clamp(0.32, 0.68);
    final altitudeFactor = math.cos(theta).clamp(0.0, 1.0);

    final dirBlend = _smoothstep(0.0, 0.35, moonlightStrength);
    final lx = moonLx * dirBlend;
    final ly = ui.lerpDouble(-0.78, moonLy, dirBlend)!;
    final lz = ui.lerpDouble(0.62, moonLz, dirBlend)!;

    // Soft silver-lavender at moonrise/moonset brightening to crisp pearl-silver
    // near lunar transit overhead.
    final moonLightColor = Color.lerp(
      const Color(0xFFA7BBE6),
      const Color(0xFFDCE9FF),
      altitudeFactor * (0.45 + 0.55 * phaseGlow),
    )!;
    final moonShadowTint = Color.lerp(
      const Color(0xFF4F5D7C),
      const Color(0xFF5D6D8F),
      altitudeFactor,
    )!;
    final moonEdgeHighlight = Color.lerp(
      const Color(0xFFC4D6F5),
      const Color(0xFFF0F6FF),
      altitudeFactor * (0.40 + 0.60 * phaseGlow),
    )!;

    return _PsaligrafiLightState(
      isDay: false,
      progress: ui.lerpDouble(0.5, moonProgress, dirBlend)!,
      lx: lx,
      ly: ly,
      lz: lz,
      daylightFactor: 0.0,
      moonlightStrength: moonlightStrength,
      lightColor: Color.lerp(
        starlightColor,
        moonLightColor,
        moonlightStrength,
      )!,
      shadowTint: Color.lerp(
        starlightShadowTint,
        moonShadowTint,
        moonlightStrength,
      )!,
      edgeHighlightColor: Color.lerp(
        starlightEdgeHighlight,
        moonEdgeHighlight,
        moonlightStrength,
      )!,
    );
  }
}

/// Geometry of a single hand-cut cotton cardstock layer.
final class _PaperSheetLayer {
  /// Unified `PathFillType.nonZero` silhouette (`outerShadowRect` CW +
  /// `apertureRRect` CCW + `botanicalPath` CW). Lets each sheet and its cast
  /// shadow render in a single `drawPath` call with zero `saveLayer` FBOs and
  /// zero `Path.combine` boolean overhead.
  final Path unifiedPath;

  /// Botanical silhouettes cut integrally from this sheet, extending inward
  /// from the aperture rim.
  final Path botanicalPath;

  /// The inner aperture rounded rectangle of this layer, used to clip deeper
  /// layers so hidden pixels are never shaded.
  final RRect apertureRRect;

  /// Slightly inflated aperture rounded rectangle (`+1.5px`) for AA-safe
  /// clipping of the layer immediately underneath this sheet.
  final RRect clipRRect;

  const _PaperSheetLayer({
    required this.unifiedPath,
    required this.botanicalPath,
    required this.apertureRRect,
    required this.clipRRect,
  });
}

/// Appends [rrect] in counter-clockwise winding order so combining it with a
/// clockwise enclosing rect under [PathFillType.nonZero] punches a clean hole
/// without invoking Skia's CPU `Path.combine` boolean engine.
void _addCounterClockwiseRRect(Path path, RRect rrect) {
  final l = rrect.left;
  final t = rrect.top;
  final r = rrect.right;
  final b = rrect.bottom;
  final rx = rrect.tlRadiusX.clamp(0.0, (r - l) * 0.5);
  final ry = rrect.tlRadiusY.clamp(0.0, (b - t) * 0.5);

  path.moveTo(r - rx, t);
  path.lineTo(l + rx, t);
  path.arcTo(
    Rect.fromLTRB(l, t, l + rx * 2, t + ry * 2),
    -math.pi / 2,
    -math.pi / 2,
    false,
  );
  path.lineTo(l, b - ry);
  path.arcTo(
    Rect.fromLTRB(l, b - ry * 2, l + rx * 2, b),
    math.pi,
    -math.pi / 2,
    false,
  );
  path.lineTo(r - rx, b);
  path.arcTo(
    Rect.fromLTRB(r - rx * 2, b - ry * 2, r, b),
    math.pi / 2,
    -math.pi / 2,
    false,
  );
  path.lineTo(r, t + ry);
  path.arcTo(
    Rect.fromLTRB(r - rx * 2, t, r, t + ry * 2),
    0.0,
    -math.pi / 2,
    false,
  );
  path.close();
}

/// Precomputed adaptive multi-layer shadowbox geometry.
final class _PsaligrafiGeometry {
  final Size size;
  final RRect outerRRect;
  final List<_PaperSheetLayer> sheets; // 0 outermost .. 4 innermost
  final Rect innerStageRect;
  final Rect safeTextRect;

  const _PsaligrafiGeometry({
    required this.size,
    required this.outerRRect,
    required this.sheets,
    required this.innerStageRect,
    required this.safeTextRect,
  });

  factory _PsaligrafiGeometry.build({
    required Size size,
    required PlantQuality fromQuality,
    required bool fromIsGrayDay,
    required PlantQuality toQuality,
    required bool toIsGrayDay,
    required double morphT,
  }) {
    final w = size.width;
    final h = size.height;
    final outerRadius = (math.min(w, h) * 0.11).clamp(18.0, 26.0);
    final outerRRect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(outerRadius),
    );
    // Inflate outer rect past max low-angle shadow offset so shifted cast
    // shadows never pull inside the outer aperture rim; the canvas clips
    // everything cleanly to outerRRect.
    final outerShadowRect = (Offset.zero & size).inflate(36.0);

    // Responsive physical margin & step thickness: stays crisp and uniform
    // across phone, tablet, and desktop widths without aspect distortion.
    final wideT = ((w - 380.0) / 680.0).clamp(0.0, 1.0);
    final baseMarginX = ui.lerpDouble(16.0, 26.0, wideT)!;
    final baseMarginY = ui.lerpDouble(14.5, 16.5, wideT)!;
    final stepX = ui.lerpDouble(8.5, 12.0, wideT)!;
    final stepY = ui.lerpDouble(7.6, 8.6, wideT)!;

    final apertureRects = <Rect>[];
    final apertureRRects = <RRect>[];

    for (int k = 0; k < 5; k++) {
      final insetX = baseMarginX + k * stepX;
      final insetY = baseMarginY + k * stepY;
      final rect = Rect.fromLTRB(
        insetX,
        insetY,
        math.max(insetX + 40.0, w - insetX),
        math.max(insetY + 40.0, h - insetY),
      );
      apertureRects.add(rect);

      final maxRad = math.min(rect.width, rect.height) * 0.42;
      final rad = (ui.lerpDouble(42.0, 50.0, wideT)! - k * 3.8).clamp(
        16.0,
        maxRad,
      );
      apertureRRects.add(RRect.fromRectAndRadius(rect, Radius.circular(rad)));
    }

    final innerStageRect = apertureRects.last;
    // Guaranteed unobstructed typography band in the center of the cream stage.
    final double textWidth = math.min(
      innerStageRect.width * (w < 460.0 ? 0.70 : 0.56),
      w < 460.0 ? 198.0 : 370.0,
    );
    final double textHeight = (innerStageRect.height * 0.78).clamp(76.0, 132.0);
    final safeTextRect = Rect.fromCenter(
      center: innerStageRect.center,
      width: textWidth,
      height: textHeight,
    );

    final botanicalPaths = _PsaligrafiBotanicalBuilder.buildMorphedLayers(
      size: size,
      apertures: apertureRects,
      safeTextRect: safeTextRect,
      fromQuality: fromQuality,
      fromIsGrayDay: fromIsGrayDay,
      toQuality: toQuality,
      toIsGrayDay: toIsGrayDay,
      morphT: morphT,
    );

    final sheets = List<_PaperSheetLayer>.generate(5, (k) {
      final apRRect = apertureRRects[k];
      final unified = Path()
        ..fillType = PathFillType.nonZero
        ..addRect(outerShadowRect);
      _addCounterClockwiseRRect(unified, apRRect);
      unified.addPath(botanicalPaths[k], Offset.zero);
      return _PaperSheetLayer(
        unifiedPath: unified,
        botanicalPath: botanicalPaths[k],
        apertureRRect: apRRect,
        clipRRect: apRRect.inflate(1.5),
      );
    }, growable: false);

    return _PsaligrafiGeometry(
      size: size,
      outerRRect: outerRRect,
      sheets: sheets,
      innerStageRect: innerStageRect,
      safeTextRect: safeTextRect,
    );
  }
}

/// Renders the stacked cotton-paper layers, multi-depth directional cast
/// shadows, sunlit cut-paper edges, and matte raking solar illumination.
final class _PsaligrafiPainter extends CustomPainter {
  final _PsaligrafiGeometry geometry;
  final _PsaligrafiPalette palette;
  final _PsaligrafiLightState light;
  final List<ui.FragmentShader>? layerShaders;
  final ui.FragmentShader? fromWatercolorShader;
  final ui.FragmentShader? toWatercolorShader;
  final ui.Image? fromArtworkImage;
  final ui.Image? toArtworkImage;
  final PsaligrafiArtworkLayout artworkLayout;
  final Rect fromArtworkRect;
  final Rect toArtworkRect;
  final _WatercolorPlateSpec fromArtworkSpec;
  final _WatercolorPlateSpec toArtworkSpec;
  final double morphT;
  final bool useSplitLayout;

  const _PsaligrafiPainter({
    required this.geometry,
    required this.palette,
    required this.light,
    required this.layerShaders,
    required this.fromWatercolorShader,
    required this.toWatercolorShader,
    required this.fromArtworkImage,
    required this.toArtworkImage,
    required this.artworkLayout,
    required this.fromArtworkRect,
    required this.toArtworkRect,
    required this.fromArtworkSpec,
    required this.toArtworkSpec,
    required this.morphT,
    required this.useSplitLayout,
  });

  Paint _createPaperPaint({
    required int layerIndex,
    required Color baseColor,
    required double layerDepth,
    required double seed,
    required Size size,
  }) {
    final shaders = layerShaders;
    if (shaders != null && layerIndex < shaders.length) {
      final shader = shaders[layerIndex];
      shader.setFloat(0, size.width);
      shader.setFloat(1, size.height);
      // uBaseColor
      shader.setFloat(2, baseColor.r);
      shader.setFloat(3, baseColor.g);
      shader.setFloat(4, baseColor.b);
      // uLightColor
      shader.setFloat(5, light.lightColor.r);
      shader.setFloat(6, light.lightColor.g);
      shader.setFloat(7, light.lightColor.b);
      // uShadowTint
      shader.setFloat(8, light.shadowTint.r);
      shader.setFloat(9, light.shadowTint.g);
      shader.setFloat(10, light.shadowTint.b);
      // uLightDir
      shader.setFloat(11, light.lx);
      shader.setFloat(12, light.ly);
      shader.setFloat(13, light.lz);
      // uDaylightFactor, uLayerDepth, uSeed, uMoonlightStrength
      shader.setFloat(14, light.daylightFactor);
      shader.setFloat(15, layerDepth);
      shader.setFloat(16, seed);
      shader.setFloat(17, light.moonlightStrength);

      return Paint()
        ..shader = shader
        ..isAntiAlias = true;
    }

    // Graceful non-shader fallback gradient.
    final lit = Color.lerp(baseColor, light.lightColor, 0.22)!;
    final shaded = Color.lerp(baseColor, palette.shadowBase, 0.16)!;
    return Paint()
      ..shader = ui.Gradient.linear(
        Offset(size.width * (0.5 + light.lx * 0.5), 0),
        Offset(size.width * (0.5 - light.lx * 0.5), size.height),
        [lit, baseColor, shaded],
        const [0.0, 0.55, 1.0],
      )
      ..isAntiAlias = true;
  }

  /// Casts the unified shadow of `caster` onto a deeper plane separated by [dz]
  /// layers (`dz >= 1`). Uses single-path `MaskFilter.blur` on [caster.unifiedPath]
  /// (or [caster.botanicalPath]) with zero offscreen `saveLayer` FBO allocations.
  void _drawCastShadow(
    Canvas canvas, {
    required _PaperSheetLayer caster,
    required int dz,
    required double alpha,
    required double stepPx,
    required bool botanicalsOnly,
  }) {
    if (alpha <= 0.005) return;

    // Light enters from (lx, ly), so shadows fall opposite along (-lx, -ly).
    // Low-angle morning/evening sun elongates horizontal shadows dramatically,
    // while high solar noon tucks them cleanly downward.
    final lowAngleStretch = 1.0 + (1.0 - light.ly.abs()).clamp(0.0, 0.7) * 1.18;
    final dx = -light.lx * dz * stepPx * lowAngleStretch;
    final dy = -light.ly * dz * (stepPx * 0.90);
    final blur = (1.15 + dz * 0.84).clamp(1.1, 6.2);

    final shadowPaint = Paint()
      ..color = palette.shadowBase.withValues(alpha: alpha.clamp(0.0, 1.0))
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur)
      ..isAntiAlias = true;

    canvas.save();
    canvas.translate(dx, dy);
    canvas.drawPath(
      botanicalsOnly ? caster.botanicalPath : caster.unifiedPath,
      shadowPaint,
    );
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Soft grounding drop shadow behind the whole cotton-paper shadowbox.
    canvas.drawRRect(
      geometry.outerRRect.shift(Offset(-light.lx * 4.0, 6.0)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.42)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12.0),
    );

    canvas.save();
    canvas.clipRRect(geometry.outerRRect);

    final double shadowStrength = light.isDay
        ? 1.0
        : (0.28 + 0.60 * light.moonlightStrength);
    const double stepPx = 6.2;

    // 1. Paint the luminous warm cream cotton backplate + watercolor artwork +
    //    backplate cast shadows, clipped strictly to Sheet 4's open aperture so
    //    the outer 45% covered by sheets 4..0 is never shaded or blurred.
    canvas.save();
    canvas.clipRRect(geometry.sheets[4].clipRRect);

    final backplatePaint = _createPaperPaint(
      layerIndex: 5,
      baseColor: palette.backplate,
      layerDepth: 1.0,
      seed: 6.7,
      size: size,
    );
    canvas.drawRect(geometry.sheets[4].clipRRect.outerRect, backplatePaint);

    // 1b. Stain the original hand-painted botanical watercolor illustration
    //     directly onto the cream cotton backplate so all 5 paper-cut layers
    //     and their shifting solar shadows fall physically over the painting!
    _drawWatercolorBackplateArt(canvas, size);

    // 2. Cast shadows onto the backplate:
    //    - Sheet 4 (immediate rim above backplate) casts a crisp cavity shadow.
    //    - Foreground botanical sheets (1 & 0) cast real shifting feathered
    //      botanical shadows onto the bright cream stage & watercolor plate.
    _drawCastShadow(
      canvas,
      caster: geometry.sheets[4],
      dz: 1,
      alpha: 0.38 * shadowStrength,
      stepPx: stepPx,
      botanicalsOnly: false,
    );
    _drawCastShadow(
      canvas,
      caster: geometry.sheets[1],
      dz: 4,
      alpha: 0.21 * shadowStrength,
      stepPx: stepPx * 1.08,
      botanicalsOnly: true,
    );
    _drawCastShadow(
      canvas,
      caster: geometry.sheets[0],
      dz: 5,
      alpha: 0.22 * shadowStrength,
      stepPx: stepPx * 1.10,
      botanicalsOnly: true,
    );
    canvas.restore();

    // 3. Paint sheets from deepest (k = 4) up to outermost (k = 0).
    //    Each recessed sheet k > 0 is clipped to sheet k - 1's aperture so only
    //    its visible stepped ledge and botanicals invoke the cotton shader.
    for (int k = 4; k >= 0; k--) {
      final sheet = geometry.sheets[k];
      final baseColor = palette.sheets[k];

      if (k > 0) {
        canvas.save();
        canvas.clipRRect(geometry.sheets[k - 1].clipRRect);
      }

      // 3a. Crisp 1px sunlit cut-paper thickness edge (shifted toward light):
      //     Automatically highlights sun-facing leaf rims AND sun-facing inner
      //     aperture walls while leaving leeward rims in shadow.
      final edgeColor = Color.lerp(
        baseColor,
        light.edgeHighlightColor,
        light.isDay ? 0.56 : (0.22 + 0.42 * light.moonlightStrength),
      )!;
      final edgePaint = Paint()
        ..color = edgeColor.withValues(
          alpha: light.isDay ? 0.82 : (0.24 + 0.56 * light.moonlightStrength),
        )
        ..isAntiAlias = true;
      canvas.save();
      canvas.translate(light.lx * 1.15, light.ly * 1.15);
      canvas.drawPath(sheet.unifiedPath, edgePaint);
      canvas.restore();

      // 3b. Fill unified cotton-paper sheet (frame + integral botanical cuts).
      //     Uses a constant paper-stock seed so cold-pressed cotton fiber tooth
      //     stays physically rock-solid while dye & botanical cutouts morph.
      final paperPaint = _createPaperPaint(
        layerIndex: k,
        baseColor: baseColor,
        layerDepth: k / 5.0,
        seed: 1.0 + k * 1.9,
        size: size,
      );
      canvas.drawPath(sheet.unifiedPath, paperPaint);

      // 3c. Cast crisp immediate step shadow from sheet k - 1 onto sheet k.
      if (k > 0) {
        _drawCastShadow(
          canvas,
          caster: geometry.sheets[k - 1],
          dz: 1,
          alpha: 0.48 * shadowStrength,
          stepPx: stepPx,
          botanicalsOnly: false,
        );
        canvas.restore();
      }
    }

    // 4. Subtle outer cotton-cardstock border bevel catchlight along the sunward
    //    rim of the whole card (ultra-matte paper edge, zero plastic gloss).
    final sunCornerX = (0.5 + light.lx * 0.65).clamp(0.0, 1.0);
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..shader = ui.Gradient.linear(
        Offset(size.width * sunCornerX, 0),
        Offset(size.width * (1.0 - sunCornerX), size.height),
        [
          light.edgeHighlightColor.withValues(
            alpha: light.isDay ? 0.34 : (0.10 + 0.28 * light.moonlightStrength),
          ),
          Colors.transparent,
          Colors.black.withValues(alpha: 0.22),
        ],
        const [0.0, 0.46, 1.0],
      );
    canvas.drawRRect(geometry.outerRRect.deflate(0.6), rimPaint);

    canvas.restore();
  }

  void _drawSingleWatercolorPlate(
    Canvas canvas, {
    required ui.FragmentShader shader,
    required ui.Image image,
    required Rect plateRect,
    required _WatercolorPlateSpec spec,
    required double alphaMultiplier,
  }) {
    final double baseOpacity = useSplitLayout ? 0.94 : spec.watermarkOpacity;
    final double opacity = (baseOpacity * alphaMultiplier).clamp(0.0, 1.0);
    if (opacity <= 0.005) return;
    final double textReserve = useSplitLayout ? 0.0 : 0.56;
    const Offset reserveCenter = Offset(0.5, 0.5);
    const Offset reserveRadii = Offset(0.48, 0.36);

    shader.setFloat(0, plateRect.left);
    shader.setFloat(1, plateRect.top);
    shader.setFloat(2, plateRect.width);
    shader.setFloat(3, plateRect.height);
    // uPaperColor
    shader.setFloat(4, palette.backplate.r);
    shader.setFloat(5, palette.backplate.g);
    shader.setFloat(6, palette.backplate.b);
    // uLightColor
    shader.setFloat(7, light.lightColor.r);
    shader.setFloat(8, light.lightColor.g);
    shader.setFloat(9, light.lightColor.b);
    // uDaylightFactor, uOpacity, uTextReserve
    shader.setFloat(10, light.daylightFactor);
    shader.setFloat(11, opacity);
    shader.setFloat(12, textReserve);
    // uReserveCenter, uReserveRadii, uPigmentBoost
    shader.setFloat(13, reserveCenter.dx);
    shader.setFloat(14, reserveCenter.dy);
    shader.setFloat(15, reserveRadii.dx);
    shader.setFloat(16, reserveRadii.dy);
    shader.setFloat(17, spec.pigmentBoost);
    shader.setImageSampler(0, image);

    canvas.drawRect(
      plateRect,
      Paint()
        ..shader = shader
        ..isAntiAlias = true,
    );
  }

  /// Composites the original botanical watercolor painting(s) onto the cream
  /// cotton backplate underneath all paper-cut layers and cast shadows,
  /// performing a wet-in-wet dissolve across quality transitions.
  void _drawWatercolorBackplateArt(Canvas canvas, Size size) {
    if (artworkLayout == PsaligrafiArtworkLayout.none) return;
    final fromShader = fromWatercolorShader;
    final toShader = toWatercolorShader ?? fromShader;
    if (fromShader == null) return;

    final bool hasMorph = morphT > 0.001 && morphT < 0.999;
    final double eased = hasMorph ? _morphSmoothstep(0.0, 1.0, morphT) : 0.0;
    bool drewAny = false;

    if (!hasMorph || identical(fromArtworkImage, toArtworkImage)) {
      final img = morphT >= 0.999 ? toArtworkImage : fromArtworkImage;
      if (img != null) {
        _drawSingleWatercolorPlate(
          canvas,
          shader: fromShader,
          image: img,
          plateRect: morphT >= 0.999 ? toArtworkRect : fromArtworkRect,
          spec: morphT >= 0.999 ? toArtworkSpec : fromArtworkSpec,
          alphaMultiplier: 1.0,
        );
        drewAny = true;
      }
    } else {
      if (fromArtworkImage != null && (1.0 - eased) > 0.01) {
        _drawSingleWatercolorPlate(
          canvas,
          shader: fromShader,
          image: fromArtworkImage!,
          plateRect: fromArtworkRect,
          spec: fromArtworkSpec,
          alphaMultiplier: 1.0 - eased,
        );
        drewAny = true;
      }
      if (toArtworkImage != null && toShader != null && eased > 0.01) {
        _drawSingleWatercolorPlate(
          canvas,
          shader: toShader,
          image: toArtworkImage!,
          plateRect: toArtworkRect,
          spec: toArtworkSpec,
          alphaMultiplier: eased,
        );
        drewAny = true;
      }
    }

    if (!drewAny) return;

    // When centered editorial typography sits directly over the watercolor
    // plate, bake a soft radial cotton-paper clarity cushion into the backplate
    // instead of applying live per-frame blurred Text Shadows during scrolling.
    if (!useSplitLayout) {
      final cushionColor = light.isDay
          ? palette.backplate
          : Color.lerp(
              Color.lerp(palette.backplate, const Color(0xFF8C9BB8), 0.50)!,
              light.lightColor,
              0.22 * light.moonlightStrength,
            )!;
      final center = geometry.safeTextRect.center;
      final rx = geometry.safeTextRect.width * 0.56;
      final ry = geometry.safeTextRect.height * 0.62;
      if (rx > 0 && ry > 0) {
        canvas.save();
        canvas.translate(center.dx, center.dy);
        canvas.scale(1.0, ry / rx);
        final cushionPaint = Paint()
          ..shader = ui.Gradient.radial(
            Offset.zero,
            rx,
            [
              cushionColor.withValues(alpha: 0.44),
              cushionColor.withValues(alpha: 0.22),
              cushionColor.withValues(alpha: 0.0),
            ],
            const [0.0, 0.56, 1.0],
          );
        canvas.drawCircle(Offset.zero, rx, cushionPaint);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PsaligrafiPainter oldDelegate) {
    return oldDelegate.geometry != geometry ||
        oldDelegate.palette != palette ||
        oldDelegate.light.lx != light.lx ||
        oldDelegate.light.ly != light.ly ||
        oldDelegate.light.daylightFactor != light.daylightFactor ||
        oldDelegate.light.moonlightStrength != light.moonlightStrength ||
        oldDelegate.layerShaders != layerShaders ||
        oldDelegate.fromWatercolorShader != fromWatercolorShader ||
        oldDelegate.toWatercolorShader != toWatercolorShader ||
        oldDelegate.fromArtworkImage != fromArtworkImage ||
        oldDelegate.toArtworkImage != toArtworkImage ||
        oldDelegate.artworkLayout != artworkLayout ||
        oldDelegate.fromArtworkRect != fromArtworkRect ||
        oldDelegate.toArtworkRect != toArtworkRect ||
        oldDelegate.morphT != morphT ||
        oldDelegate.useSplitLayout != useSplitLayout;
  }
}

/// High-craft procedural Danish *Psaligrafi* botanical cutout path generator.
///
/// Anchors every botanical cluster to physical margins and corners in uniform
/// pixel coordinates (never stretching leaves when viewport width grows) and
/// progressively adds side-wing foliage and mid-span overhanging vines/sprigs
/// on tablet and desktop screens while respecting [safeTextRect].
abstract final class _PsaligrafiBotanicalBuilder {
  static const List<double> _fullGrowth = <double>[1.0, 1.0, 1.0, 1.0, 1.0];

  /// Unfurls a child botanical element attached at [attachT] (`0..1`) along a
  /// parent stem that reaches full length at `growth = stemEnd`. Because
  /// `start = attachT * stemEnd` and `stemEnd + span <= 1.0`, no child can ever
  /// appear before its parent stem reaches [attachT] (zero floating paper cuts).
  static double _unfurlAfterStem(
    double growth,
    double attachT, {
    double stemEnd = 0.76,
    double span = 0.24,
  }) {
    if (growth >= 0.999) return 1.0;
    if (growth <= 0.001) return 0.0;
    final start = attachT.clamp(0.0, 1.0) * stemEnd;
    return _morphSmoothstep(start, start + span, growth);
  }

  static List<Path> buildMorphedLayers({
    required Size size,
    required List<Rect> apertures,
    required Rect safeTextRect,
    required PlantQuality fromQuality,
    required bool fromIsGrayDay,
    required PlantQuality toQuality,
    required bool toIsGrayDay,
    required double morphT,
  }) {
    final layers = List<Path>.generate(
      5,
      (_) => Path()..fillType = PathFillType.nonZero,
      growable: false,
    );

    final bool sameTheme =
        fromQuality == toQuality && fromIsGrayDay == toIsGrayDay;
    if (sameTheme || morphT <= 0.001) {
      _appendQualityLayers(
        layers,
        size: size,
        apertures: apertures,
        safeTextRect: safeTextRect,
        quality: fromQuality,
        isGrayDay: fromIsGrayDay,
        layerGrowth: _fullGrowth,
      );
      return layers;
    }
    if (morphT >= 0.999) {
      _appendQualityLayers(
        layers,
        size: size,
        apertures: apertures,
        safeTextRect: safeTextRect,
        quality: toQuality,
        isGrayDay: toIsGrayDay,
        layerGrowth: _fullGrowth,
      );
      return layers;
    }

    final growth = _computeMorphGrowth(morphT);

    _appendQualityLayers(
      layers,
      size: size,
      apertures: apertures,
      safeTextRect: safeTextRect,
      quality: fromQuality,
      isGrayDay: fromIsGrayDay,
      layerGrowth: growth.fromGrowth,
    );
    _appendQualityLayers(
      layers,
      size: size,
      apertures: apertures,
      safeTextRect: safeTextRect,
      quality: toQuality,
      isGrayDay: toIsGrayDay,
      layerGrowth: growth.toGrowth,
    );
    return layers;
  }

  static void _appendQualityLayers(
    List<Path> layers, {
    required Size size,
    required List<Rect> apertures,
    required Rect safeTextRect,
    required PlantQuality quality,
    required bool isGrayDay,
    required List<double> layerGrowth,
  }) {
    if (isGrayDay) {
      _buildRestLayers(layers, size, apertures, safeTextRect, layerGrowth);
      return;
    }

    switch (quality) {
      case PlantQuality.leaf:
        _buildLeafLayers(layers, size, apertures, safeTextRect, layerGrowth);
      case PlantQuality.root:
        _buildRootLayers(layers, size, apertures, safeTextRect, layerGrowth);
      case PlantQuality.flower:
        _buildFlowerLayers(layers, size, apertures, safeTextRect, layerGrowth);
      case PlantQuality.fruit:
        _buildFruitLayers(layers, size, apertures, safeTextRect, layerGrowth);
      case PlantQuality.none:
        _buildRestLayers(layers, size, apertures, safeTextRect, layerGrowth);
    }
  }

  // ===========================================================================
  // ELEMENT 1: LEAF / WATER — Feathery Fern Fronds, Trailing Vines & Herb Sprigs
  // ===========================================================================
  static void _buildLeafLayers(
    List<Path> layers,
    Size size,
    List<Rect> ap,
    Rect safe,
    List<double> growth,
  ) {
    final w = size.width;
    final h = size.height;
    final leftWing = safe.left;
    final rightWing = w - safe.right;
    final wingReach = math.min(leftWing, rightWing);
    final isMedium = w >= 540.0;
    final isWide = w >= 820.0;

    // --- LAYER 0 (Outermost darkest sage): Lush corner-hugging fern canopy & sweeping top vine ---
    final g0 = growth[0];
    if (g0 > 0.02) {
      final a0 = ap[0];
      _addFernFrond(
        layers[0],
        origin: Offset(a0.left - 8, a0.top + h * 0.48),
        ctrl1: Offset(a0.left + 8, a0.top + h * 0.14),
        ctrl2: Offset(a0.left + math.min(wingReach * 0.54, 72.0), a0.top - 4),
        tip: Offset(a0.left + math.min(wingReach * 0.94, 146.0), a0.top + 30),
        maxPinnaLen: isMedium ? 26.0 : 21.0,
        pairs: 16,
        stemWidth: 2.9,
        growth: g0,
      );
      _addFernFrond(
        layers[0],
        origin: Offset(a0.right + 8, a0.bottom - h * 0.08),
        ctrl1: Offset(a0.right - 8, a0.bottom - h * 0.42),
        ctrl2: Offset(
          a0.right - math.min(wingReach * 0.42, 62.0),
          a0.top + h * 0.24,
        ),
        tip: Offset(a0.right - math.min(wingReach * 0.86, 136.0), a0.top + 28),
        maxPinnaLen: isMedium ? 25.0 : 19.5,
        pairs: 16,
        stemWidth: 2.7,
        growth: g0,
      );
      _addFernFrond(
        layers[0],
        origin: Offset(a0.left + 2, a0.bottom + 6),
        ctrl1: Offset(a0.left + 44, a0.bottom + 2),
        ctrl2: Offset(
          a0.left + math.min(wingReach * 0.78, 134.0),
          a0.bottom - 10,
        ),
        tip: Offset(
          a0.left + math.min(wingReach * 1.12, 198.0),
          a0.bottom - 34,
        ),
        maxPinnaLen: isMedium ? 19.5 : 16.5,
        pairs: 15,
        stemWidth: 2.4,
        growth: g0,
      );
      _addTrailingVine(
        layers[0],
        p0: Offset(a0.left + 20, a0.top + h * 0.26),
        p1: Offset(a0.left + w * 0.16, a0.top - 4),
        p2: Offset(a0.left + w * 0.34, a0.top + 26),
        p3: Offset(a0.left + w * 0.47, a0.top + 2),
        leafCount: isWide ? 8 : (isMedium ? 6 : 4),
        leafSize: 17.5,
        stemWidth: 2.2,
        growth: g0,
      );

      if (isWide) {
        _addFernFrond(
          layers[0],
          origin: Offset(a0.left - 6, a0.bottom - 16),
          ctrl1: Offset(a0.left + 46, a0.bottom - 48),
          ctrl2: Offset(a0.left + 110, a0.bottom - 52),
          tip: Offset(math.min(safe.left - 28, a0.left + 186), a0.bottom - 88),
          maxPinnaLen: 21.0,
          pairs: 14,
          stemWidth: 2.4,
          growth: g0,
        );
        _addFernFrond(
          layers[0],
          origin: Offset(a0.right - 22, a0.top - 8),
          ctrl1: Offset(a0.right - 76, a0.top + 8),
          ctrl2: Offset(a0.right - 140, a0.top + 26),
          tip: Offset(math.max(safe.right + 28, a0.right - 216), a0.top + 64),
          maxPinnaLen: 21.5,
          pairs: 15,
          stemWidth: 2.4,
          growth: g0,
        );
        _addFernFrond(
          layers[0],
          origin: Offset(a0.right - 8, a0.bottom + 8),
          ctrl1: Offset(a0.right - 66, a0.bottom - 4),
          ctrl2: Offset(a0.right - 134, a0.bottom - 8),
          tip: Offset(
            math.max(safe.right + 32, a0.right - 208),
            a0.bottom - 34,
          ),
          maxPinnaLen: 18.0,
          pairs: 14,
          stemWidth: 2.2,
          growth: g0,
        );
      }
    }

    // --- LAYER 1 (Moss-olive): Secondary leafy branches & lush upper/lower garlands ---
    final g1 = growth[1];
    if (g1 > 0.02) {
      final a1 = ap[1];
      _addTrailingVine(
        layers[1],
        p0: Offset(a1.right + 6, a1.top + 18),
        p1: Offset(a1.right - math.min(wingReach * 0.55, 92.0), a1.top + 6),
        p2: Offset(a1.right - math.min(wingReach * 0.90, 162.0), a1.top + 34),
        p3: Offset(a1.right - math.min(wingReach * 1.18, 224.0), a1.top + 8),
        leafCount: isWide ? 8 : 6,
        leafSize: 18.0,
        stemWidth: 2.2,
        growth: g1,
      );
      _addTrailingVine(
        layers[1],
        p0: Offset(a1.left - 4, a1.bottom - 18),
        p1: Offset(a1.left + 22, a1.bottom - 72),
        p2: Offset(a1.left + 18, a1.top + 68),
        p3: Offset(a1.left + 52, a1.top + 32),
        leafCount: 7,
        leafSize: 16.5,
        stemWidth: 2.1,
        withTendrils: false,
        growth: g1,
      );
      if (isMedium) {
        _addTrailingVine(
          layers[1],
          p0: Offset(a1.right - 24, a1.bottom + 6),
          p1: Offset(w * 0.72, a1.bottom - 18),
          p2: Offset(w * 0.57, a1.bottom + 2),
          p3: Offset(w * 0.42, a1.bottom - 12),
          leafCount: isWide ? 8 : 6,
          leafSize: 16.0,
          stemWidth: 2.0,
          growth: g1,
        );
      }
    }

    // --- LAYER 2 (Warm dusty sage): Mid-depth leafy arches ---
    final g2 = growth[2];
    if (g2 > 0.02) {
      final a2 = ap[2];
      _addLeafSprig(
        layers[2],
        origin: Offset(a2.right + 4, a2.top + h * 0.18),
        tip: Offset(
          a2.right - math.min(wingReach * (isMedium ? 0.56 : 0.42), 92.0),
          a2.top + h * 0.40,
        ),
        bend: -18,
        leafPairs: isMedium ? 6 : 5,
        leafSize: isMedium ? 15.5 : 13.0,
        growth: g2,
      );
      _addLeafSprig(
        layers[2],
        origin: Offset(a2.left - 4, a2.bottom - h * 0.18),
        tip: Offset(
          a2.left + math.min(wingReach * (isMedium ? 0.58 : 0.42), 94.0),
          a2.bottom - h * 0.44,
        ),
        bend: 16,
        leafPairs: isMedium ? 6 : 5,
        leafSize: isMedium ? 15.0 : 12.5,
        growth: g2,
      );
      if (isMedium) {
        _addTrailingVine(
          layers[2],
          p0: Offset(w * 0.34, a2.top - 5),
          p1: Offset(w * 0.45, a2.top + 18),
          p2: Offset(w * 0.56, a2.top + 16),
          p3: Offset(w * 0.68, a2.top - 5),
          leafCount: isWide ? 7 : 5,
          leafSize: 13.5,
          stemWidth: 1.7,
          growth: g2,
        );
      }
    }

    // --- LAYER 3 (Pale lichen celadon): Delicate inner sprigs peeking into the light ---
    final g3 = growth[3];
    if (g3 > 0.02) {
      final a3 = ap[3];
      _addLeafSprig(
        layers[3],
        origin: Offset(a3.left + 8, a3.top - 3),
        tip: Offset(a3.left + math.min(wingReach * 0.48, 66.0), a3.top + 34),
        bend: 14,
        leafPairs: 5,
        leafSize: 12.0,
        growth: g3,
      );
      _addLeafSprig(
        layers[3],
        origin: Offset(a3.right - 8, a3.top - 3),
        tip: Offset(a3.right - math.min(wingReach * 0.48, 66.0), a3.top + 36),
        bend: -14,
        leafPairs: 5,
        leafSize: 12.0,
        growth: g3,
      );
      _addLeafSprig(
        layers[3],
        origin: Offset(a3.left - 3, a3.bottom - 18),
        tip: Offset(
          a3.left + (isMedium ? 38 : 26),
          a3.bottom - (isMedium ? 66 : 52),
        ),
        bend: -12,
        leafPairs: isMedium ? 5 : 4,
        leafSize: isMedium ? 11.5 : 9.5,
        growth: g3,
      );
      _addLeafSprig(
        layers[3],
        origin: Offset(a3.right + 3, a3.bottom - 14),
        tip: Offset(
          a3.right - (isMedium ? 40 : 26),
          a3.bottom - (isMedium ? 62 : 48),
        ),
        bend: 12,
        leafPairs: isMedium ? 5 : 4,
        leafSize: isMedium ? 11.5 : 9.5,
        growth: g3,
      );
    }

    // --- LAYER 4 (Innermost sage-parchment): Tiny delicate corner sprigs framing the cream stage ---
    final g4 = growth[4];
    if (g4 > 0.02) {
      final a4 = ap[4];
      _addLeafSprig(
        layers[4],
        origin: Offset(a4.left + 22, a4.bottom + 3),
        tip: Offset(a4.left + 60, a4.bottom - 22),
        bend: -9,
        leafPairs: 4,
        leafSize: 9.5,
        growth: g4,
      );
      _addLeafSprig(
        layers[4],
        origin: Offset(a4.right - 22, a4.bottom + 3),
        tip: Offset(a4.right - 62, a4.bottom - 20),
        bend: 9,
        leafPairs: 4,
        leafSize: 9.5,
        growth: g4,
      );
      if (isWide) {
        _addLeafSprig(
          layers[4],
          origin: Offset(safe.left - 62, a4.top - 3),
          tip: Offset(safe.left - 24, a4.top + 24),
          bend: 9,
          leafPairs: 4,
          leafSize: 9.5,
          growth: g4,
        );
        _addLeafSprig(
          layers[4],
          origin: Offset(safe.right + 62, a4.top - 3),
          tip: Offset(safe.right + 24, a4.top + 24),
          bend: -9,
          leafPairs: 4,
          leafSize: 9.5,
          growth: g4,
        );
      }
    }
  }

  // ===========================================================================
  // ELEMENT 2: ROOT / EARTH — Subterranean Dichotomous Tree Roots, Taproots & Soil Webs
  // ===========================================================================
  static void _buildRootLayers(
    List<Path> layers,
    Size size,
    List<Rect> ap,
    Rect safe,
    List<double> growth,
  ) {
    final w = size.width;
    final h = size.height;
    final wingReach = math.min(safe.left, w - safe.right);
    final isMedium = w >= 540.0;
    final isWide = w >= 820.0;

    // --- LAYER 0 (Deep roasted umber): Sculptural sweeping tree-root buttresses & floor claws ---
    final g0 = growth[0];
    if (g0 > 0.02) {
      final a0 = ap[0];
      final wingSpan = math.max(44.0, safe.left - a0.left);
      // Smoothly blend angle, reach, and wiggle with available horizontal wing
      // clearance so narrow phones and 540-600px viewports stay strictly clear
      // of safeTextRect while desktop wings splay diagonally.
      final wingT = ((wingSpan - 72.0) / 108.0).clamp(0.0, 1.0);
      final buttressAngle = ui.lerpDouble(1.24, 0.72, wingT)!;
      final buttressLen = math.min(
        ui.lerpDouble(h * 0.74, h * 0.84, wingT)!,
        wingSpan * ui.lerpDouble(1.42, 1.18, wingT)! +
            ui.lerpDouble(34.0, 64.0, wingT)!,
      );
      final buttressCurve = ui.lerpDouble(0.16, 0.34, wingT)!;
      final buttressWiggle = ui.lerpDouble(4.6, 7.0, wingT)!;
      final crownAngle = ui.lerpDouble(1.12, 0.92, wingT)!;
      final crownLen = math.min(
        ui.lerpDouble(h * 0.36, h * 0.56, wingT)!,
        wingSpan * ui.lerpDouble(0.62, 0.86, wingT)! +
            ui.lerpDouble(20.0, 34.0, wingT)!,
      );
      final crownCurve = ui.lerpDouble(-0.18, -0.44, wingT)!;

      // Upper-left grand tree-root buttress cascading down and splaying across the wing.
      _addOrganicRootBranch(
        layers[0],
        origin: Offset(a0.left - 10, a0.top + h * 0.12),
        angle: buttressAngle,
        length: buttressLen,
        baseWidth: ui.lerpDouble(9.2, 12.2, wingT)!,
        curvature: buttressCurve,
        gravityPull: ui.lerpDouble(18.0, 24.0, wingT)!,
        wiggleAmp: buttressWiggle,
        depth: 0,
        seed: 1.3,
        mirror: false,
        growth: g0,
      );
      // Upper-left secondary crown root sweeping gracefully out along the top-left curve.
      _addOrganicRootBranch(
        layers[0],
        origin: Offset(a0.left + math.min(wingSpan * 0.28, 44.0), a0.top - 10),
        angle: crownAngle,
        length: crownLen,
        baseWidth: ui.lerpDouble(6.6, 9.0, wingT)!,
        curvature: crownCurve,
        gravityPull: ui.lerpDouble(10.0, 14.0, wingT)!,
        wiggleAmp: ui.lerpDouble(3.6, 5.5, wingT)!,
        depth: 1,
        seed: 2.9,
        mirror: false,
        growth: g0,
      );
      // Lower-left muscular floor root sweeping inward along the earthen bottom rim.
      _addOrganicRootBranch(
        layers[0],
        origin: Offset(
          a0.left - 8,
          a0.bottom - ui.lerpDouble(6.0, 14.0, wingT)!,
        ),
        angle: ui.lerpDouble(0.04, -0.18, wingT)!,
        length: math.min(wingSpan * ui.lerpDouble(0.96, 1.08, wingT)!, 176.0),
        baseWidth: ui.lerpDouble(5.8, 8.0, wingT)!,
        curvature: ui.lerpDouble(0.10, 0.28, wingT)!,
        gravityPull: ui.lerpDouble(6.0, 12.0, wingT)!,
        wiggleAmp: ui.lerpDouble(3.4, 5.2, wingT)!,
        depth: 1,
        seed: 4.5,
        mirror: false,
        growth: g0,
      );

      // Upper-right grand tree-root buttress cascading down along the right wall.
      _addOrganicRootBranch(
        layers[0],
        origin: Offset(a0.right + 10, a0.top + h * 0.14),
        angle: math.pi - buttressAngle - 0.02 * wingT,
        length: buttressLen,
        baseWidth: ui.lerpDouble(9.0, 12.0, wingT)!,
        curvature: -buttressCurve,
        gravityPull: ui.lerpDouble(18.0, 24.0, wingT)!,
        wiggleAmp: buttressWiggle,
        depth: 0,
        seed: 5.7,
        mirror: true,
        growth: g0,
      );
      // Upper-right secondary crown root sweeping out from the top-right curve.
      _addOrganicRootBranch(
        layers[0],
        origin: Offset(a0.right - math.min(wingSpan * 0.28, 44.0), a0.top - 10),
        angle: math.pi - crownAngle - 0.02 * wingT,
        length: crownLen * 0.96,
        baseWidth: ui.lerpDouble(6.4, 8.8, wingT)!,
        curvature: -crownCurve,
        gravityPull: ui.lerpDouble(10.0, 14.0, wingT)!,
        wiggleAmp: ui.lerpDouble(3.6, 5.5, wingT)!,
        depth: 1,
        seed: 7.3,
        mirror: true,
        growth: g0,
      );
      // Lower-right muscular floor root sweeping inward along the earthen bottom rim.
      _addOrganicRootBranch(
        layers[0],
        origin: Offset(
          a0.right + 8,
          a0.bottom - ui.lerpDouble(6.0, 16.0, wingT)!,
        ),
        angle: math.pi + ui.lerpDouble(-0.04, 0.20, wingT)!,
        length: math.min(wingSpan * ui.lerpDouble(0.96, 1.08, wingT)!, 176.0),
        baseWidth: ui.lerpDouble(5.6, 7.8, wingT)!,
        curvature: -ui.lerpDouble(0.10, 0.28, wingT)!,
        gravityPull: ui.lerpDouble(6.0, 12.0, wingT)!,
        wiggleAmp: ui.lerpDouble(3.4, 5.2, wingT)!,
        depth: 1,
        seed: 9.2,
        mirror: true,
        growth: g0,
      );

      if (isWide) {
        // Wide-viewport mid-wing arching root claws reaching diagonally across the open wings.
        _addOrganicRootBranch(
          layers[0],
          origin: Offset(a0.left + 84.0, a0.top - 10),
          angle: 0.72,
          length: math.min(148.0, wingSpan * 0.78),
          baseWidth: 8.8,
          curvature: 0.44,
          gravityPull: 20.0,
          wiggleAmp: 6.4,
          depth: 0,
          seed: 11.4,
          mirror: false,
          growth: g0,
        );
        _addOrganicRootBranch(
          layers[0],
          origin: Offset(a0.right - 84.0, a0.top - 10),
          angle: math.pi - 0.72,
          length: math.min(148.0, wingSpan * 0.78),
          baseWidth: 8.8,
          curvature: -0.44,
          gravityPull: 20.0,
          wiggleAmp: 6.4,
          depth: 0,
          seed: 13.8,
          mirror: true,
          growth: g0,
        );
      }
    }

    // --- LAYER 1 (Terracotta earth): Sculptural gnarled taproots & creeping subsoil webs ---
    final g1 = growth[1];
    if (g1 > 0.02) {
      final a1 = ap[1];
      final wingSpan1 = math.max(32.0, safe.left - a1.left);

      // Left & right sculptural heirloom taproots woven alongside the upper-wing
      // root crowns so their tapered bodies & forked legs frame the center stage.
      if (isMedium) {
        _addGnarledTaproot(
          layers[1],
          origin: Offset(
            a1.left + math.min(wingSpan1 * 0.58, 134.0),
            a1.top - 7,
          ),
          length: isWide ? 94.0 : 84.0,
          shoulderWidth: isWide ? 13.6 : 12.6,
          bendX: -20.0,
          seed: 2.1,
          growth: g1,
        );
        _addGnarledTaproot(
          layers[1],
          origin: Offset(
            a1.right - math.min(wingSpan1 * 0.58, 134.0),
            a1.top - 7,
          ),
          length: isWide ? 88.0 : 78.0,
          shoulderWidth: isWide ? 12.8 : 11.8,
          bendX: 20.0,
          seed: 4.9,
          growth: g1,
        );
      } else {
        // Compact phone: slender gnarled taproots tucked cleanly in upper corners.
        _addGnarledTaproot(
          layers[1],
          origin: Offset(a1.left + wingSpan1 * 0.34, a1.top - 6),
          length: 48.0,
          shoulderWidth: 8.2,
          bendX: -6.0,
          seed: 2.1,
          growth: g1,
        );
        _addGnarledTaproot(
          layers[1],
          origin: Offset(a1.right - wingSpan1 * 0.34, a1.top - 6),
          length: 46.0,
          shoulderWidth: 7.8,
          bendX: 6.0,
          seed: 4.9,
          growth: g1,
        );
      }

      // Mid-side interwoven secondary root webs curving diagonally down-inward behind Layer 0.
      _addOrganicRootBranch(
        layers[1],
        origin: Offset(a1.left - 6, a1.top + h * 0.44),
        angle: isMedium ? 0.46 : 1.05,
        length: isMedium
            ? math.min(wingSpan1 * 0.86, 114.0)
            : math.min(wingSpan1 * 0.72, 54.0),
        baseWidth: isMedium ? 6.4 : 5.0,
        curvature: isMedium ? 0.36 : 0.14,
        gravityPull: isMedium ? 16.0 : 12.0,
        wiggleAmp: isMedium ? 5.8 : 3.6,
        depth: 1,
        seed: 6.4,
        mirror: false,
        growth: g1,
      );
      _addOrganicRootBranch(
        layers[1],
        origin: Offset(a1.right + 6, a1.top + h * 0.46),
        angle: math.pi - (isMedium ? 0.48 : 1.05),
        length: isMedium
            ? math.min(wingSpan1 * 0.86, 114.0)
            : math.min(wingSpan1 * 0.72, 54.0),
        baseWidth: isMedium ? 6.4 : 5.0,
        curvature: isMedium ? -0.36 : -0.14,
        gravityPull: isMedium ? 16.0 : 12.0,
        wiggleAmp: isMedium ? 5.8 : 3.6,
        depth: 1,
        seed: 8.6,
        mirror: true,
        growth: g1,
      );

      // Creeping subterranean rhizome roots lacing along the bottom shelf.
      _addOrganicRootBranch(
        layers[1],
        origin: Offset(a1.left + 26, a1.bottom + 6),
        angle: isMedium ? -0.20 : -0.05,
        length: math.min(w * (isMedium ? 0.32 : 0.24), 232.0),
        baseWidth: isMedium ? 5.6 : 4.4,
        curvature: isMedium ? 0.26 : 0.12,
        gravityPull: isMedium ? 14.0 : 8.0,
        wiggleAmp: isMedium ? 5.0 : 3.2,
        depth: 1,
        seed: 10.6,
        mirror: false,
        growth: g1,
      );
      _addOrganicRootBranch(
        layers[1],
        origin: Offset(a1.right - 26, a1.bottom + 6),
        angle: math.pi + (isMedium ? 0.20 : 0.05),
        length: math.min(w * (isMedium ? 0.32 : 0.24), 232.0),
        baseWidth: isMedium ? 5.6 : 4.4,
        curvature: isMedium ? -0.26 : -0.12,
        gravityPull: isMedium ? 14.0 : 8.0,
        wiggleAmp: isMedium ? 5.0 : 3.2,
        depth: 1,
        seed: 12.8,
        mirror: true,
        growth: g1,
      );
    }

    // --- LAYER 2 (Warm sienna clay): Creeping topsoil root runners & deep lateral webs ---
    final g2 = growth[2];
    if (g2 > 0.02) {
      final a2 = ap[2];
      if (isMedium) {
        // Two sinuous shallow topsoil root runners hugging the upper earth rim
        // from both sides with delicate trailing root hairs.
        _addTopsoilRootRunner(
          layers[2],
          p0: Offset(a2.left + 58.0, a2.top - 5.0),
          p1: Offset(w * 0.24, a2.top + 15.0),
          p2: Offset(w * 0.38, a2.top + 6.0),
          p3: Offset(w * 0.50, a2.top - 4.0),
          baseWidth: 4.2,
          hairCount: isWide ? 6 : 4,
          seed: 3.1,
          growth: g2,
        );
        _addTopsoilRootRunner(
          layers[2],
          p0: Offset(a2.right - 58.0, a2.top - 5.0),
          p1: Offset(w * 0.76, a2.top + 14.0),
          p2: Offset(w * 0.62, a2.top + 5.0),
          p3: Offset(w * 0.50, a2.top - 4.0),
          baseWidth: 4.0,
          hairCount: isWide ? 6 : 4,
          seed: 6.7,
          growth: g2,
        );
      }
      _addOrganicRootBranch(
        layers[2],
        origin: Offset(a2.left - 5, a2.bottom - h * (isMedium ? 0.34 : 0.24)),
        angle: isMedium ? 0.24 : 0.62,
        length: isMedium
            ? math.min(wingReach * 0.58, 86.0)
            : math.min(wingReach * 0.42, 42.0),
        baseWidth: isMedium ? 4.6 : 3.8,
        curvature: isMedium ? 0.36 : 0.16,
        gravityPull: isMedium ? 14.0 : 8.0,
        wiggleAmp: isMedium ? 5.0 : 3.0,
        depth: 1,
        seed: 14.2,
        mirror: false,
        growth: g2,
      );
      _addOrganicRootBranch(
        layers[2],
        origin: Offset(a2.right + 5, a2.bottom - h * (isMedium ? 0.34 : 0.24)),
        angle: math.pi - (isMedium ? 0.24 : 0.62),
        length: isMedium
            ? math.min(wingReach * 0.58, 86.0)
            : math.min(wingReach * 0.42, 42.0),
        baseWidth: isMedium ? 4.6 : 3.8,
        curvature: isMedium ? -0.36 : -0.16,
        gravityPull: isMedium ? 14.0 : 8.0,
        wiggleAmp: isMedium ? 5.0 : 3.0,
        depth: 1,
        seed: 16.7,
        mirror: true,
        growth: g2,
      );
    }

    // --- LAYER 3 (Ochre-terracotta): Delicate descending root skeins & soil filaments ---
    final g3 = growth[3];
    if (g3 > 0.02) {
      final a3 = ap[3];
      _addOrganicRootBranch(
        layers[3],
        origin: Offset(a3.left + 14, a3.top - 5),
        angle: isMedium ? 1.06 : 1.32,
        length: isMedium
            ? math.min(wingReach * 0.54, 68.0)
            : math.min(wingReach * 0.42, 40.0),
        baseWidth: isMedium ? 3.8 : 3.0,
        curvature: isMedium ? -0.26 : -0.10,
        gravityPull: isMedium ? 10.0 : 6.0,
        wiggleAmp: isMedium ? 4.4 : 2.8,
        depth: 1,
        seed: 18.3,
        mirror: false,
        growth: g3,
      );
      _addOrganicRootBranch(
        layers[3],
        origin: Offset(a3.right - 14, a3.top - 5),
        angle: math.pi - (isMedium ? 1.06 : 1.32),
        length: isMedium
            ? math.min(wingReach * 0.54, 68.0)
            : math.min(wingReach * 0.42, 40.0),
        baseWidth: isMedium ? 3.8 : 3.0,
        curvature: isMedium ? 0.26 : 0.10,
        gravityPull: isMedium ? 10.0 : 6.0,
        wiggleAmp: isMedium ? 4.4 : 2.8,
        depth: 1,
        seed: 20.5,
        mirror: true,
        growth: g3,
      );
      _addRootHairTuft(
        layers[3],
        Offset(a3.left + 14, a3.bottom + 3),
        -math.pi * (isMedium ? 0.24 : 0.12),
        isMedium ? 44.0 : 28.0,
        growth: g3,
      );
      _addRootHairTuft(
        layers[3],
        Offset(a3.right - 14, a3.bottom + 3),
        -math.pi * (isMedium ? 0.76 : 0.88),
        isMedium ? 44.0 : 28.0,
        growth: g3,
      );
    }

    // --- LAYER 4 (Innermost sandy parchment): Ultra-fine mycorrhizal root threads ---
    final g4 = growth[4];
    if (g4 > 0.02) {
      final a4 = ap[4];
      _addRootHairTuft(
        layers[4],
        Offset(a4.left + 18, a4.top - 3),
        math.pi * (isMedium ? 0.34 : 0.44),
        isMedium ? 30.0 : 20.0,
        growth: g4,
      );
      _addRootHairTuft(
        layers[4],
        Offset(a4.right - 18, a4.top - 3),
        math.pi * (isMedium ? 0.66 : 0.56),
        isMedium ? 30.0 : 20.0,
        growth: g4,
      );
      _addRootHairTuft(
        layers[4],
        Offset(a4.left + 26, a4.bottom + 3),
        -math.pi * (isMedium ? 0.28 : 0.10),
        isMedium ? 28.0 : 18.0,
        growth: g4,
      );
      _addRootHairTuft(
        layers[4],
        Offset(a4.right - 26, a4.bottom + 3),
        -math.pi * (isMedium ? 0.72 : 0.90),
        isMedium ? 28.0 : 18.0,
        growth: g4,
      );
    }
  }

  // ===========================================================================
  // ELEMENT 3: FLOWER / AIR — Wild Meadow Blossoms, Leafy Stalks & Calyx Buds
  // ===========================================================================
  static void _buildFlowerLayers(
    List<Path> layers,
    Size size,
    List<Rect> ap,
    Rect safe,
    List<double> growth,
  ) {
    final w = size.width;
    final h = size.height;
    final wingReach = math.min(safe.left, w - safe.right);
    final isMedium = w >= 540.0;
    final isWide = w >= 820.0;

    // --- LAYER 0 (Twilight heather-slate): Lush meadow blossom bouquets on leafy stalks ---
    final g0 = growth[0];
    if (g0 > 0.02) {
      final a0 = ap[0];
      final leftBlossom = Offset(
        a0.left + math.min(wingReach * 0.54, 72.0),
        a0.top + h * 0.28,
      );
      _addLeafyFlowerStalk(
        layers[0],
        origin: Offset(a0.left - 4, a0.bottom + 4),
        ctrl1: Offset(a0.left + 10, a0.bottom - h * 0.34),
        ctrl2: Offset(leftBlossom.dx - 16, leftBlossom.dy + 34),
        tip: leftBlossom,
        stemWidth: 3.1,
        leafSize: 18.0,
        growth: g0,
      );
      _addMeadowBlossom(
        layers[0],
        center: leftBlossom,
        radius: isMedium ? 31.0 : 25.0,
        petals: 8,
        rotation: -0.22,
        growth: g0,
      );

      final leftBud = Offset(
        a0.left + math.min(wingReach * 0.94, 134.0),
        a0.top + 24,
      );
      _addLeafyFlowerStalk(
        layers[0],
        origin: Offset(a0.left + 8, a0.top + h * 0.54),
        ctrl1: Offset(a0.left + 32, a0.top + h * 0.22),
        ctrl2: Offset(leftBud.dx - 28, leftBud.dy - 8),
        tip: leftBud,
        stemWidth: 2.3,
        leafSize: 14.0,
        growth: g0,
      );
      _addFlowerBud(layers[0], leftBud, angle: 0.40, size: 17.0, growth: g0);

      final rightBlossom = Offset(
        a0.right - math.min(wingReach * 0.52, 70.0),
        a0.bottom - h * 0.30,
      );
      _addLeafyFlowerStalk(
        layers[0],
        origin: Offset(a0.right + 4, a0.bottom + 6),
        ctrl1: Offset(a0.right - 8, a0.bottom - h * 0.14),
        ctrl2: Offset(rightBlossom.dx + 18, rightBlossom.dy + 22),
        tip: rightBlossom,
        stemWidth: 3.1,
        leafSize: 18.0,
        growth: g0,
      );
      _addMeadowBlossom(
        layers[0],
        center: rightBlossom,
        radius: isMedium ? 30.0 : 24.0,
        petals: 7,
        rotation: 0.35,
        growth: g0,
      );

      _addMeadowGrassCluster(
        layers[0],
        origin: Offset(a0.left + 6, a0.bottom + 6),
        reachX: math.min(wingReach * 0.92, 130.0),
        reachY: h * 0.50,
        direction: 1.0,
        growth: g0,
      );
      _addMeadowGrassCluster(
        layers[0],
        origin: Offset(a0.right - 6, a0.bottom + 6),
        reachX: math.min(wingReach * 0.92, 130.0),
        reachY: h * 0.48,
        direction: -1.0,
        growth: g0,
      );

      if (isWide) {
        final wingLeftFlower = Offset(
          math.min(safe.left - 56, a0.left + 178),
          a0.bottom - 52,
        );
        _addLeafyFlowerStalk(
          layers[0],
          origin: Offset(a0.left + 106, a0.bottom + 8),
          ctrl1: Offset(a0.left + 124, a0.bottom - 20),
          ctrl2: Offset(wingLeftFlower.dx - 18, wingLeftFlower.dy + 20),
          tip: wingLeftFlower,
          stemWidth: 2.6,
          leafSize: 16.0,
          growth: g0,
        );
        _addMeadowBlossom(
          layers[0],
          center: wingLeftFlower,
          radius: 24.0,
          petals: 7,
          rotation: 0.18,
          growth: g0,
        );

        final wingRightFlower = Offset(
          math.max(safe.right + 56, a0.right - 178),
          a0.top + 52,
        );
        _addLeafyFlowerStalk(
          layers[0],
          origin: Offset(a0.right - 104, a0.top - 8),
          ctrl1: Offset(a0.right - 128, a0.top + 20),
          ctrl2: Offset(wingRightFlower.dx + 16, wingRightFlower.dy - 16),
          tip: wingRightFlower,
          stemWidth: 2.6,
          leafSize: 16.0,
          growth: g0,
        );
        _addMeadowBlossom(
          layers[0],
          center: wingRightFlower,
          radius: 24.0,
          petals: 8,
          rotation: -0.30,
          growth: g0,
        );
      }
    }

    // --- LAYER 1 (Muted botanical plum): Upper-right & lower-left companion blossoms ---
    final g1 = growth[1];
    if (g1 > 0.02) {
      final a1 = ap[1];
      final topRightFlower = Offset(
        a1.right - math.min(wingReach * 0.62, 82.0),
        a1.top + 32,
      );
      _addLeafyFlowerStalk(
        layers[1],
        origin: Offset(a1.right + 6, a1.top + 48),
        ctrl1: Offset(a1.right - 18, a1.top + 22),
        ctrl2: Offset(topRightFlower.dx + 22, topRightFlower.dy - 4),
        tip: topRightFlower,
        stemWidth: 2.5,
        leafSize: 15.0,
        growth: g1,
      );
      _addMeadowBlossom(
        layers[1],
        center: topRightFlower,
        radius: 23.0,
        petals: 7,
        rotation: 0.15,
        growth: g1,
      );

      final lowLeftFlower = Offset(
        a1.left + math.min(wingReach * 0.72, 98.0),
        a1.bottom - 28,
      );
      _addLeafyFlowerStalk(
        layers[1],
        origin: Offset(a1.left + 16, a1.bottom + 6),
        ctrl1: Offset(a1.left + 44, a1.bottom - 6),
        ctrl2: Offset(lowLeftFlower.dx - 18, lowLeftFlower.dy + 12),
        tip: lowLeftFlower,
        stemWidth: 2.4,
        leafSize: 14.5,
        growth: g1,
      );
      _addMeadowBlossom(
        layers[1],
        center: lowLeftFlower,
        radius: 20.0,
        petals: 6,
        rotation: -0.4,
        growth: g1,
      );

      if (isMedium) {
        _addFlowerGarland(
          layers[1],
          start: Offset(w * 0.24, a1.top - 4),
          end: Offset(w * 0.45, a1.top + 8),
          sag: 16.0,
          budCount: isWide ? 4 : 3,
          growth: g1,
        );
        _addFlowerGarland(
          layers[1],
          start: Offset(w * 0.55, a1.bottom + 4),
          end: Offset(w * 0.78, a1.bottom - 6),
          sag: -16.0,
          budCount: isWide ? 4 : 3,
          growth: g1,
        );
      }
    }

    // --- LAYER 2 (Dusty lavender): Airy mid-depth blossoms & leafy sprigs ---
    final g2 = growth[2];
    if (g2 > 0.02) {
      final a2 = ap[2];
      final midLeftBud = Offset(
        a2.left + math.min(wingReach * 0.48, 64.0),
        a2.center.dy,
      );
      _addLeafyFlowerStalk(
        layers[2],
        origin: Offset(a2.left - 4, a2.bottom - 24),
        ctrl1: Offset(a2.left + 16, a2.center.dy + 28),
        ctrl2: Offset(midLeftBud.dx - 10, midLeftBud.dy + 14),
        tip: midLeftBud,
        stemWidth: 2.0,
        leafSize: 12.0,
        growth: g2,
      );
      _addFlowerBud(
        layers[2],
        midLeftBud,
        angle: -0.78,
        size: 15.0,
        growth: g2,
      );

      final midRightBud = Offset(
        a2.right - math.min(wingReach * 0.48, 64.0),
        a2.center.dy - 8,
      );
      _addLeafyFlowerStalk(
        layers[2],
        origin: Offset(a2.right + 4, a2.top + 28),
        ctrl1: Offset(a2.right - 14, a2.center.dy - 26),
        ctrl2: Offset(midRightBud.dx + 12, midRightBud.dy - 10),
        tip: midRightBud,
        stemWidth: 2.0,
        leafSize: 12.0,
        growth: g2,
      );
      _addFlowerBud(
        layers[2],
        midRightBud,
        angle: math.pi + 0.65,
        size: 15.0,
        growth: g2,
      );
    }

    // --- LAYER 3 & 4 (Soft wisteria & lilac-vellum): Tiny inner chamomile florets ---
    final g3 = growth[3];
    if (g3 > 0.02) {
      final a3 = ap[3];
      _addTinyFloretStem(
        layers[3],
        Offset(a3.left + 12, a3.top - 3),
        Offset(a3.left + 42, a3.top + 28),
        growth: g3,
      );
      _addTinyFloretStem(
        layers[3],
        Offset(a3.right - 12, a3.top - 3),
        Offset(a3.right - 42, a3.top + 28),
        growth: g3,
      );
      _addTinyFloretStem(
        layers[3],
        Offset(a3.left + 18, a3.bottom + 3),
        Offset(a3.left + 48, a3.bottom - 26),
        growth: g3,
      );
      _addTinyFloretStem(
        layers[3],
        Offset(a3.right - 18, a3.bottom + 3),
        Offset(a3.right - 48, a3.bottom - 26),
        growth: g3,
      );
    }

    final g4 = growth[4];
    if (g4 > 0.02) {
      final a4 = ap[4];
      _addLeafSprig(
        layers[4],
        origin: Offset(a4.left - 3, a4.top + 28),
        tip: Offset(a4.left + 28, a4.top + 48),
        bend: -6,
        leafPairs: 3,
        leafSize: 8.5,
        growth: g4,
      );
      _addLeafSprig(
        layers[4],
        origin: Offset(a4.right + 3, a4.bottom - 28),
        tip: Offset(a4.right - 28, a4.bottom - 48),
        bend: 6,
        leafPairs: 3,
        leafSize: 8.5,
        growth: g4,
      );
    }
  }

  // ===========================================================================
  // ELEMENT 4: FRUIT / FIRE — Fruiting Orchard Boughs, Hanging Figs/Berries & Tendrils
  // ===========================================================================
  static void _buildFruitLayers(
    List<Path> layers,
    Size size,
    List<Rect> ap,
    Rect safe,
    List<double> growth,
  ) {
    final w = size.width;
    final h = size.height;
    final wingReach = math.min(safe.left, w - safe.right);
    final isMedium = w >= 540.0;
    final isWide = w >= 820.0;

    // --- LAYER 0 (Roasted fig-umber): Arching orchard boughs laden with hanging fruits ---
    final g0 = growth[0];
    if (g0 > 0.02) {
      final a0 = ap[0];
      _addOrchardBough(
        layers[0],
        p0: Offset(a0.left - 8, a0.top + h * 0.34),
        p1: Offset(a0.left + 24, a0.top + 10),
        p2: Offset(a0.left + math.min(wingReach * 0.72, 96.0), a0.top + 2),
        p3: Offset(a0.left + math.min(wingReach * 1.05, 156.0), a0.top + 30),
        fruitCount: isMedium ? 4 : 3,
        leafScale: isMedium ? 1.15 : 0.94,
        hangDown: true,
        growth: g0,
      );
      _addOrchardBough(
        layers[0],
        p0: Offset(a0.right + 8, a0.top + h * 0.42),
        p1: Offset(a0.right - 20, a0.top + 16),
        p2: Offset(a0.right - math.min(wingReach * 0.66, 88.0), a0.top + 8),
        p3: Offset(a0.right - math.min(wingReach * 1.02, 148.0), a0.top + 36),
        fruitCount: isMedium ? 4 : 3,
        leafScale: isMedium ? 1.12 : 0.92,
        hangDown: true,
        growth: g0,
      );
      _addOrchardBough(
        layers[0],
        p0: Offset(a0.left - 4, a0.bottom + 6),
        p1: Offset(a0.left + 38, a0.bottom - 14),
        p2: Offset(a0.left + math.min(wingReach * 0.78, 114.0), a0.bottom - 10),
        p3: Offset(a0.left + math.min(wingReach * 1.12, 174.0), a0.bottom - 30),
        fruitCount: 3,
        leafScale: 0.95,
        hangDown: false,
        growth: g0,
      );

      if (isWide) {
        _addOrchardBough(
          layers[0],
          p0: Offset(a0.left + 124, a0.top - 8),
          p1: Offset(a0.left + 162, a0.top + 18),
          p2: Offset(a0.left + 204, a0.top + 14),
          p3: Offset(math.min(safe.left - 24, a0.left + 258), a0.top + 38),
          fruitCount: 3,
          leafScale: 0.98,
          hangDown: true,
          growth: g0,
        );
        _addOrchardBough(
          layers[0],
          p0: Offset(a0.right - 16, a0.bottom + 8),
          p1: Offset(a0.right - 72, a0.bottom - 16),
          p2: Offset(a0.right - 142, a0.bottom - 12),
          p3: Offset(math.max(safe.right + 28, a0.right - 220), a0.bottom - 38),
          fruitCount: 3,
          leafScale: 0.98,
          hangDown: false,
          growth: g0,
        );
      }
    }

    // --- LAYER 1 (Spiced amber-sienna): Hanging berry racemes & mid-span grape garland ---
    final g1 = growth[1];
    if (g1 > 0.02) {
      final a1 = ap[1];
      final rightRacemeAnchor = Offset(
        a1.right - math.min(wingReach * 0.36, 48.0),
        a1.top + h * 0.40,
      );
      final rightStemG = g1 >= 0.999 ? 1.0 : (g1 / 0.42).clamp(0.0, 1.0);
      _addTaperedCurve(
        layers[1],
        Offset(a1.right + 4, a1.top + h * 0.30),
        Offset(a1.right - 14, a1.top + h * 0.32),
        Offset(rightRacemeAnchor.dx + 8, rightRacemeAnchor.dy - 10),
        rightRacemeAnchor,
        2.0,
        1.5,
        steps: 8,
        maxT: rightStemG,
      );
      final rightRacemeG = _morphSmoothstep(0.38, 1.0, g1);
      if (rightRacemeG > 0.02) {
        _addBerryCluster(
          layers[1],
          anchor: rightRacemeAnchor,
          dropLen: 46.0,
          berryCount: 7,
          radius: 5.5,
          growth: rightRacemeG,
        );
      }

      final leftRacemeAnchor = Offset(a1.left + 24, a1.top + h * 0.42);
      _addTaperedCurve(
        layers[1],
        Offset(a1.left - 4, a1.top + h * 0.34),
        Offset(a1.left + 8, a1.top + h * 0.36),
        Offset(leftRacemeAnchor.dx - 4, leftRacemeAnchor.dy - 8),
        leftRacemeAnchor,
        2.0,
        1.5,
        steps: 8,
        maxT: rightStemG,
      );
      if (rightRacemeG > 0.02) {
        _addBerryCluster(
          layers[1],
          anchor: leftRacemeAnchor,
          dropLen: 42.0,
          berryCount: 6,
          radius: 5.0,
          growth: rightRacemeG,
        );
      }
      if (isMedium) {
        _addTrailingVine(
          layers[1],
          p0: Offset(w * 0.30, a1.top - 5),
          p1: Offset(w * 0.44, a1.top + 16),
          p2: Offset(w * 0.56, a1.top + 14),
          p3: Offset(w * 0.70, a1.top - 5),
          leafCount: isWide ? 7 : 5,
          leafSize: 15.0,
          stemWidth: 2.0,
          growth: g1,
        );
        _addBerryCluster(
          layers[1],
          anchor: Offset(w * 0.36, a1.top - 2),
          dropLen: 32.0,
          berryCount: 5,
          radius: 4.3,
          growth: g1,
        );
        _addBerryCluster(
          layers[1],
          anchor: Offset(w * 0.64, a1.top - 2),
          dropLen: 32.0,
          berryCount: 5,
          radius: 4.3,
          growth: g1,
        );
      }
    }

    // --- LAYER 2 (Harvest ochre): Mid-depth broad leaves & tendrils ---
    final g2 = growth[2];
    if (g2 > 0.02) {
      final a2 = ap[2];
      _addLeafSprig(
        layers[2],
        origin: Offset(a2.right + 4, a2.bottom - 28),
        tip: Offset(
          a2.right - math.min(wingReach * 0.54, 78.0),
          a2.bottom - 62,
        ),
        bend: 14,
        leafPairs: 4,
        leafSize: 14.0,
        growth: g2,
      );
      _addSpiralTendril(
        layers[2],
        origin: Offset(a2.left + 30, a2.bottom - 12),
        direction: -0.9,
        size: 22.0,
        growth: g2,
      );
      _addSpiralTendril(
        layers[2],
        origin: Offset(a2.right - 36, a2.top + 14),
        direction: 2.3,
        size: 22.0,
        growth: g2,
      );
    }

    // --- LAYER 3 & 4 (Honey-straw & apricot-parchment): Delicate inner twigs & small berries ---
    final g3 = growth[3];
    if (g3 > 0.02) {
      final a3 = ap[3];
      _addLeafSprig(
        layers[3],
        origin: Offset(a3.left + 12, a3.top - 3),
        tip: Offset(a3.left + 48, a3.top + 30),
        bend: 10,
        leafPairs: 4,
        leafSize: 11.0,
        growth: g3,
      );
      _addLeafSprig(
        layers[3],
        origin: Offset(a3.right - 12, a3.bottom + 3),
        tip: Offset(a3.right - 48, a3.bottom - 28),
        bend: -10,
        leafPairs: 4,
        leafSize: 11.0,
        growth: g3,
      );
    }

    final g4 = growth[4];
    if (g4 > 0.02) {
      final a4 = ap[4];
      _addBerryCluster(
        layers[4],
        anchor: Offset(a4.left + 34, a4.top - 2),
        dropLen: 22.0,
        berryCount: 4,
        radius: 3.6,
        growth: g4,
      );
      _addBerryCluster(
        layers[4],
        anchor: Offset(a4.right - 34, a4.top - 2),
        dropLen: 22.0,
        berryCount: 4,
        radius: 3.6,
        growth: g4,
      );
    }
  }

  // ===========================================================================
  // GRAY DAY / REST — Sparse Contemplative Dormant Winter Twigs & Seed Pods
  // ===========================================================================
  static void _buildRestLayers(
    List<Path> layers,
    Size size,
    List<Rect> ap,
    Rect safe,
    List<double> growth,
  ) {
    final w = size.width;
    final h = size.height;
    final wingReach = math.min(safe.left, w - safe.right);

    final g0 = growth[0];
    if (g0 > 0.02) {
      final a0 = ap[0];
      _addWinterTwig(
        layers[0],
        origin: Offset(a0.left - 6, a0.top + h * 0.32),
        tip: Offset(a0.left + math.min(wingReach * 0.86, 118.0), a0.top + 26),
        bend: -18,
        growth: g0,
      );
      _addWinterTwig(
        layers[0],
        origin: Offset(a0.right + 6, a0.bottom - h * 0.24),
        tip: Offset(
          a0.right - math.min(wingReach * 0.82, 112.0),
          a0.bottom - h * 0.52,
        ),
        bend: 16,
        growth: g0,
      );
    }

    final g1 = growth[1];
    if (g1 > 0.02) {
      final a1 = ap[1];
      _addWinterTwig(
        layers[1],
        origin: Offset(a1.left + 12, a1.bottom + 5),
        tip: Offset(a1.left + math.min(wingReach * 0.72, 96.0), a1.bottom - 38),
        bend: -12,
        growth: g1,
      );
      _addWinterTwig(
        layers[1],
        origin: Offset(a1.right - 16, a1.top - 5),
        tip: Offset(a1.right - math.min(wingReach * 0.72, 96.0), a1.top + 38),
        bend: 12,
        growth: g1,
      );
    }

    final g2 = growth[2];
    if (g2 > 0.02) {
      final a2 = ap[2];
      _addWinterTwig(
        layers[2],
        origin: Offset(a2.right + 4, a2.top + h * 0.36),
        tip: Offset(a2.right - 46, a2.top + h * 0.50),
        bend: -8,
        growth: g2,
      );
    }
  }

  // ===========================================================================
  // LOW-LEVEL CLOCKWISE BOTANICAL GEOMETRY PRIMITIVES
  // All primitives emit clockwise contours so PathFillType.nonZero always unions
  // cleanly with zero overlap holes.
  // ===========================================================================

  static Offset _cubicPoint(
    Offset p0,
    Offset p1,
    Offset p2,
    Offset p3,
    double t,
  ) {
    final u = 1.0 - t;
    final uu = u * u;
    final tt = t * t;
    return Offset(
      uu * u * p0.dx + 3 * uu * t * p1.dx + 3 * u * tt * p2.dx + tt * t * p3.dx,
      uu * u * p0.dy + 3 * uu * t * p1.dy + 3 * u * tt * p2.dy + tt * t * p3.dy,
    );
  }

  static Offset _cubicTangent(
    Offset p0,
    Offset p1,
    Offset p2,
    Offset p3,
    double t,
  ) {
    final u = 1.0 - t;
    final dx =
        3 * u * u * (p1.dx - p0.dx) +
        6 * u * t * (p2.dx - p1.dx) +
        3 * t * t * (p3.dx - p2.dx);
    final dy =
        3 * u * u * (p1.dy - p0.dy) +
        6 * u * t * (p2.dy - p1.dy) +
        3 * t * t * (p3.dy - p2.dy);
    final len = math.sqrt(dx * dx + dy * dy);
    if (len < 1e-4) return const Offset(1.0, 0.0);
    return Offset(dx / len, dy / len);
  }

  /// Adds a smooth clockwise tapered ribbon along a cubic Bézier curve up to [maxT].
  static void _addTaperedCurve(
    Path path,
    Offset p0,
    Offset p1,
    Offset p2,
    Offset p3,
    double startWidth,
    double endWidth, {
    int steps = 16,
    double maxT = 1.0,
  }) {
    final clampedMax = maxT.clamp(0.0, 1.0);
    if (clampedMax <= 0.01) return;

    final topSide = <Offset>[];
    final bottomSide = <Offset>[];
    final widthScale = 0.45 + 0.55 * clampedMax;

    for (int i = 0; i <= steps; i++) {
      final u = i / steps;
      final t = u * clampedMax;
      final pt = _cubicPoint(p0, p1, p2, p3, t);
      final tan = _cubicTangent(p0, p1, p2, p3, t);
      final halfW = ui.lerpDouble(startWidth, endWidth, u)! * 0.5 * widthScale;
      // Top normal (tan.dy, -tan.dx), bottom normal (-tan.dy, tan.dx) -> clockwise!
      topSide.add(Offset(pt.dx + tan.dy * halfW, pt.dy - tan.dx * halfW));
      bottomSide.add(Offset(pt.dx - tan.dy * halfW, pt.dy + tan.dx * halfW));
    }

    path.moveTo(topSide.first.dx, topSide.first.dy);
    for (int i = 1; i < topSide.length; i++) {
      path.lineTo(topSide[i].dx, topSide[i].dy);
    }
    for (int i = bottomSide.length - 1; i >= 0; i--) {
      path.lineTo(bottomSide[i].dx, bottomSide[i].dy);
    }
    path.close();
  }

  /// Adds an asymmetric, gently curved clockwise botanical leaf / fern pinna.
  static void _addLeafBlade(
    Path path, {
    required Offset base,
    required double angle,
    required double length,
    required double width,
    double bend = 0.18,
  }) {
    if (length <= 0.3 || width <= 0.2) return;
    final cosA = math.cos(angle);
    final sinA = math.sin(angle);

    Offset toWorld(double lx, double ly) {
      return Offset(
        base.dx + lx * cosA - ly * sinA,
        base.dy + lx * sinA + ly * cosA,
      );
    }

    final tip = toWorld(length, length * bend);
    // Upper edge (negative local y -> clockwise when moving base -> tip).
    final c1Top = toWorld(length * 0.28, -width * 0.62 + length * bend * 0.18);
    final c2Top = toWorld(length * 0.72, -width * 0.42 + length * bend * 0.68);
    // Lower edge (positive local y -> returning tip -> base keeps clockwise winding).
    final c2Bot = toWorld(length * 0.68, width * 0.46 + length * bend * 0.65);
    final c1Bot = toWorld(length * 0.24, width * 0.58 + length * bend * 0.14);

    path.moveTo(base.dx, base.dy);
    path.cubicTo(c1Top.dx, c1Top.dy, c2Top.dx, c2Top.dy, tip.dx, tip.dy);
    path.cubicTo(c2Bot.dx, c2Bot.dy, c1Bot.dx, c1Bot.dy, base.dx, base.dy);
    path.close();
  }

  /// Adds a full-anatomy arching fern frond with tapering rachis and staggered
  /// alternating pinnae that progressively unfurl with [growth].
  static void _addFernFrond(
    Path path, {
    required Offset origin,
    required Offset ctrl1,
    required Offset ctrl2,
    required Offset tip,
    required double maxPinnaLen,
    int pairs = 15,
    double stemWidth = 2.5,
    double sweep = 0.42,
    double growth = 1.0,
  }) {
    if (growth <= 0.02) return;
    final stemG = growth >= 0.999 ? 1.0 : (growth / 0.76).clamp(0.0, 1.0);
    _addTaperedCurve(
      path,
      origin,
      ctrl1,
      ctrl2,
      tip,
      stemWidth,
      0.75,
      steps: 20,
      maxT: stemG,
    );

    for (int i = 0; i < pairs; i++) {
      final t = 0.08 + (i / (pairs - 1)) * 0.85;
      final gL = _unfurlAfterStem(growth, t);
      if (gL > 0.02) {
        final env = math
            .pow(math.sin(math.pi * math.pow(t, 0.70)), 0.82)
            .toDouble();
        final pinnaLen = maxPinnaLen * (0.30 + 0.76 * env);
        final pinnaW = (pinnaLen * 0.36).clamp(2.8, 8.2);

        final ptL = _cubicPoint(origin, ctrl1, ctrl2, tip, t);
        final tanL = _cubicTangent(origin, ctrl1, ctrl2, tip, t);
        final angL =
            math.atan2(tanL.dy, tanL.dx) -
            (math.pi * 0.44 - sweep * t) +
            (1.0 - gL) * 0.34;
        _addLeafBlade(
          path,
          base: ptL,
          angle: angL,
          length: pinnaLen * gL,
          width: pinnaW * (0.45 + 0.55 * gL),
          bend: 0.16,
        );
      }

      final tR = (t + 0.022).clamp(0.08, 0.95);
      final gR = _unfurlAfterStem(growth, tR);
      if (gR > 0.02) {
        final envR = math
            .pow(math.sin(math.pi * math.pow(tR, 0.70)), 0.82)
            .toDouble();
        final pinnaLenR = maxPinnaLen * (0.30 + 0.76 * envR);
        final pinnaWR = (pinnaLenR * 0.36).clamp(2.8, 8.2);
        final ptR = _cubicPoint(origin, ctrl1, ctrl2, tip, tR);
        final tanR = _cubicTangent(origin, ctrl1, ctrl2, tip, tR);
        final angR =
            math.atan2(tanR.dy, tanR.dx) +
            (math.pi * 0.44 - sweep * tR) -
            (1.0 - gR) * 0.34;
        _addLeafBlade(
          path,
          base: ptR,
          angle: angR,
          length: pinnaLenR * gR,
          width: pinnaWR * (0.45 + 0.55 * gR),
          bend: -0.16,
        );
      }
    }

    final gTip = _unfurlAfterStem(growth, 0.98);
    if (gTip > 0.02) {
      final tipTan = _cubicTangent(origin, ctrl1, ctrl2, tip, 0.98);
      _addLeafBlade(
        path,
        base: tip,
        angle: math.atan2(tipTan.dy, tipTan.dx),
        length: maxPinnaLen * 0.34 * gTip,
        width: 2.8 * (0.5 + 0.5 * gTip),
        bend: 0.06,
      );
    }
  }

  /// Adds an arching trailing vine with alternating petioled teardrop leaves
  /// and optional curling spiral tendrils.
  static void _addTrailingVine(
    Path path, {
    required Offset p0,
    required Offset p1,
    required Offset p2,
    required Offset p3,
    required int leafCount,
    required double leafSize,
    double stemWidth = 2.0,
    bool withTendrils = true,
    double growth = 1.0,
  }) {
    if (growth <= 0.02) return;
    final stemG = growth >= 0.999 ? 1.0 : (growth / 0.76).clamp(0.0, 1.0);
    _addTaperedCurve(
      path,
      p0,
      p1,
      p2,
      p3,
      stemWidth,
      0.9,
      steps: 18,
      maxT: stemG,
    );

    for (int i = 0; i < leafCount; i++) {
      final t = 0.12 + (i / math.max(1, leafCount - 1)) * 0.78;
      final g = _unfurlAfterStem(growth, t);
      if (g <= 0.02) continue;

      final pt = _cubicPoint(p0, p1, p2, p3, t);
      final tan = _cubicTangent(p0, p1, p2, p3, t);
      final side = i.isEven ? 1.0 : -1.0;
      final stemAngle = math.atan2(tan.dy, tan.dx);
      final leafAngle = stemAngle + side * (0.68 + (i % 3) * 0.10);
      final scale = (0.76 + 0.32 * math.sin(math.pi * t)) * g;

      final petioleTip = Offset(
        pt.dx + math.cos(leafAngle) * (leafSize * 0.24 * g),
        pt.dy + math.sin(leafAngle) * (leafSize * 0.24 * g),
      );
      _addTaperedCurve(
        path,
        pt,
        pt,
        petioleTip,
        petioleTip,
        1.3,
        0.9,
        steps: 3,
      );

      _addLeafBlade(
        path,
        base: petioleTip,
        angle: leafAngle,
        length: leafSize * scale,
        width: leafSize * 0.58 * scale,
        bend: side * 0.14,
      );

      if (withTendrils && i == leafCount ~/ 2) {
        final gTendril = _unfurlAfterStem(growth, t);
        if (gTendril > 0.02) {
          _addSpiralTendril(
            path,
            origin: pt,
            direction: stemAngle - side * 1.15,
            size: leafSize * 1.25,
            growth: gTendril,
          );
        }
      }
    }
  }

  /// Adds a delicate arching herb sprig with opposite/alternating leaflets.
  static void _addLeafSprig(
    Path path, {
    required Offset origin,
    required Offset tip,
    required double bend,
    required int leafPairs,
    required double leafSize,
    double growth = 1.0,
  }) {
    if (growth <= 0.02) return;
    final mid = Offset.lerp(origin, tip, 0.5)!;
    final dir = tip - origin;
    final len = math.max(1.0, dir.distance);
    final perp = Offset(-dir.dy / len, dir.dx / len);
    final ctrl1 = Offset.lerp(origin, tip, 0.33)! + perp * bend;
    final ctrl2 = mid + perp * (bend * 0.8);

    final stemG = growth >= 0.999 ? 1.0 : (growth / 0.76).clamp(0.0, 1.0);
    _addTaperedCurve(
      path,
      origin,
      ctrl1,
      ctrl2,
      tip,
      1.8,
      0.7,
      steps: 12,
      maxT: stemG,
    );

    for (int i = 0; i < leafPairs; i++) {
      final t = 0.18 + (i / math.max(1, leafPairs - 1)) * 0.72;
      final g = _unfurlAfterStem(growth, t);
      if (g <= 0.02) continue;

      final pt = _cubicPoint(origin, ctrl1, ctrl2, tip, t);
      final tan = _cubicTangent(origin, ctrl1, ctrl2, tip, t);
      final ang = math.atan2(tan.dy, tan.dx);
      final scale = (1.0 - t * 0.45) * g;
      final l = leafSize * scale;

      _addLeafBlade(
        path,
        base: pt,
        angle: ang - 0.78 + (1.0 - g) * 0.30,
        length: l,
        width: l * 0.45,
        bend: 0.12,
      );
      _addLeafBlade(
        path,
        base: pt,
        angle: ang + 0.78 - (1.0 - g) * 0.30,
        length: l,
        width: l * 0.45,
        bend: -0.12,
      );
    }

    final gTip = _unfurlAfterStem(growth, 0.96);
    if (gTip > 0.02) {
      final tipTan = _cubicTangent(origin, ctrl1, ctrl2, tip, 0.98);
      _addLeafBlade(
        path,
        base: tip,
        angle: math.atan2(tipTan.dy, tipTan.dx),
        length: leafSize * 0.65 * gTip,
        width: leafSize * 0.30 * gTip,
        bend: 0.0,
      );
    }
  }

  /// Adds a curling spiral botanical tendril that uncoils with [growth].
  static void _addSpiralTendril(
    Path path, {
    required Offset origin,
    required double direction,
    required double size,
    double growth = 1.0,
  }) {
    final maxT = growth.clamp(0.0, 1.0);
    if (maxT <= 0.02) return;
    const int segments = 18;
    final top = <Offset>[];
    final bot = <Offset>[];

    Offset sample(double t) {
      final theta = direction + t * math.pi * 2.15;
      final r = size * (0.14 + 0.42 * t) * (1.0 - 0.35 * t * t);
      final driftX = math.cos(direction) * size * 0.48 * t;
      final driftY = math.sin(direction) * size * 0.48 * t;
      return Offset(
        origin.dx + driftX + math.cos(theta) * r * t,
        origin.dy + driftY + math.sin(theta) * r * t,
      );
    }

    for (int i = 0; i <= segments; i++) {
      final u = i / segments;
      final t = u * maxT;
      final pt = sample(t);
      final ptNext = sample((t + 0.02).clamp(0.0, 1.0));
      final ptPrev = sample((t - 0.02).clamp(0.0, 1.0));
      final dx = ptNext.dx - ptPrev.dx;
      final dy = ptNext.dy - ptPrev.dy;
      final len = math.max(1e-4, math.sqrt(dx * dx + dy * dy));
      final tx = dx / len;
      final ty = dy / len;
      final hw = ui.lerpDouble(1.3, 0.45, u)! * 0.5;
      top.add(Offset(pt.dx + ty * hw, pt.dy - tx * hw));
      bot.add(Offset(pt.dx - ty * hw, pt.dy + tx * hw));
    }

    path.moveTo(top.first.dx, top.first.dy);
    for (int i = 1; i < top.length; i++) {
      path.lineTo(top[i].dx, top[i].dy);
    }
    for (int i = bot.length - 1; i >= 0; i--) {
      path.lineTo(bot[i].dx, bot[i].dy);
    }
    path.close();
  }

  /// Biases a travel angle gently toward downward gravity (`+y`) without angle-wrap seams.
  static double _pullAngleDownward(double angle, double pull) {
    final vx = math.cos(angle);
    final vy = math.sin(angle) + pull;
    return math.atan2(vy, vx);
  }

  /// Adds an organically gnarled, flared, recursively dichotomous subterranean
  /// tree-root network (`depth: 0` primary buttress -> `1` secondary forks ->
  /// `2` tertiary curling rootlets).
  static void _addOrganicRootBranch(
    Path path, {
    required Offset origin,
    required double angle,
    required double length,
    required double baseWidth,
    required double curvature,
    required double gravityPull,
    required double wiggleAmp,
    required int depth,
    required double seed,
    required bool mirror,
    double growth = 1.0,
  }) {
    if (growth <= 0.02 || length < 4.0 || baseWidth < 0.5) return;

    const double stemEnd = 0.72;
    final maxT = growth >= 0.999 ? 1.0 : (growth / stemEnd).clamp(0.0, 1.0);
    if (maxT <= 0.02) return;

    final int steps = depth == 0 ? 20 : (depth == 1 ? 14 : 10);

    Offset sampleSpine(double t) {
      final dirAng = angle + curvature * t;
      final midAng = angle + curvature * t * 0.5;
      final bx = origin.dx + math.cos(midAng) * (length * t);
      final by =
          origin.dy + math.sin(midAng) * (length * t) + gravityPull * t * t;
      final perpX = -math.sin(dirAng);
      final perpY = math.cos(dirAng);
      final meander =
          wiggleAmp *
          (math.sin(t * math.pi * 2.4 + seed) * math.sin(t * math.pi * 0.92) +
              0.36 * math.sin(t * math.pi * 5.1 + seed * 1.7) * t);
      return Offset(bx + perpX * meander, by + perpY * meander);
    }

    final pts = List<Offset>.generate(
      steps + 1,
      (i) => sampleSpine((i / steps) * maxT),
      growable: false,
    );

    final top = <Offset>[];
    final bot = <Offset>[];
    final widthScale = 0.45 + 0.55 * maxT;
    final endWidth = math.max(0.55, baseWidth * (depth == 0 ? 0.14 : 0.20));

    for (int i = 0; i <= steps; i++) {
      final u = i / steps;
      final t = u * maxT;
      final prev = pts[math.max(0, i - 1)];
      final next = pts[math.min(steps, i + 1)];
      final dx = next.dx - prev.dx;
      final dy = next.dy - prev.dy;
      final dLen = math.max(1e-4, math.sqrt(dx * dx + dy * dy));
      final tx = dx / dLen;
      final ty = dy / dLen;

      // Muscular root-collar buttress flare at base + gnarled bark knuckles.
      double flare = 1.0;
      if (t < 0.28) {
        final f = 1.0 - (t / 0.28);
        flare = 1.0 + (depth == 0 ? 0.92 : 0.38) * f * f * f;
      }
      final knuckle = 1.0 + 0.13 * math.sin(t * math.pi * 4.6 + seed);
      final halfW =
          ui.lerpDouble(baseWidth, endWidth, math.pow(u, 0.76).toDouble())! *
          0.5 *
          flare *
          knuckle *
          widthScale;

      top.add(Offset(pts[i].dx + ty * halfW, pts[i].dy - tx * halfW));
      bot.add(Offset(pts[i].dx - ty * halfW, pts[i].dy + tx * halfW));
    }

    path.moveTo(top.first.dx, top.first.dy);
    for (int i = 1; i < top.length; i++) {
      path.lineTo(top[i].dx, top[i].dy);
    }
    for (int i = bot.length - 1; i >= 0; i--) {
      path.lineTo(bot[i].dx, bot[i].dy);
    }
    path.close();

    if (depth >= 2) {
      // Fine forked curling root-hair wisp near the tertiary tip.
      final gTipFork = _unfurlAfterStem(
        growth,
        0.64,
        stemEnd: stemEnd,
        span: 0.28,
      );
      if (gTipFork > 0.05) {
        final pA = sampleSpine(0.62);
        final pB = sampleSpine(0.68);
        final ang = math.atan2(pB.dy - pA.dy, pB.dx - pA.dx);
        final side = mirror ? -1.0 : 1.0;
        final wispAng = _pullAngleDownward(ang + side * 0.48, 0.22);
        final wispLen = math.max(8.0, length * 0.42);
        final wispEnd = Offset(
          pA.dx + math.cos(wispAng) * wispLen,
          pA.dy + math.sin(wispAng) * wispLen,
        );
        final wispCtrl = Offset(
          pA.dx + math.cos(wispAng - side * 0.34) * wispLen * 0.55,
          pA.dy + math.sin(wispAng - side * 0.34) * wispLen * 0.55,
        );
        _addTaperedCurve(
          path,
          pA,
          wispCtrl,
          wispEnd,
          wispEnd,
          math.max(0.95, baseWidth * 0.46),
          0.42,
          steps: 6,
          maxT: gTipFork,
        );
      }
      return;
    }

    // Dichotomous & acute lateral root forks curving downward into the earth.
    final forkSpecs = depth == 0
        ? const [
            (0.24, 1.0, 0.52, 0.54, 0.56),
            (0.45, -1.0, 0.42, 0.66, 0.68), // Major dichotomous sister claw
            (0.66, 1.0, 0.48, 0.48, 0.48),
            (0.82, -1.0, 0.44, 0.38, 0.44),
          ]
        : const [
            (0.32, 1.0, 0.50, 0.52, 0.56),
            (0.62, -1.0, 0.46, 0.44, 0.50),
            (0.84, 1.0, 0.42, 0.34, 0.45),
          ];

    for (int i = 0; i < forkSpecs.length; i++) {
      final (t, rawSide, spread, lenRatio, widthRatio) = forkSpecs[i];
      final childG = _unfurlAfterStem(growth, t, stemEnd: stemEnd, span: 0.28);
      if (childG <= 0.02) continue;

      final pt = sampleSpine(t);
      final ptAhead = sampleSpine((t + 0.03).clamp(0.0, 1.0));
      final parentAng = math.atan2(ptAhead.dy - pt.dy, ptAhead.dx - pt.dx);
      final side = rawSide * (mirror ? -1.0 : 1.0);
      final childAng = _pullAngleDownward(parentAng + side * spread, 0.26);
      final localW = ui.lerpDouble(
        baseWidth,
        endWidth,
        math.pow(t, 0.76).toDouble(),
      )!;
      // Embed child collar slightly inside parent bark for seamless Y-junctions.
      final childOrigin = Offset(
        pt.dx - math.cos(childAng) * (localW * 0.22),
        pt.dy - math.sin(childAng) * (localW * 0.22),
      );
      _addOrganicRootBranch(
        path,
        origin: childOrigin,
        angle: childAng,
        length: length * (1.0 - t * 0.35) * lenRatio,
        baseWidth: math.max(1.1, localW * widthRatio),
        curvature: -side * (0.28 + (i % 2) * 0.14),
        gravityPull: gravityPull * 0.52,
        wiggleAmp: wiggleAmp * 0.62,
        depth: depth + 1,
        seed: seed + 1.9 * (i + 1),
        mirror: !mirror,
        growth: childG,
      );
    }
  }

  /// Adds a sculptural heirloom taproot descending from the upper soil rim,
  /// with a swollen gnarled shoulder tapering into a curling rat-tail tip,
  /// a subtle lower split root, and delicate lateral root-hair filaments.
  static void _addGnarledTaproot(
    Path path, {
    required Offset origin,
    required double length,
    required double shoulderWidth,
    required double bendX,
    required double seed,
    double growth = 1.0,
  }) {
    if (growth <= 0.02) return;
    const double stemEnd = 0.74;
    final maxT = growth >= 0.999 ? 1.0 : (growth / stemEnd).clamp(0.0, 1.0);
    if (maxT <= 0.02) return;

    const int steps = 22;
    Offset sampleCenter(double t) {
      final sx =
          origin.dx +
          bendX * math.sin(t * math.pi * 1.15) * t +
          3.2 * math.sin(t * math.pi * 3.1 + seed) * t;
      final sy = origin.dy + length * t;
      return Offset(sx, sy);
    }

    final pts = List<Offset>.generate(
      steps + 1,
      (i) => sampleCenter((i / steps) * maxT),
      growable: false,
    );

    final top = <Offset>[];
    final bot = <Offset>[];
    final widthScale = 0.45 + 0.55 * maxT;

    for (int i = 0; i <= steps; i++) {
      final u = i / steps;
      final t = u * maxT;
      final prev = pts[math.max(0, i - 1)];
      final next = pts[math.min(steps, i + 1)];
      final dx = next.dx - prev.dx;
      final dy = next.dy - prev.dy;
      final dLen = math.max(1e-4, math.sqrt(dx * dx + dy * dy));
      final tx = dx / dLen;
      final ty = dy / dLen;

      // Broad flared soil crown -> fleshy tapered body -> slender rat-tail tip.
      final bodyTaper = math.pow(1.0 - u, 1.48).toDouble();
      final crownFlare = t < 0.16
          ? 1.0 + 0.35 * math.pow(1.0 - t / 0.16, 2)
          : 1.0;
      final rings = 1.0 + 0.09 * math.sin(t * math.pi * 7.0 + seed);
      final halfW =
          (0.65 + (shoulderWidth - 0.65) * bodyTaper) *
          0.5 *
          crownFlare *
          rings *
          widthScale;

      top.add(Offset(pts[i].dx + ty * halfW, pts[i].dy - tx * halfW));
      bot.add(Offset(pts[i].dx - ty * halfW, pts[i].dy + tx * halfW));
    }

    path.moveTo(top.first.dx, top.first.dy);
    for (int i = 1; i < top.length; i++) {
      path.lineTo(top[i].dx, top[i].dy);
    }
    for (int i = bot.length - 1; i >= 0; i--) {
      path.lineTo(bot[i].dx, bot[i].dy);
    }
    path.close();

    // Upper shoulder lateral rootlet weaving diagonally outward toward the side
    // corner root web (`+angle` from pi/2 heads left/outward for left taproots
    // where bendX < 0, and `-angle` heads right/outward for right taproots).
    final upperForkG = _unfurlAfterStem(
      growth,
      0.26,
      stemEnd: stemEnd,
      span: 0.26,
    );
    if (upperForkG > 0.02) {
      final uOrigin = sampleCenter(0.26);
      final outwardDir = bendX <= 0 ? 1.0 : -1.0;
      _addOrganicRootBranch(
        path,
        origin: uOrigin,
        angle: math.pi * 0.5 + outwardDir * 0.76,
        length: length * 0.46,
        baseWidth: shoulderWidth * 0.34,
        curvature: -outwardDir * 0.22,
        gravityPull: 12.0,
        wiggleAmp: 3.4,
        depth: 1,
        seed: seed + 1.4,
        mirror: outwardDir > 0,
        growth: upperForkG,
      );
    }

    // Secondary outward-splaying split leg off the lower taproot body (balancing
    // the inward bend of the main taproot tip without intruding toward center text).
    final forkG = _unfurlAfterStem(growth, 0.48, stemEnd: stemEnd, span: 0.26);
    if (forkG > 0.02) {
      final fOrigin = sampleCenter(0.48);
      final forkSide = bendX >= 0 ? -1.0 : 1.0;
      _addOrganicRootBranch(
        path,
        origin: fOrigin,
        angle: math.pi * 0.5 + forkSide * 0.52,
        length: length * 0.46,
        baseWidth: shoulderWidth * 0.32,
        curvature: -forkSide * 0.26,
        gravityPull: 10.0,
        wiggleAmp: 3.4,
        depth: 1,
        seed: seed + 3.7,
        mirror: forkSide < 0,
        growth: forkG,
      );
    }

    // Fine undulating lateral root hairs emerging along both flanks of the taproot.
    const int hairCount = 6;
    for (int i = 0; i < hairCount; i++) {
      final t = 0.20 + (i / (hairCount - 1)) * 0.62;
      final hG = _unfurlAfterStem(growth, t, stemEnd: stemEnd, span: 0.26);
      if (hG <= 0.02) continue;
      final pt = sampleCenter(t);
      final side = i.isEven ? 1.0 : -1.0;
      final hairLen = (18.0 - i * 1.4) * (0.85 + 0.25 * math.sin(seed + i));
      final ang = math.pi * 0.5 - side * (0.98 - t * 0.22);
      final end = Offset(
        pt.dx + math.cos(ang) * hairLen,
        pt.dy + math.sin(ang) * hairLen + 5.0,
      );
      final c1 = Offset(
        pt.dx + math.cos(ang - side * 0.25) * hairLen * 0.45,
        pt.dy + math.sin(ang - side * 0.25) * hairLen * 0.45,
      );
      final c2 = Offset(
        pt.dx + math.cos(ang + side * 0.22) * hairLen * 0.78,
        pt.dy + math.sin(ang + side * 0.22) * hairLen * 0.78 + 3.5,
      );
      _addTaperedCurve(path, pt, c1, c2, end, 1.5, 0.45, steps: 8, maxT: hG);
    }
  }

  /// Adds a shallow sinuous topsoil root runner arching along the upper earth
  /// rim with irregular curling root-hair wisps trailing downward into the soil.
  static void _addTopsoilRootRunner(
    Path path, {
    required Offset p0,
    required Offset p1,
    required Offset p2,
    required Offset p3,
    required double baseWidth,
    required int hairCount,
    required double seed,
    double growth = 1.0,
  }) {
    if (growth <= 0.02) return;
    const double stemEnd = 0.76;
    final stemG = growth >= 0.999 ? 1.0 : (growth / stemEnd).clamp(0.0, 1.0);
    _addTaperedCurve(
      path,
      p0,
      p1,
      p2,
      p3,
      baseWidth,
      0.95,
      steps: 20,
      maxT: stemG,
    );

    for (int i = 0; i < hairCount; i++) {
      final t = 0.14 + (i / math.max(1, hairCount - 1)) * 0.72;
      final hG = _unfurlAfterStem(growth, t, stemEnd: stemEnd, span: 0.24);
      if (hG <= 0.02) continue;

      final pt = _cubicPoint(p0, p1, p2, p3, t);
      final wave = 0.5 + 0.5 * math.sin(seed + i * 2.31);
      final drop = (12.0 + wave * 12.0) * (1.0 - t * 0.35);
      final drift = (i.isEven ? 1.0 : -1.0) * (5.0 + wave * 6.0);
      final end = Offset(pt.dx + drift, pt.dy + drop);
      final c1 = Offset(pt.dx - drift * 0.45, pt.dy + drop * 0.44);
      final c2 = Offset(pt.dx + drift * 0.85, pt.dy + drop * 0.78);

      _addTaperedCurve(
        path,
        pt,
        c1,
        c2,
        end,
        math.max(1.1, baseWidth * (0.44 - t * 0.16)),
        0.42,
        steps: 8,
        maxT: hG,
      );
      if (i.isEven && hG > 0.56) {
        final forkG = ((hG - 0.56) / 0.44).clamp(0.0, 1.0);
        final fp = _cubicPoint(pt, c1, c2, end, 0.52);
        final fEnd = Offset(fp.dx - drift * 0.72, fp.dy + drop * 0.42);
        _addTaperedCurve(
          path,
          fp,
          Offset.lerp(fp, fEnd, 0.5)!,
          fEnd,
          fEnd,
          0.95,
          0.38,
          steps: 5,
          maxT: forkG,
        );
      }
    }
  }

  /// Adds a leafy meadow flower stalk with slender curved stem-leaves.
  static void _addLeafyFlowerStalk(
    Path path, {
    required Offset origin,
    required Offset ctrl1,
    required Offset ctrl2,
    required Offset tip,
    required double stemWidth,
    required double leafSize,
    double growth = 1.0,
  }) {
    if (growth <= 0.02) return;
    final stemG = growth >= 0.999 ? 1.0 : (growth / 0.68).clamp(0.0, 1.0);
    _addTaperedCurve(
      path,
      origin,
      ctrl1,
      ctrl2,
      tip,
      stemWidth,
      stemWidth * 0.52,
      steps: 16,
      maxT: stemG,
    );
    for (final (t, side, scale) in const [
      (0.32, 1.0, 1.05),
      (0.54, -1.0, 0.92),
      (0.72, 1.0, 0.76),
    ]) {
      final g = _unfurlAfterStem(growth, t, stemEnd: 0.68, span: 0.30);
      if (g <= 0.02) continue;
      final pt = _cubicPoint(origin, ctrl1, ctrl2, tip, t);
      final tan = _cubicTangent(origin, ctrl1, ctrl2, tip, t);
      final ang = math.atan2(tan.dy, tan.dx) + side * 0.58;
      _addLeafBlade(
        path,
        base: pt,
        angle: ang,
        length: leafSize * scale * g,
        width: leafSize * 0.34 * scale * g,
        bend: side * 0.18,
      );
    }
  }

  /// Adds a delicate fan of fine wavy subterranean root hairs with forked tips.
  static void _addRootHairTuft(
    Path path,
    Offset origin,
    double baseAngle,
    double length, {
    double growth = 1.0,
  }) {
    if (growth <= 0.02) return;
    final mainG = growth >= 0.999 ? 1.0 : (growth / 0.78).clamp(0.0, 1.0);
    for (int i = -1; i <= 1; i++) {
      final ang = baseAngle + i * 0.38;
      final len = length * (i == 0 ? 1.0 : 0.78);
      final c1 = Offset(
        origin.dx + math.cos(ang + (i.isEven ? 0.36 : -0.36)) * len * 0.42,
        origin.dy + math.sin(ang + (i.isEven ? 0.36 : -0.36)) * len * 0.42,
      );
      final c2 = Offset(
        origin.dx + math.cos(ang + (i.isEven ? -0.30 : 0.30)) * len * 0.78,
        origin.dy + math.sin(ang + (i.isEven ? -0.30 : 0.30)) * len * 0.78,
      );
      final tip = Offset(
        origin.dx + math.cos(ang) * len,
        origin.dy + math.sin(ang) * len,
      );
      _addTaperedCurve(
        path,
        origin,
        c1,
        c2,
        tip,
        1.8,
        0.45,
        steps: 10,
        maxT: mainG,
      );
      if (i == 0) {
        final fG = _unfurlAfterStem(growth, 0.56, stemEnd: 0.78, span: 0.22);
        if (fG > 0.04) {
          final fp = _cubicPoint(origin, c1, c2, tip, 0.56);
          final fAng = ang + 0.46;
          final fEnd = Offset(
            fp.dx + math.cos(fAng) * (len * 0.42),
            fp.dy + math.sin(fAng) * (len * 0.42),
          );
          _addTaperedCurve(
            path,
            fp,
            Offset.lerp(fp, fEnd, 0.5)!,
            fEnd,
            fEnd,
            1.0,
            0.38,
            steps: 5,
            maxT: fG,
          );
        }
      }
    }
  }

  /// Adds an airy multi-petal wildflower silhouette that blooms open with [growth].
  static void _addMeadowBlossom(
    Path path, {
    required Offset center,
    required double radius,
    int petals = 7,
    double rotation = 0.0,
    double growth = 1.0,
    double bloomStart = 0.66,
  }) {
    final bloomG = growth >= 0.999
        ? 1.0
        : _morphSmoothstep(bloomStart, 1.0, growth);
    if (bloomG <= 0.02) return;

    _addClockwiseDisc(path, center, radius * 0.24 * bloomG);
    final openRot = rotation - (1.0 - bloomG) * 0.42;

    for (int i = 0; i < petals; i++) {
      final ang = openRot + (i / petals) * math.pi * 2.0;
      final petalBase = Offset(
        center.dx + math.cos(ang) * (radius * 0.18 * bloomG),
        center.dy + math.sin(ang) * (radius * 0.18 * bloomG),
      );
      final petalLen = radius * (0.86 + 0.08 * math.sin(i * 2.1)) * bloomG;
      final petalW =
          (radius * (2.5 / petals)).clamp(5.0, 12.0) * (0.45 + 0.55 * bloomG);
      _addPetal(
        path,
        base: petalBase,
        angle: ang,
        length: petalLen,
        width: petalW,
      );
    }
  }

  /// Adds a cupped/teardrop clockwise blossom petal.
  static void _addPetal(
    Path path, {
    required Offset base,
    required double angle,
    required double length,
    required double width,
  }) {
    if (length <= 0.3 || width <= 0.2) return;
    final cosA = math.cos(angle);
    final sinA = math.sin(angle);
    Offset toW(double lx, double ly) => Offset(
      base.dx + lx * cosA - ly * sinA,
      base.dy + lx * sinA + ly * cosA,
    );

    final tip = toW(length, 0);
    final c1Top = toW(length * 0.32, -width * 0.58);
    final c2Top = toW(length * 0.88, -width * 0.52);
    final c2Bot = toW(length * 0.88, width * 0.52);
    final c1Bot = toW(length * 0.32, width * 0.58);

    path.moveTo(base.dx, base.dy);
    path.cubicTo(c1Top.dx, c1Top.dy, c2Top.dx, c2Top.dy, tip.dx, tip.dy);
    path.cubicTo(c2Bot.dx, c2Bot.dy, c1Bot.dx, c1Bot.dy, base.dx, base.dy);
    path.close();
  }

  /// Adds a nodding flower bud with cupped sepals.
  static void _addFlowerBud(
    Path path,
    Offset base, {
    required double angle,
    required double size,
    double growth = 1.0,
    double bloomStart = 0.66,
  }) {
    final budG = growth >= 0.999
        ? 1.0
        : _morphSmoothstep(bloomStart, 1.0, growth);
    if (budG <= 0.02) return;
    final s = size * budG;
    final sepalSpread = 0.42 * budG;
    _addLeafBlade(
      path,
      base: base,
      angle: angle,
      length: s,
      width: s * 0.54,
      bend: 0.0,
    );
    _addLeafBlade(
      path,
      base: base,
      angle: angle - sepalSpread,
      length: s * 0.72,
      width: s * 0.22,
      bend: -0.18,
    );
    _addLeafBlade(
      path,
      base: base,
      angle: angle + sepalSpread,
      length: s * 0.72,
      width: s * 0.22,
      bend: 0.18,
    );
  }

  /// Adds slender arching meadow grass blades fanning from a bottom corner.
  static void _addMeadowGrassCluster(
    Path path, {
    required Offset origin,
    required double reachX,
    required double reachY,
    required double direction,
    double growth = 1.0,
  }) {
    if (growth <= 0.02) return;
    final specs = [
      (0.32, 0.92, 2.2),
      (0.60, 0.74, 2.0),
      (0.88, 0.46, 1.8),
      (1.05, 0.24, 1.6),
    ];
    for (int i = 0; i < specs.length; i++) {
      final (rx, ry, width) = specs[i];
      final bladeG = _morphSmoothstep(i * 0.12, i * 0.12 + 0.62, growth);
      if (bladeG <= 0.02) continue;
      final tip = Offset(
        origin.dx + direction * reachX * rx,
        origin.dy - reachY * ry,
      );
      final c1 = Offset(
        origin.dx + direction * reachX * rx * 0.22,
        origin.dy - reachY * ry * 0.62,
      );
      final c2 = Offset(
        origin.dx + direction * reachX * rx * 0.64,
        origin.dy - reachY * ry * 0.96,
      );
      _addTaperedCurve(
        path,
        origin,
        c1,
        c2,
        tip,
        width,
        0.4,
        steps: 12,
        maxT: bladeG,
      );
    }
  }

  /// Adds an arching flower-bud garland along widened top/bottom shelves.
  static void _addFlowerGarland(
    Path path, {
    required Offset start,
    required Offset end,
    required double sag,
    required int budCount,
    double growth = 1.0,
  }) {
    if (growth <= 0.02) return;
    final c1 = Offset.lerp(start, end, 0.33)! + Offset(0, sag);
    final c2 = Offset.lerp(start, end, 0.67)! + Offset(0, sag);
    final stemG = growth >= 0.999 ? 1.0 : (growth / 0.76).clamp(0.0, 1.0);
    _addTaperedCurve(
      path,
      start,
      c1,
      c2,
      end,
      1.8,
      1.0,
      steps: 16,
      maxT: stemG,
    );

    for (int i = 0; i < budCount; i++) {
      final t = 0.20 + (i / math.max(1, budCount - 1)) * 0.60;
      final g = _unfurlAfterStem(growth, t);
      if (g <= 0.02) continue;
      final pt = _cubicPoint(start, c1, c2, end, t);
      final ang = sag >= 0
          ? math.pi * 0.5 + (i.isEven ? -0.35 : 0.35)
          : -math.pi * 0.5 + (i.isEven ? 0.35 : -0.35);
      final stemEnd = Offset(
        pt.dx + math.cos(ang) * 10 * g,
        pt.dy + math.sin(ang) * 10 * g,
      );
      _addTaperedCurve(path, pt, pt, stemEnd, stemEnd, 1.2, 0.8, steps: 3);
      if (i == budCount ~/ 2) {
        _addMeadowBlossom(
          path,
          center: stemEnd,
          radius: 11.5,
          petals: 6,
          rotation: 0.2,
          growth: g,
          bloomStart: 0.35,
        );
      } else {
        _addFlowerBud(
          path,
          stemEnd,
          angle: ang,
          size: 10.5,
          growth: g,
          bloomStart: 0.35,
        );
      }
    }
  }

  /// Adds a tiny delicate inner chamomile floret on a curved stem.
  static void _addTinyFloretStem(
    Path path,
    Offset origin,
    Offset tip, {
    double growth = 1.0,
  }) {
    if (growth <= 0.02) return;
    final ctrl = Offset(
      ui.lerpDouble(origin.dx, tip.dx, 0.45)!,
      ui.lerpDouble(origin.dy, tip.dy, 0.72)!,
    );
    final stemG = growth >= 0.999 ? 1.0 : (growth / 0.68).clamp(0.0, 1.0);
    _addTaperedCurve(
      path,
      origin,
      ctrl,
      tip,
      tip,
      1.5,
      0.8,
      steps: 8,
      maxT: stemG,
    );
    _addMeadowBlossom(
      path,
      center: tip,
      radius: 9.5,
      petals: 6,
      rotation: 0.4,
      growth: growth,
      bloomStart: 0.66,
    );
  }

  /// Adds a fruiting orchard bough with broad leaves and hanging fruits/rosehips.
  static void _addOrchardBough(
    Path path, {
    required Offset p0,
    required Offset p1,
    required Offset p2,
    required Offset p3,
    required int fruitCount,
    required double leafScale,
    required bool hangDown,
    double growth = 1.0,
  }) {
    if (growth <= 0.02) return;
    final boughG = growth >= 0.999 ? 1.0 : (growth / 0.76).clamp(0.0, 1.0);
    _addTaperedCurve(path, p0, p1, p2, p3, 3.6, 1.1, steps: 18, maxT: boughG);

    const int leaves = 6;
    for (int i = 0; i < leaves; i++) {
      final t = 0.14 + (i / (leaves - 1)) * 0.78;
      final g = _unfurlAfterStem(growth, t);
      if (g <= 0.02) continue;
      final pt = _cubicPoint(p0, p1, p2, p3, t);
      final tan = _cubicTangent(p0, p1, p2, p3, t);
      final ang = math.atan2(tan.dy, tan.dx);
      final side = i.isEven ? -1.0 : 1.0;
      final len = (22.0 - i * 1.4) * leafScale * g;
      _addLeafBlade(
        path,
        base: pt,
        angle: ang + side * 0.76,
        length: len,
        width: len * 0.64,
        bend: side * 0.12,
      );
    }

    for (int i = 0; i < fruitCount; i++) {
      final t = 0.24 + (i / math.max(1, fruitCount - 1)) * 0.56;
      final pG = _unfurlAfterStem(growth, t);
      if (pG <= 0.02) continue;
      final pt = _cubicPoint(p0, p1, p2, p3, t);
      final dropDir = hangDown ? 1.0 : -1.0;
      final pedicelLen = (12.0 + (i % 2) * 5.0) * leafScale * pG;
      final fruitTop = Offset(
        pt.dx + (i.isEven ? 3.0 : -3.0) * pG,
        pt.dy + dropDir * pedicelLen,
      );
      _addTaperedCurve(
        path,
        pt,
        Offset(pt.dx, pt.dy + dropDir * pedicelLen * 0.5),
        fruitTop,
        fruitTop,
        1.5,
        1.1,
        steps: 6,
      );
      final fG = _morphSmoothstep(0.28, 1.0, pG);
      if (fG > 0.02) {
        _addHangingFruit(
          path,
          stemPoint: fruitTop,
          radius: (8.5 - i * 0.6) * leafScale * fG,
          downward: hangDown,
        );
      }
    }
  }

  /// Adds a plump hanging fig / rosehip fruit silhouette with delicate crown calyx.
  static void _addHangingFruit(
    Path path, {
    required Offset stemPoint,
    required double radius,
    required bool downward,
  }) {
    if (radius <= 0.4) return;
    final s = downward ? 1.0 : -1.0;
    final tip = Offset(stemPoint.dx, stemPoint.dy + s * radius * 2.15);
    if (downward) {
      path.moveTo(stemPoint.dx, stemPoint.dy);
      path.cubicTo(
        stemPoint.dx + radius * 0.45,
        stemPoint.dy + radius * 0.35,
        stemPoint.dx + radius * 1.15,
        stemPoint.dy + radius * 1.35,
        tip.dx,
        tip.dy,
      );
      path.cubicTo(
        stemPoint.dx - radius * 1.15,
        stemPoint.dy + radius * 1.35,
        stemPoint.dx - radius * 0.45,
        stemPoint.dy + radius * 0.35,
        stemPoint.dx,
        stemPoint.dy,
      );
      path.close();
    } else {
      path.moveTo(stemPoint.dx, stemPoint.dy);
      path.cubicTo(
        stemPoint.dx - radius * 0.45,
        stemPoint.dy - radius * 0.35,
        stemPoint.dx - radius * 1.15,
        stemPoint.dy - radius * 1.35,
        tip.dx,
        tip.dy,
      );
      path.cubicTo(
        stemPoint.dx + radius * 1.15,
        stemPoint.dy - radius * 1.35,
        stemPoint.dx + radius * 0.45,
        stemPoint.dy - radius * 0.35,
        stemPoint.dx,
        stemPoint.dy,
      );
      path.close();
    }
    final baseAng = downward ? math.pi * 0.5 : -math.pi * 0.5;
    _addLeafBlade(
      path,
      base: tip,
      angle: baseAng - 0.55,
      length: radius * 0.55,
      width: 2.0,
      bend: 0.0,
    );
    _addLeafBlade(
      path,
      base: tip,
      angle: baseAng + 0.55,
      length: radius * 0.55,
      width: 2.0,
      bend: 0.0,
    );
  }

  /// Adds a pendant raceme cluster of berries hanging from [anchor].
  static void _addBerryCluster(
    Path path, {
    required Offset anchor,
    required double dropLen,
    required int berryCount,
    required double radius,
    double growth = 1.0,
  }) {
    if (growth <= 0.02) return;
    final stemG = growth >= 0.999 ? 1.0 : (growth / 0.74).clamp(0.0, 1.0);
    final c1 = Offset(anchor.dx - 4.0, anchor.dy + dropLen * 0.35);
    final c2 = Offset(anchor.dx + 6.0, anchor.dy + dropLen * 0.72);
    final bottom = Offset(anchor.dx + 4.0, anchor.dy + dropLen);
    _addTaperedCurve(
      path,
      anchor,
      c1,
      c2,
      bottom,
      1.6,
      0.8,
      steps: 10,
      maxT: stemG,
    );

    for (int i = 0; i < berryCount; i++) {
      final t = 0.25 + (i / math.max(1, berryCount - 1)) * 0.75;
      final attachT = (t - 0.12).clamp(0.0, 1.0);
      final bG = _unfurlAfterStem(growth, attachT, stemEnd: 0.74, span: 0.26);
      if (bG <= 0.02) continue;
      final side = i.isEven ? -1.0 : 1.0;
      final spread = (1.0 - t * 0.45) * radius * 1.85;
      final stemNode = _cubicPoint(anchor, c1, c2, bottom, attachT);
      final targetCenter = Offset(
        anchor.dx + side * spread + (i % 3 - 1) * 1.2,
        anchor.dy + dropLen * t,
      );
      final liveTip = Offset.lerp(stemNode, targetCenter, bG)!;
      _addTaperedCurve(
        path,
        stemNode,
        stemNode,
        liveTip,
        liveTip,
        1.0,
        0.8,
        steps: 3,
      );
      _addClockwiseDisc(path, liveTip, radius * (0.82 + 0.22 * (1.0 - t)) * bG);
    }
  }

  /// Adds a sparse forked dormant winter twig with resting buds.
  static void _addWinterTwig(
    Path path, {
    required Offset origin,
    required Offset tip,
    required double bend,
    double growth = 1.0,
  }) {
    if (growth <= 0.02) return;
    final dir = tip - origin;
    final len = math.max(1.0, dir.distance);
    final perp = Offset(-dir.dy / len, dir.dx / len);
    final c1 = Offset.lerp(origin, tip, 0.35)! + perp * bend;
    final c2 = Offset.lerp(origin, tip, 0.70)! + perp * (bend * 0.45);
    final mainG = growth >= 0.999 ? 1.0 : (growth / 0.76).clamp(0.0, 1.0);
    _addTaperedCurve(
      path,
      origin,
      c1,
      c2,
      tip,
      2.8,
      0.8,
      steps: 14,
      maxT: mainG,
    );

    for (final (t, side, fLen) in const [
      (0.36, 1.0, 28.0),
      (0.64, -1.0, 22.0),
    ]) {
      final fG = _unfurlAfterStem(growth, t);
      if (fG <= 0.02) continue;
      final pt = _cubicPoint(origin, c1, c2, tip, t);
      final tan = _cubicTangent(origin, c1, c2, tip, t);
      final ang = math.atan2(tan.dy, tan.dx) + side * 0.62;
      final fTip = Offset(
        pt.dx + math.cos(ang) * fLen,
        pt.dy + math.sin(ang) * fLen,
      );
      final forkStemG = (fG / 0.74).clamp(0.0, 1.0);
      _addTaperedCurve(
        path,
        pt,
        pt,
        fTip,
        fTip,
        1.7,
        0.65,
        steps: 6,
        maxT: forkStemG,
      );
      if (fG > 0.72) {
        final budG = ((fG - 0.72) / 0.28).clamp(0.0, 1.0);
        _addLeafBlade(
          path,
          base: fTip,
          angle: ang,
          length: 7.5 * budG,
          width: 3.6 * budG,
          bend: 0.0,
        );
      }
    }
  }

  /// Adds a clockwise circular disc (`addOval` in Flutter is clockwise).
  static void _addClockwiseDisc(Path path, Offset center, double radius) {
    if (radius <= 0.2) return;
    path.addOval(Rect.fromCircle(center: center, radius: radius));
  }
}
