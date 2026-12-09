import 'dart:async';

import 'package:flutter/foundation.dart';

/// 消息类型：决定图标与左侧竖条颜色。
enum ToastKind { info, success, warning, error }

/// 右下角的一条消息。
///
/// [groupKey] 用于「同一类提示只占一格」：连续保存多张图时替换文案
/// 而不是堆一串（见 [ToastController.show]）。
class ToastMessage {
  ToastMessage({
    required this.id,
    required this.text,
    required this.kind,
    required this.duration,
    this.detail,
    this.actionLabel,
    this.onAction,
    this.groupKey,
  });

  final int id;

  /// 主文案（聚合时会被替换）
  String text;

  /// 次要文案（文件名、目录…）
  String? detail;

  final ToastKind kind;
  final Duration duration;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? groupKey;

  /// 正在退场：先 140ms 淡出，再从列表移除
  bool leaving = false;
}

/// 全局右下角消息队列。
///
/// 规则：
/// - 同屏最多 [maxVisible] 条，其余排队（新的在下）
/// - 默认 3s 自动消失；**鼠标悬停暂停**，移开重新计时
/// - 点击消息立即关闭；带 action 时按钮可点
/// - 同 [groupKey] 的可见消息被替换而不是追加
class ToastController extends ChangeNotifier {
  static const int maxVisible = 3;
  static const Duration exitDuration = Duration(milliseconds: 140);
  static const int _maxQueued = 20;

  final List<ToastMessage> _visible = [];
  final List<ToastMessage> _queue = [];
  final Map<int, Timer> _timers = {};

  int _seq = 0;

  /// dispose 后仍可能有退场 Timer 在跑，统一用 [_notify] 兜住
  bool _disposed = false;

  /// 当前同屏显示的消息（只读）
  List<ToastMessage> get visible => List.unmodifiable(_visible);

  int get queueLength => _queue.length;

  void show(
    String text, {
    ToastKind kind = ToastKind.info,
    Duration duration = const Duration(seconds: 3),
    String? detail,
    String? actionLabel,
    VoidCallback? onAction,
    String? groupKey,
  }) {
    // 同组消息：替换文案并重新计时，不再堆一条
    if (groupKey != null) {
      for (final message in _visible) {
        if (message.groupKey == groupKey && !message.leaving) {
          message.text = text;
          message.detail = detail;
          _startTimer(message);
          _notify();
          return;
        }
      }
    }

    final message = ToastMessage(
      id: _seq++,
      text: text,
      detail: detail,
      kind: kind,
      duration: duration,
      actionLabel: actionLabel,
      onAction: onAction,
      groupKey: groupKey,
    );

    if (_visible.length < maxVisible) {
      _visible.add(message);
      _startTimer(message);
    } else {
      _queue.add(message);
      if (_queue.length > _maxQueued) _queue.removeAt(0);
    }
    _notify();
  }

  /// 立即关闭一条（淡出 140ms 后移除）。
  void dismiss(int id) {
    final index = _visible.indexWhere((m) => m.id == id);
    if (index < 0) return;
    final message = _visible[index];
    if (message.leaving) return;
    _timers.remove(message.id)?.cancel();
    message.leaving = true;
    _notify();
    Timer(exitDuration, () {
      _visible.remove(message);
      _promoteQueued();
      _notify();
    });
  }

  /// 鼠标悬停暂停倒计时；移开重新开始。
  void setHovered(int id, bool hovered) {
    final index = _visible.indexWhere((m) => m.id == id);
    if (index < 0) return;
    final message = _visible[index];
    if (message.leaving) return;
    if (hovered) {
      _timers.remove(message.id)?.cancel();
    } else {
      _startTimer(message);
    }
  }

  void clear() {
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    _visible.clear();
    _queue.clear();
    _notify();
  }

  void _promoteQueued() {
    while (_visible.length < maxVisible && _queue.isNotEmpty) {
      final next = _queue.removeAt(0);
      _visible.add(next);
      _startTimer(next);
    }
  }

  void _startTimer(ToastMessage message) {
    _timers.remove(message.id)?.cancel();
    _timers[message.id] = Timer(message.duration, () {
      dismiss(message.id);
    });
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    super.dispose();
  }
}
