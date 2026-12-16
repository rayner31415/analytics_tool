import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Controls the active [ThemeMode], background image, and dynamic [ColorScheme]
/// derived from the selected background image.
class ThemeController extends ChangeNotifier {
  ThemeController({
    ThemeMode initialMode = ThemeMode.light,
    String initialBackgroundImage = 'assets/images/bg21.jpg',
  })  : _themeMode = initialMode,
        _backgroundImagePath = initialBackgroundImage;

  static const List<String> _imageExtensions = [
    '.jpg',
    '.jpeg',
    '.png',
    '.webp',
  ];

  ThemeMode _themeMode;
  ThemeMode get themeMode => _themeMode;

  bool get isDark => _themeMode == ThemeMode.dark;

  String _backgroundImagePath;
  String get backgroundImagePath => _backgroundImagePath;

  List<String> _availableBackgrounds = const [];
  List<String> get availableBackgrounds => _availableBackgrounds;

  ColorScheme? _lightColorScheme;
  ColorScheme? get lightColorScheme => _lightColorScheme;

  ColorScheme? _darkColorScheme;
  ColorScheme? get darkColorScheme => _darkColorScheme;

  bool _isExtractingColors = false;
  bool get isExtractingColors => _isExtractingColors;

  void setThemeMode(ThemeMode mode) {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
  }

  void toggleLightDark() {
    setThemeMode(isDark ? ThemeMode.light : ThemeMode.dark);
  }

  /// Loads all image assets under `assets/images/` from the Flutter [AssetManifest]
  /// and extracts the initial color schemes for the current background.
  Future<void> loadAvailableBackgrounds() async {
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final assets = manifest
          .listAssets()
          .where((key) {
            if (!key.startsWith('assets/images/')) return false;
            final lower = key.toLowerCase();
            return _imageExtensions.any(lower.endsWith);
          })
          .toList()
        ..sort();

      _availableBackgrounds = assets;
      if (_availableBackgrounds.isNotEmpty &&
          !_availableBackgrounds.contains(_backgroundImagePath)) {
        _backgroundImagePath = _availableBackgrounds.first;
      }
      notifyListeners();
    } catch (_) {
      // Fallback to the configured default if manifest loading fails (e.g. in unit tests).
    }

    await _extractColorsFor(_backgroundImagePath);
  }

  /// Updates the active background image and derives Light/Dark [ColorScheme]s
  /// from its palette.
  Future<void> setBackgroundImage(String assetPath) async {
    if (_backgroundImagePath == assetPath &&
        _lightColorScheme != null &&
        _darkColorScheme != null) {
      return;
    }

    _backgroundImagePath = assetPath;
    notifyListeners();

    await _extractColorsFor(assetPath);
  }

  Future<void> _extractColorsFor(String assetPath) async {
    _isExtractingColors = true;
    notifyListeners();

    try {
      final provider = AssetImage(assetPath);
      final results = await Future.wait([
        ColorScheme.fromImageProvider(
          provider: provider,
          brightness: Brightness.light,
        ),
        ColorScheme.fromImageProvider(
          provider: provider,
          brightness: Brightness.dark,
        ),
      ]);

      // Guard against race conditions if the user switched images while extracting.
      if (_backgroundImagePath != assetPath) return;

      _lightColorScheme = results[0];
      _darkColorScheme = results[1];
    } catch (_) {
      // Keep existing/default schemes if extraction fails.
    } finally {
      if (_backgroundImagePath == assetPath) {
        _isExtractingColors = false;
        notifyListeners();
      }
    }
  }
}
