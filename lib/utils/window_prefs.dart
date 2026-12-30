import 'dart:ui';

import 'package:shared_preferences/shared_preferences.dart';

/// 窗口宽度在 prefs 里的键
const String windowWidthPrefsKey = 'window_width';

/// 窗口高度在 prefs 里的键
const String windowHeightPrefsKey = 'window_height';

/// 默认窗口尺寸（与原先写死的 700×600 保持一致）
const Size defaultWindowSize = Size(700, 600);

/// 窗口最小尺寸，避免过小导致布局不可用
const Size minWindowSize = Size(700, 600);

/// 读取上次退出时保存的窗口尺寸；缺失 / 非法 / 小于最小尺寸时返回 null
Size? loadWindowSize(SharedPreferences prefs) {
  final width = prefs.getDouble(windowWidthPrefsKey);
  final height = prefs.getDouble(windowHeightPrefsKey);
  if (width == null || height == null) return null;
  if (!width.isFinite || !height.isFinite) return null;
  if (width < minWindowSize.width || height < minWindowSize.height) return null;
  return Size(width, height);
}

/// 持久化窗口尺寸
Future<void> saveWindowSize(SharedPreferences prefs, Size size) async {
  if (!size.width.isFinite || !size.height.isFinite) return;
  final width = size.width < minWindowSize.width
      ? minWindowSize.width
      : size.width;
  final height = size.height < minWindowSize.height
      ? minWindowSize.height
      : size.height;
  await prefs.setDouble(windowWidthPrefsKey, width);
  await prefs.setDouble(windowHeightPrefsKey, height);
}
