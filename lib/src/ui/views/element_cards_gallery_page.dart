import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/models/models.dart';
import '../components/plant_quality_card.dart';
import '../components/psaligrafi_shadowbox_card.dart';

/// Display mode for the watercolor gallery page.
enum GalleryDisplayMode {
  /// Displays the adaptive full-width Psaligrafi papercut shadowbox across elements & sun times.
  psaligrafiAdaptive,

  /// Displays the dynamic diurnal sun shading (Morning, Noon, Evening, Night).
  diurnalSunCycle,

  /// Displays the four distinct legacy watercolor texture styles side-by-side on a single element.
  textureComparison,

  /// Displays all four legacy element cards (Earth, Water, Air, Fire) with a chosen texture style.
  elementsGrid,
}

/// Interactive laboratory screen displaying [PlantQualityCard] variants and
/// watercolor texture styles simultaneously.
///
/// Designed for rapid visual comparison of watercolor pigments, lighting, and
/// textural dynamics (Lazure, Granulating, Blooms, Rough Rag) via Flutter hot reload.
final class ElementCardsGalleryPage extends StatefulWidget {
  /// Callback when user wants to return to the main calendar page.
  final VoidCallback? onBackToApp;

  /// Creates an [ElementCardsGalleryPage].
  const ElementCardsGalleryPage({super.key, this.onBackToApp});

  @override
  State<ElementCardsGalleryPage> createState() =>
      _ElementCardsGalleryPageState();
}

final class _ElementCardsGalleryPageState
    extends State<ElementCardsGalleryPage> {
  GalleryDisplayMode _mode = GalleryDisplayMode.psaligrafiAdaptive;
  PlantQuality _comparisonElement = PlantQuality.root;
  WatercolorTextureStyle _activeTextureStyle = WatercolorTextureStyle.lazure;
  bool _diurnalUsePsaligrafi = true;
  PsaligrafiArtworkLayout _psaligrafiArtworkLayout =
      PsaligrafiArtworkLayout.centeredPlate;
  int _selectedDiurnalIndex = 1; // 0=Morning, 1=Noon, 2=Evening, 3=Night
  bool _animate = true;
  double _morphSlider =
      0.0; // 0.0 = off, >0..1.0 = interactive cusp morph to next zodiac quality

  static PlantQuality _nextZodiacQuality(PlantQuality q) {
    switch (q) {
      case PlantQuality.fruit:
        return PlantQuality.root;
      case PlantQuality.root:
        return PlantQuality.flower;
      case PlantQuality.flower:
        return PlantQuality.leaf;
      case PlantQuality.leaf:
      case PlantQuality.none:
        return PlantQuality.fruit;
    }
  }

  CalendarInfo _buildInfo({
    required PlantQuality quality,
    required String message,
    double morphProgress = 0.0,
  }) {
    final nextQuality = _nextZodiacQuality(quality);
    final isMorphing = morphProgress > 0.001 && morphProgress < 0.999;
    final resolvedQuality = morphProgress >= 0.5 ? nextQuality : quality;
    return CalendarInfo(
      quality: resolvedQuality,
      isSpecial: false,
      isGrayDay: false,
      message: message,
      sapFlow: 'Rising',
      vitality: 'Optimal',
      moonPhase: const MoonPhaseInfo(
        phaseAngle: 180.0,
        illuminatedFraction: 1.0,
        isWaxing: false,
      ),
      planets: [],
      transitionEnvelope: isMorphing
          ? TransitionEnvelope(
              isTransition: true,
              fromQuality: quality,
              toQuality: nextQuality,
              progress: morphProgress,
              description:
                  'Cusp transition from ${quality.displayName} to ${nextQuality.displayName}',
            )
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();

    final elementCards = [
      ('EARTH', _buildInfo(quality: PlantQuality.root, message: '')),
      ('WATER', _buildInfo(quality: PlantQuality.leaf, message: '')),
      ('AIR', _buildInfo(quality: PlantQuality.flower, message: '')),
      ('FIRE', _buildInfo(quality: PlantQuality.fruit, message: '')),
    ];

    final textureVariants = [
      (
        WatercolorTextureStyle.lazure,
        'Lazure (Atmospheric Veils)',
        'Ethereal, feather-soft, translucent washes',
      ),
      (
        WatercolorTextureStyle.granulating,
        'Granulating (Mineral Tooth)',
        'Tactile pigment sedimentation in paper tooth',
      ),
      (
        WatercolorTextureStyle.blooms,
        'Blooms (Wet-in-Wet Cauliflowers)',
        'Capillary drying rings & backrun watermarks',
      ),
      (
        WatercolorTextureStyle.roughRag,
        'Rough Rag (Dry-Brush Scumble)',
        'Heavy mould-made paper & skipping crest reserves',
      ),
    ];

    final diurnalVariants = [
      (
        DateTime(now.year, now.month, now.day, 7, 30),
        'Morning (07:30)',
        'Sun Rising in East — Warm Dawn Rays from Left',
        '07:30 East',
      ),
      (
        DateTime(now.year, now.month, now.day, 12, 30),
        'Solar Noon (12:30)',
        'Sun at Zenith — Radiant Overhead Illumination',
        '12:30 Zenith',
      ),
      (
        DateTime(now.year, now.month, now.day, 18, 30),
        'Evening (18:30)',
        'Golden Hour in West — Backlit Sunset Glow from Right',
        '18:30 West',
      ),
      (
        DateTime(now.year, now.month, now.day, 20, 30),
        'Moonrise (20:30)',
        'Full Moon Rising in East — Silver Raking Beams from Left',
        '20:30 Moon E',
      ),
      (
        DateTime(now.year, now.month, now.day, 0, 30),
        'Lunar Transit (00:30)',
        'Full Moon Overhead — Luminous Pearl-Silver Zenith',
        '00:30 Moon ↑',
      ),
      (
        DateTime(now.year, now.month, now.day, 4, 30),
        'Moonset (04:30)',
        'Full Moon Setting in West — Silver Beams from Right',
        '04:30 Moon W',
      ),
    ];

    return Scaffold(
      backgroundColor: const Color(0xFF14141E),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1B1B2A),
        elevation: 0,
        leading: Navigator.canPop(context)
            ? IconButton(
                icon: const Icon(Icons.arrow_back, color: Colors.white70),
                onPressed: () => Navigator.pop(context),
              )
            : null,
        title: Text(
          'Watercolor Texture Laboratory',
          style: GoogleFonts.outfit(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
        actions: [
          if (_mode == GalleryDisplayMode.textureComparison ||
              _mode == GalleryDisplayMode.elementsGrid ||
              (_mode == GalleryDisplayMode.diurnalSunCycle &&
                  !_diurnalUsePsaligrafi))
            IconButton(
              tooltip: _animate ? 'Pause Animation' : 'Resume Animation',
              icon: Icon(
                _animate
                    ? Icons.pause_circle_outline
                    : Icons.play_circle_outline,
                color: Colors.white70,
              ),
              onPressed: () => setState(() => _animate = !_animate),
            ),
          if (widget.onBackToApp != null)
            Padding(
              padding: const EdgeInsets.only(right: 12.0),
              child: TextButton.icon(
                onPressed: widget.onBackToApp,
                icon: const Icon(
                  Icons.arrow_back,
                  color: Colors.white70,
                  size: 18,
                ),
                label: Text(
                  'Back to App',
                  style: GoogleFonts.outfit(
                    color: Colors.white70,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          // Control Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: const BoxDecoration(
              color: Color(0xFF1B1B2A),
              border: Border(
                bottom: BorderSide(color: Colors.white12, width: 1),
              ),
            ),
            child: Wrap(
              spacing: 16,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                // Mode Toggle
                SegmentedButton<GalleryDisplayMode>(
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                  ),
                  segments: const [
                    ButtonSegment(
                      value: GalleryDisplayMode.psaligrafiAdaptive,
                      icon: Icon(Icons.layers_outlined, size: 16),
                      label: Text('Psaligrafi (Full-Width)'),
                    ),
                    ButtonSegment(
                      value: GalleryDisplayMode.diurnalSunCycle,
                      icon: Icon(Icons.wb_sunny_outlined, size: 16),
                      label: Text('Diurnal Sun Cycle'),
                    ),
                    ButtonSegment(
                      value: GalleryDisplayMode.textureComparison,
                      icon: Icon(Icons.texture, size: 16),
                      label: Text('Legacy Textures'),
                    ),
                    ButtonSegment(
                      value: GalleryDisplayMode.elementsGrid,
                      icon: Icon(Icons.grid_view, size: 16),
                      label: Text('Legacy Elements'),
                    ),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (newSelection) {
                    setState(() => _mode = newSelection.first);
                  },
                ),

                // Contextual Filter Chips
                if (_mode == GalleryDisplayMode.psaligrafiAdaptive ||
                    _mode == GalleryDisplayMode.textureComparison ||
                    _mode == GalleryDisplayMode.diurnalSunCycle)
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Element: ',
                        style: GoogleFonts.outfit(
                          color: Colors.white70,
                          fontSize: 13,
                        ),
                      ),
                      for (final quality in [
                        PlantQuality.root,
                        PlantQuality.leaf,
                        PlantQuality.flower,
                        PlantQuality.fruit,
                      ])
                        ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            quality.name.toUpperCase(),
                            style: GoogleFonts.outfit(fontSize: 11),
                          ),
                          selected: _comparisonElement == quality,
                          onSelected: (selected) {
                            if (selected) {
                              setState(() {
                                _comparisonElement = quality;
                                _morphSlider = 0.0;
                              });
                            }
                          },
                        ),
                      if (_mode == GalleryDisplayMode.psaligrafiAdaptive) ...[
                        const SizedBox(width: 8),
                        Text(
                          'Sun Time: ',
                          style: GoogleFonts.outfit(
                            color: Colors.white70,
                            fontSize: 13,
                          ),
                        ),
                        for (int i = 0; i < diurnalVariants.length; i++)
                          ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            label: Text(
                              diurnalVariants[i].$4,
                              style: GoogleFonts.outfit(fontSize: 11),
                            ),
                            selected: _selectedDiurnalIndex == i,
                            onSelected: (selected) {
                              if (selected) {
                                setState(() => _selectedDiurnalIndex = i);
                              }
                            },
                          ),
                      ],
                      if (_mode == GalleryDisplayMode.psaligrafiAdaptive ||
                          (_mode == GalleryDisplayMode.diurnalSunCycle &&
                              _diurnalUsePsaligrafi)) ...[
                        const SizedBox(width: 8),
                        Text(
                          'Watercolor: ',
                          style: GoogleFonts.outfit(
                            color: Colors.white70,
                            fontSize: 13,
                          ),
                        ),
                        for (final (layout, label) in const [
                          (
                            PsaligrafiArtworkLayout.centeredPlate,
                            'Centered Behind Text',
                          ),
                          (
                            PsaligrafiArtworkLayout.editorialSplit,
                            'Split Plate',
                          ),
                          (PsaligrafiArtworkLayout.none, 'Paper Only'),
                        ])
                          ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            label: Text(
                              label,
                              style: GoogleFonts.outfit(fontSize: 11),
                            ),
                            selected: _psaligrafiArtworkLayout == layout,
                            onSelected: (selected) {
                              if (selected) {
                                setState(
                                  () => _psaligrafiArtworkLayout = layout,
                                );
                              }
                            },
                          ),
                      ],
                      if (_mode == GalleryDisplayMode.psaligrafiAdaptive) ...[
                        const SizedBox(width: 8),
                        Text(
                          'Cusp Morph (${_comparisonElement.displayName} → ${_nextZodiacQuality(_comparisonElement).displayName}): ',
                          style: GoogleFonts.outfit(
                            color: Colors.white70,
                            fontSize: 13,
                          ),
                        ),
                        SizedBox(
                          width: 150,
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 3,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 6,
                              ),
                              overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 12,
                              ),
                            ),
                            child: Slider(
                              value: _morphSlider,
                              onChanged: (v) {
                                setState(() => _morphSlider = v);
                              },
                            ),
                          ),
                        ),
                      ],
                      if (_mode == GalleryDisplayMode.diurnalSunCycle) ...[
                        const SizedBox(width: 8),
                        Text(
                          'Style: ',
                          style: GoogleFonts.outfit(
                            color: Colors.white70,
                            fontSize: 13,
                          ),
                        ),
                        for (final (usePsaligrafi, label) in const [
                          (true, 'Psaligrafi'),
                          (false, 'Legacy Frame'),
                        ])
                          ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            label: Text(
                              label,
                              style: GoogleFonts.outfit(fontSize: 11),
                            ),
                            selected: _diurnalUsePsaligrafi == usePsaligrafi,
                            onSelected: (selected) {
                              if (selected) {
                                setState(
                                  () => _diurnalUsePsaligrafi = usePsaligrafi,
                                );
                              }
                            },
                          ),
                      ],
                    ],
                  )
                else
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Texture Style: ',
                        style: GoogleFonts.outfit(
                          color: Colors.white70,
                          fontSize: 13,
                        ),
                      ),
                      for (final style in WatercolorTextureStyle.values)
                        ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            style.name.toUpperCase(),
                            style: GoogleFonts.outfit(fontSize: 11),
                          ),
                          selected: _activeTextureStyle == style,
                          onSelected: (selected) {
                            if (selected) {
                              setState(() => _activeTextureStyle = style);
                            }
                          },
                        ),
                    ],
                  ),
              ],
            ),
          ),

          // Main Viewport
          Expanded(
            child: _mode == GalleryDisplayMode.psaligrafiAdaptive
                ? SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 16,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        PsaligrafiShadowboxCard(
                          info: _buildInfo(
                            quality: _comparisonElement,
                            message: '',
                            morphProgress: _morphSlider,
                          ),
                          selectedTime:
                              diurnalVariants[_selectedDiurnalIndex].$1,
                          artworkLayout: _psaligrafiArtworkLayout,
                        ),
                        const SizedBox(height: 20),
                        for (final item in elementCards)
                          if (item.$2.quality != _comparisonElement) ...[
                            PsaligrafiShadowboxCard(
                              info: item.$2,
                              selectedTime:
                                  diurnalVariants[_selectedDiurnalIndex].$1,
                              artworkLayout: _psaligrafiArtworkLayout,
                            ),
                            const SizedBox(height: 16),
                          ],
                      ],
                    ),
                  )
                : (_mode == GalleryDisplayMode.diurnalSunCycle &&
                      _diurnalUsePsaligrafi)
                ? SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 16,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final item in diurnalVariants) ...[
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              '${item.$2} — ${item.$3}',
                              style: GoogleFonts.outfit(
                                color: Colors.white70,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          PsaligrafiShadowboxCard(
                            info: _buildInfo(
                              quality: _comparisonElement,
                              message: '',
                            ),
                            selectedTime: item.$1,
                            artworkLayout: _psaligrafiArtworkLayout,
                          ),
                          const SizedBox(height: 16),
                        ],
                      ],
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      const padV = 12.0;
                      const padH = 16.0;
                      const gap = 16.0;

                      final availH =
                          (constraints.maxHeight.isFinite
                              ? constraints.maxHeight
                              : 800.0) -
                          padV * 2;
                      final availW =
                          (constraints.maxWidth.isFinite
                              ? constraints.maxWidth
                              : 800.0) -
                          padH * 2;
                      final hasCaptions =
                          _mode == GalleryDisplayMode.textureComparison ||
                          _mode == GalleryDisplayMode.diurnalSunCycle;

                      // Subtract height for badge caption if in texture comparison or diurnal mode
                      final captionHeight = hasCaptions ? 40.0 : 0.0;
                      final rawHeight = (((availH - gap) / 2) - captionHeight)
                          .clamp(200.0, 350.0);
                      final maxCardW = ((availW - gap) / 2).clamp(160.0, 360.0);
                      final targetCardWidth = math.min(
                        rawHeight / 1.05,
                        maxCardW,
                      );
                      final targetCardHeight = targetCardWidth * 1.05;

                      final infoForElement = _buildInfo(
                        quality: _comparisonElement,
                        message: '',
                      );

                      Widget buildCardItem(int index) {
                        final Widget card;
                        String title;
                        String subtitle;

                        if (_mode == GalleryDisplayMode.diurnalSunCycle) {
                          final item = diurnalVariants[index];
                          card = PlantQualityCard(
                            info: infoForElement,
                            selectedTime: item.$1,
                            animate: _animate,
                            textureStyle: _activeTextureStyle,
                          );
                          title = item.$2;
                          subtitle = item.$3;
                        } else if (_mode ==
                            GalleryDisplayMode.textureComparison) {
                          final variant = textureVariants[index];
                          card = PlantQualityCard(
                            info: infoForElement,
                            selectedTime: now,
                            animate: _animate,
                            textureStyle: variant.$1,
                          );
                          title = variant.$2;
                          subtitle = variant.$3;
                        } else {
                          final item = elementCards[index];
                          card = PlantQualityCard(
                            info: item.$2,
                            selectedTime: now,
                            animate: _animate,
                            textureStyle: _activeTextureStyle,
                          );
                          title = item.$1;
                          subtitle = item.$2.message;
                        }

                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: targetCardWidth,
                              height: targetCardHeight,
                              child: card,
                            ),
                            if (hasCaptions) ...[
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.12),
                                  ),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      title,
                                      style: GoogleFonts.outfit(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      subtitle,
                                      style: GoogleFonts.outfit(
                                        color: Colors.white60,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        );
                      }

                      return SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(
                          horizontal: padH,
                          vertical: padV,
                        ),
                        child: Center(
                          child: SizedBox(
                            width: targetCardWidth * 2 + gap,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    buildCardItem(0),
                                    const SizedBox(width: gap),
                                    buildCardItem(1),
                                  ],
                                ),
                                const SizedBox(height: gap),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    buildCardItem(2),
                                    const SizedBox(width: gap),
                                    buildCardItem(3),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
