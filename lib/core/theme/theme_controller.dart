import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/constants.dart';

/// App-wide light/dark theme controller persisted in SharedPreferences.
class ThemeController extends ValueNotifier<ThemeMode> {
  static final ThemeController instance = ThemeController._internal();

  ThemeController._internal() : super(ThemeMode.dark);

  bool _initialized = false;

  /// True when the active theme is dark mode.
  bool get isDark => value != ThemeMode.light;

  /// Loads the saved theme preference from SharedPreferences.
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(AppConstants.prefThemeMode);
      if (saved == 'light') {
        value = ThemeMode.light;
      } else {
        value = ThemeMode.dark;
      }
    } catch (_) {
      // Fallback to dark mode if prefs are unavailable in isolated tests
    }
  }

  /// Toggles between Dark and Light modes and forces all mounted screens to repaint.
  Future<void> toggleTheme() async {
    await setThemeMode(isDark ? ThemeMode.light : ThemeMode.dark);
  }

  /// Sets an explicit [ThemeMode], persists it, and notifies mounted elements.
  Future<void> setThemeMode(ThemeMode mode) async {
    if (value != mode) {
      value = mode;
      _markAllMountedElementsDirty();
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        AppConstants.prefThemeMode,
        mode == ThemeMode.light ? 'light' : 'dark',
      );
    } catch (_) {}
  }

  void _markAllMountedElementsDirty() {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return;
    void visitor(Element element) {
      element.markNeedsBuild();
      element.visitChildren(visitor);
    }

    root.visitChildren(visitor);
  }
}

