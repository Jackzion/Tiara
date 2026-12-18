import 'package:flutter/material.dart';
import 'package:movies/ui/theme/archive_tokens.dart';

/// 极简线条风格的数字翻页按钮：`[左竖线] [数字] [右竖线]`。
///
/// 无底色、无外边框、无圆角、无阴影、无水波纹；按钮轮廓直接融入页面背景。
/// 默认只显示右侧分隔竖线，hover / 选中时左侧竖线淡入，形成轻微括号感。
/// 左侧竖线槽位恒定占宽，显隐不会让数字左右跳动。
class ArchiveNumberPagerButton extends StatefulWidget {
  const ArchiveNumberPagerButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.height = 28,
    this.width = 6,
  });

  /// 按钮文字（通常是话数 / 页码，如 `1`、`12`）。
  final String label;

  /// 是否选中：数字提亮加粗，左右竖线加深加粗。
  final bool selected;

  /// 数字与左右竖线之间的基础水平间隔。
  final double width;

  /// 点击回调；为 null 时禁用：置灰且不响应 hover / 点击。
  final VoidCallback? onTap;

  /// 按钮固定高度。
  final double height;

  @override
  State<ArchiveNumberPagerButton> createState() =>
      _ArchiveNumberPagerButtonState();
}

class _ArchiveNumberPagerButtonState extends State<ArchiveNumberPagerButton> {
  static const _duration = Duration(milliseconds: 140);
  static const _curve = Curves.easeOutCubic;
  static const _lineHeight = 16.0;

  /// 左右竖线的固定槽位宽度：容纳最大线宽（2.4）且始终占位。
  static const _lineSlotWidth = 3.0;

  bool _hovered = false;

  bool get _enabled => widget.onTap != null;

  double get _leftWidth {
    if (!_enabled) return 0;
    if (widget.selected) return _hovered ? 2.4 : 2.2;
    if (_hovered) return 1.5;
    return 0;
  }

  double get _rightWidth {
    if (!_enabled) return 1.0;
    if (widget.selected) return _hovered ? 2.4 : 2.2;
    if (_hovered) return 1.5;
    return 1.0;
  }

  double get _leftAlpha {
    if (!_enabled) return 0;
    if (widget.selected) return _hovered ? 1.0 : 0.85;
    if (_hovered) return 0.65;
    return 0;
  }

  double get _rightAlpha {
    if (!_enabled) return 0.12;
    if (widget.selected) return _hovered ? 1.0 : 0.85;
    if (_hovered) return 0.65;
    return 0.22;
  }

  double get _horizontalPadding {
    if (!_enabled) return widget.width;
    if (widget.selected) return widget.width + 2;
    if (_hovered) return widget.width + 1;
    return widget.width;
  }

  void _setHovered(bool value) {
    if (!_enabled || _hovered == value) return;
    setState(() => _hovered = value);
  }

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    final active = _enabled && (_hovered || widget.selected);
    final textColor = !_enabled
        ? tone.muted.withValues(alpha: 0.38)
        : active
        ? tone.ink
        : tone.muted;
    final fontWeight = widget.selected ? FontWeight.w700 : FontWeight.w500;

    return Semantics(
      button: true,
      enabled: _enabled,
      selected: widget.selected,
      label: '第 ${widget.label} 集',
      child: MouseRegion(
        cursor: _enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => _setHovered(true),
        onExit: (_) => _setHovered(false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: SizedBox(
            height: widget.height,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _buildLine(tone: tone, width: _leftWidth, alpha: _leftAlpha),
                AnimatedContainer(
                  duration: _duration,
                  curve: _curve,
                  padding: EdgeInsets.symmetric(horizontal: _horizontalPadding),
                  child: AnimatedDefaultTextStyle(
                    duration: _duration,
                    curve: _curve,
                    style: ArchiveType.code.copyWith(
                      fontSize: 12,
                      height: 1.0,
                      letterSpacing: 0.4,
                      fontWeight: fontWeight,
                      color: textColor,
                    ),
                    child: Text(widget.label, maxLines: 1, softWrap: false),
                  ),
                ),
                _buildLine(tone: tone, width: _rightWidth, alpha: _rightAlpha),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 固定槽位 + 内部动画竖线：槽位宽度不变，线宽在槽位内伸缩。
  Widget _buildLine({
    required ArchiveTone tone,
    required double width,
    required double alpha,
  }) {
    return SizedBox(
      width: _lineSlotWidth,
      height: _lineHeight,
      child: Center(
        child: AnimatedContainer(
          duration: _duration,
          curve: _curve,
          width: width,
          height: _lineHeight,
          color: tone.ink.withValues(alpha: alpha),
        ),
      ),
    );
  }
}

/// 内容翻页条：`A │ B │ C │ …`，自动换行。
class ArchiveContentPager extends StatelessWidget {
  const ArchiveContentPager({
    super.key,
    required this.items,
    this.selectedIndex,
    this.onTap,
    this.height = 28,
    this.spacing = 4,
    this.runSpacing = 2,
    this.width = 6,
  });

  /// 每一项的显示文本，顺序即按钮顺序。
  final List<String> items;

  /// 数字/文字与左右竖线之间的基础水平间隔。
  final double width;

  /// 当前选中项（0-based）；null 表示无选中。
  final int? selectedIndex;

  /// 点击某一项的回调；为 null 时整组禁用。
  final void Function(int index)? onTap;

  final double height;
  final double spacing;
  final double runSpacing;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: spacing,
      runSpacing: runSpacing,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (var i = 0; i < items.length; i++)
          ArchiveNumberPagerButton(
            label: items[i],
            selected: selectedIndex == i,
            onTap: onTap == null ? null : () => onTap!(i),
            height: height,
            width: width,
          ),
      ],
    );
  }
}
