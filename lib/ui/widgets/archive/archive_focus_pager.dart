import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:movies/ui/theme/archive_tokens.dart';
import 'package:movies/ui/widgets/archive/archive_ui.dart';

/// 景深聚焦分页器。
///
/// 当前页居中、字号最大、墨色最深；向两侧按距离缩小、变淡并轻微虚化，
/// 像镜头对焦在当前页。悬停非当前页时该页平滑放大到当前页大小并变深，
/// 移出后弹回。翻页时整条数字带平移，当前页滑到中央。
class ArchiveFocusPager extends StatefulWidget {
  const ArchiveFocusPager({
    super.key,
    required this.page,
    required this.totalPages,
    required this.onPageChanged,
    this.onCurrentTap,
    this.totalEntries,
    this.maxRadius = 3,
  });

  /// 当前页（0 起）
  final int page;

  /// 总页数（>= 1）
  final int totalPages;

  final ValueChanged<int> onPageChanged;

  /// 点当前页码（本来无操作）时的回调，供外层做切栏等交互
  final VoidCallback? onCurrentTap;

  /// 右侧总条数（窄屏自动隐藏）
  final int? totalEntries;

  /// 焦点两侧最多显示几个页码
  final int maxRadius;

  @override
  State<ArchiveFocusPager> createState() => _ArchiveFocusPagerState();
}

class _ArchiveFocusPagerState extends State<ArchiveFocusPager> {
  static const _slot = 40.0;
  static const _height = 44.0;
  static const _navWidth = 46.0;
  static const _gap = 8.0;
  static const _totalWidth = 104.0;
  static const _totalGap = 12.0;
  static const _slide = Duration(milliseconds: 320);

  /// 鼠标当前悬停的页码（null = 在数字带外）
  int? _hoverPage;

  int get _pages => widget.totalPages < 1 ? 1 : widget.totalPages;
  int get _current => widget.page.clamp(0, _pages - 1);

  void _select(int index) {
    if (index < 0 || index >= _pages) return;
    if (index == _current) {
      widget.onCurrentTap?.call();
      return;
    }
    widget.onPageChanged(index);
  }

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final showTotal =
            widget.totalEntries != null && constraints.maxWidth >= 420;
        final totalSpace = showTotal ? _totalWidth + _totalGap : 0.0;
        final stripWidth = math.max(
          0.0,
          constraints.maxWidth - _navWidth * 2 - _gap * 2 - totalSpace,
        );
        final radius = ((stripWidth / _slot - 1) / 2)
            .floor()
            .clamp(1, widget.maxRadius);
        final centerX = stripWidth / 2;

        final first = math.max(0, _current - radius - 1);
        final last = math.min(_pages - 1, _current + radius + 1);

        return SizedBox(
          height: _height,
          child: Row(
            children: [
              _navButton(
                tone,
                label: 'PREV',
                enabled: _current > 0,
                onTap: () => _select(_current - 1),
              ),
              const SizedBox(width: _gap),
              SizedBox(
                width: stripWidth,
                height: _height,
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  // 整条带统一追踪 hover：比给每个数字挂 MouseRegion 稳定，
                  // 数字本身放大/重排时不会反复触发 enter/exit。
                  onPointerHover: (event) {
                    final raw =
                        _current +
                        ((event.localPosition.dx - centerX) / _slot).round();
                    final hovered = raw >= first && raw <= last ? raw : null;
                    if (hovered != _hoverPage) {
                      setState(() => _hoverPage = hovered);
                    }
                  },
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    onExit: (_) {
                      if (_hoverPage != null) {
                        setState(() => _hoverPage = null);
                      }
                    },
                    child: ClipRect(
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          for (var index = first; index <= last; index++)
                            AnimatedPositioned(
                              key: ValueKey(index),
                              duration: _slide,
                              curve: Curves.easeOutCubic,
                              left:
                                  centerX +
                                  (index - _current) * _slot -
                                  _slot / 2,
                              top: 0,
                              width: _slot,
                              height: _height,
                              child: _FocusNumber(
                                index: index,
                                current: _current,
                                hovered: _hoverPage == index,
                                onTap: () => _select(index),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: _gap),
              _navButton(
                tone,
                label: 'NEXT',
                enabled: _current < _pages - 1,
                onTap: () => _select(_current + 1),
              ),
              if (showTotal) ...[
                const SizedBox(width: _totalGap),
                SizedBox(
                  width: _totalWidth,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: ArchiveCode('${widget.totalEntries} ENTRIES'),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _navButton(
    ArchiveTone tone, {
    required String label,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return SizedBox(
      width: _navWidth,
      height: _height,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(ArchiveGeometry.coverRadius),
          hoverColor: tone.raisedHigh,
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          child: Center(
            child: Text(
              label,
              style: ArchiveType.code.copyWith(
                fontSize: 9,
                letterSpacing: 0.6,
                color: enabled ? tone.muted : tone.hairline,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 单个页码：按与当前页的距离推导字号 / 透明度 / 虚化，
/// 悬停时目标距离变为 0，用 easeOutBack 做有弹性的放大。
class _FocusNumber extends StatelessWidget {
  const _FocusNumber({
    required this.index,
    required this.current,
    required this.hovered,
    required this.onTap,
  });

  final int index;
  final int current;
  final bool hovered;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    final distance = (index - current).abs().toDouble();
    final target = hovered ? 0.0 : distance;
    final isCurrent = distance == 0;

    return Semantics(
      button: true,
      selected: isCurrent,
      label: '第 ${index + 1} 页',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: TweenAnimationBuilder<double>(
            // begin 在首帧等于终点（不播放入场）；后续目标变化时
            // 框架会从当前值继续，不会跳变。
            tween: Tween<double>(begin: target, end: target),
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutBack,
            builder: (context, value, child) {
              // 允许轻微负值，让 easeOutBack 的过冲变成一次「弹一下」
              final v = value.clamp(-0.35, 4.0);
              final fontSize = 20 - v * 2.7;
              final opacity = (1 - v * 0.22).clamp(0.10, 1.0);
              final blur = v <= 1 ? 0.0 : math.min(0.9, (v - 1) * 0.3);
              final weight = FontWeight.lerp(
                FontWeight.w500,
                FontWeight.w700,
                (1 - v / 2).clamp(0.0, 1.0),
              );

              return ImageFiltered(
                imageFilter: ui.ImageFilter.blur(
                  sigmaX: blur,
                  sigmaY: blur,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _label(index),
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    style: ArchiveType.code.copyWith(
                      fontSize: fontSize,
                      height: 1,
                      letterSpacing: 0.4,
                      fontWeight: weight,
                      color: tone.ink.withValues(alpha: opacity),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  String _label(int index) {
    final page = index + 1;
    return page < 100 ? page.toString().padLeft(2, '0') : '$page';
  }
}
