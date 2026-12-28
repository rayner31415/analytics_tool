import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;

/// Controls the active [ThemeMode], default background image (built-in asset
/// or user-uploaded custom image persisted in `localStorage`), and dynamic
/// [ColorScheme] derived from the selected image.
class ThemeController extends ChangeNotifier {
  ThemeController({
    ThemeMode? initialMode,
    String initialBackgroundImage = 'assets/images/bg21.jpg',
  })  : _themeMode = initialMode ?? _detectSystemThemeMode(),
        _backgroundImagePath = initialBackgroundImage;

  static ThemeMode _detectSystemThemeMode() {
    try {
      final prefersDark =
          web.window.matchMedia('(prefers-color-scheme: dark)').matches;
      return prefersDark ? ThemeMode.dark : ThemeMode.light;
    } catch (_) {
      return ThemeMode.light;
    }
  }

  static const String _prefAssetKey = 'app_default_bg_asset';
  static const String _prefCustomKey = 'app_default_bg_custom';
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

  Uint8List? _customBackgroundBytes;
  Uint8List? get customBackgroundBytes => _customBackgroundBytes;

  bool get isCustomBackground => _customBackgroundBytes != null;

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

  /// Loads all image assets under `assets/images/`, restores the user's saved
  /// default background (custom upload or built-in asset), and extracts colors.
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
    } catch (_) {
      // Fallback to the configured default if manifest loading fails.
    }

    // Restore saved default preference from browser localStorage.
    try {
      final savedCustom = web.window.localStorage.getItem(_prefCustomKey);
      if (savedCustom != null && savedCustom.isNotEmpty) {
        final rawB64 = savedCustom.contains(',')
            ? savedCustom.split(',').last
            : savedCustom;
        _customBackgroundBytes = base64Decode(rawB64);
        notifyListeners();
        await _extractColorsFromProvider(
          MemoryImage(_customBackgroundBytes!),
          token: 'custom',
        );
        return;
      }

      final savedAsset = web.window.localStorage.getItem(_prefAssetKey);
      if (savedAsset != null &&
          savedAsset.isNotEmpty &&
          (_availableBackgrounds.isEmpty ||
              _availableBackgrounds.contains(savedAsset))) {
        _backgroundImagePath = savedAsset;
      } else if (_availableBackgrounds.isNotEmpty &&
          !_availableBackgrounds.contains(_backgroundImagePath)) {
        _backgroundImagePath = _availableBackgrounds.first;
      }
    } catch (_) {}

    notifyListeners();
    await _extractColorsFor(_backgroundImagePath);
  }

  /// Updates the active background to a built-in asset and persists it as default.
  Future<void> setBackgroundImage(String assetPath) async {
    if (_customBackgroundBytes == null &&
        _backgroundImagePath == assetPath &&
        _lightColorScheme != null &&
        _darkColorScheme != null) {
      return;
    }

    _customBackgroundBytes = null;
    _backgroundImagePath = assetPath;
    try {
      web.window.localStorage.removeItem(_prefCustomKey);
      web.window.localStorage.setItem(_prefAssetKey, assetPath);
    } catch (_) {}
    notifyListeners();

    await _extractColorsFor(assetPath);
  }

  /// Saves a user-uploaded custom image as the default background and extracts
  /// Light/Dark Material color schemes from it.
  Future<void> setCustomBackground(
    Uint8List bytes, {
    required String mimeType,
  }) async {
    _customBackgroundBytes = bytes;
    try {
      final dataUrl = 'data:$mimeType;base64,${base64Encode(bytes)}';
      web.window.localStorage.setItem(_prefCustomKey, dataUrl);
      web.window.localStorage.removeItem(_prefAssetKey);
    } catch (_) {}
    notifyListeners();

    await _extractColorsFromProvider(MemoryImage(bytes), token: 'custom');
  }

  Future<void> _extractColorsFor(String assetPath) async {
    await _extractColorsFromProvider(AssetImage(assetPath), token: assetPath);
  }

  Future<void> _extractColorsFromProvider(
    ImageProvider provider, {
    required String token,
  }) async {
    _isExtractingColors = true;
    notifyListeners();

    try {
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

      final currentToken =
          _customBackgroundBytes != null ? 'custom' : _backgroundImagePath;
      if (currentToken != token) return;

      _lightColorScheme = results[0];
      _darkColorScheme = results[1];
    } catch (_) {
      // Keep existing/default schemes if extraction fails.
    } finally {
      final currentToken =
          _customBackgroundBytes != null ? 'custom' : _backgroundImagePath;
      if (currentToken == token) {
        _isExtractingColors = false;
        notifyListeners();
      }
    }
  }
}
