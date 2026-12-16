import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movies/providers.dart';

/// 主题模式（浅色 / 深色）在 prefs 里的键
const String themeModePrefsKey = 'theme_mode';

/// 启动时从 prefs 读到的初始值（`main()` 里 override）；默认浅色。
final themeModeSeedProvider = Provider<ThemeMode>((ref) => ThemeMode.light);

/// 主题模式：设置页切换，prefs 持久化。
///
/// 不用 codegen（普通 NotifierProvider），避免为一个小状态多跑一次
/// build_runner；初始值由 [themeModeSeedProvider] 注入，避免首帧闪烁。
final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ref.watch(themeModeSeedProvider);

  Future<void> setMode(ThemeMode mode) async {
    if (state == mode) return;
    state = mode;
    try {
      final prefs = await ref.read(prefsProvider.future);
      await prefs.setString(themeModePrefsKey, mode.name);
    } catch (_) {
      // 持久化失败不影响本次切换
    }
  }

  /// 浅色 ↔ 深色
  Future<void> toggle() =>
      setMode(state == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark);
}

/// 解析 prefs 里存的模式串；缺省 / 非法值回退浅色
ThemeMode parseThemeMode(String? raw) {
  switch (raw) {
    case 'dark':
      return ThemeMode.dark;
    case 'light':
    default:
      return ThemeMode.light;
  }
}
