import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Coordinates cache invalidation and repaints for [CustomPainter]s that cache
/// laid-out [TextPainter] instances when system or web fallback fonts finish loading.
///
/// On Flutter Web (CanvasKit/SkWasm), fallback fonts such as `Noto Color Emoji`
/// and `Noto Sans Symbols`, as well as Google Fonts, load asynchronously after
/// the first frame and notify [PaintingBinding.systemFonts]. Any static
/// [TextPainter] cache must clear and repaint on that notification, or glyphs
/// laid out on the first frame stay frozen as missing-glyph tofu boxes or
/// fallback typefaces.
abstract final class SystemFontCache {
  static int _epoch = 0;
  static Listenable? _attachedSystemFonts;

  /// Monotonically increasing version incremented each time
  /// [PaintingBinding.systemFonts] notifies listeners.
  static int get epoch => _epoch;

  /// Returns [PaintingBinding.systemFonts] and ensures the internal epoch
  /// listener is attached once.
  ///
  /// Must be called after [PaintingBinding] has been initialized (for example,
  /// from a widget's `build` method or state object).
  static Listenable get repaintListenable {
    final systemFonts = PaintingBinding.instance.systemFonts;
    if (!identical(_attachedSystemFonts, systemFonts)) {
      _attachedSystemFonts?.removeListener(_handleSystemFontsChanged);
      systemFonts.addListener(_handleSystemFontsChanged);
      _attachedSystemFonts = systemFonts;
    }
    return systemFonts;
  }

  static void _handleSystemFontsChanged() {
    _epoch++;
  }
}
