import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/storage/local_storage.dart';
import '../../core/clipboard/clipboard_manager.dart';
import '../../core/theme/app_theme.dart';

class SettingsNotifier extends Notifier<AppSettings?> {
  @override
  AppSettings? build() {
    _loadSettings();
    return null;
  }

  Future<void> _loadSettings() async {
    await LocalStorage.instance.initialize();
    final settings = await LocalStorage.instance.getSettings();
    AppTheme.accent = _getAccentColor(settings.themeColor);
    state = settings;
  }

  Future<void> updateDeviceName(String name) async {
    if (state == null) return;
    state!.deviceName = name;
    await LocalStorage.instance.saveSettings(state!);
    ref.notifyListeners();
  }

  Future<void> toggleClipboardSync(bool enabled) async {
    if (state == null) return;
    state!.isAutoClipboardSync = enabled;
    await LocalStorage.instance.saveSettings(state!);
    ClipboardManager.instance.setSyncEnabled(enabled);
    ref.notifyListeners();
  }

  Future<void> toggleAutoDownload(bool enabled) async {
    if (state == null) return;
    state!.isAutoDownload = enabled;
    await LocalStorage.instance.saveSettings(state!);
    ref.notifyListeners();
  }

  Future<void> toggleAutoReconnect(bool enabled) async {
    if (state == null) return;
    state!.isAutoReconnect = enabled;
    await LocalStorage.instance.saveSettings(state!);
    ref.notifyListeners();
  }

  Future<void> toggleAutoUpdate(bool enabled) async {
    if (state == null) return;
    state!.isAutoUpdate = enabled;
    await LocalStorage.instance.saveSettings(state!);
    ref.notifyListeners();
  }

  Future<void> updateDownloadDirectory(String path, {bool configured = true}) async {
    if (state == null) return;
    state!.downloadDirectory = path;
    state!.isDownloadDirectoryConfigured = configured;
    await LocalStorage.instance.saveSettings(state!);
    ref.notifyListeners();
  }

  Future<void> updateUpdateChannel(String owner, String repo) async {
    if (state == null) return;
    state!.updateOwner = owner;
    state!.updateRepo = repo;
    await LocalStorage.instance.saveSettings(state!);
    ref.notifyListeners();
  }

  Future<void> updateThemeColor(String name) async {
    if (state == null) return;
    state!.themeColor = name;
    await LocalStorage.instance.saveSettings(state!);
    AppTheme.accent = _getAccentColor(name);
    ref.notifyListeners();
  }

  Color _getAccentColor(String name) {
    switch (name) {
      case 'cyan': return const Color(0xFF00E5FF);
      case 'green': return const Color(0xFF39FF14);
      case 'pink': return const Color(0xFFFF007F);
      case 'orange': return const Color(0xFFFF9F00);
      case 'purple':
      default:
        return const Color(0xFF7C6BFF);
    }
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings?>(
  SettingsNotifier.new,
);

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    _loadTheme();
    return ThemeMode.light; // Default to light mode
  }

  Future<void> _loadTheme() async {
    final settings = await LocalStorage.instance.getSettings();
    state = settings.isDarkMode ? ThemeMode.dark : ThemeMode.light;
  }

  Future<void> toggleTheme() async {
    final settings = await LocalStorage.instance.getSettings();
    final newMode = !settings.isDarkMode;
    settings.isDarkMode = newMode;
    await LocalStorage.instance.saveSettings(settings);
    state = newMode ? ThemeMode.dark : ThemeMode.light;
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);
