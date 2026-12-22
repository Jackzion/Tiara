import 'package:flutter/material.dart';
import 'package:movies/ui/theme/archive_tokens.dart';
import 'package:movies/ui/widgets/archive/archive_ui.dart';

/// 档案式页签：等宽小字选项 + 选中项底部墨线，整体压在一条发丝线上。
///
/// 只负责「选择」，内容由调用方按 `selectedIndex` 决定；适合详情页里
/// 角色 / 短评 / 制作人员这类并列区块。
class ArchiveTabBar extends StatelessWidget {
  const ArchiveTabBar({
    super.key,
    required this.tabs,
    required this.selectedIndex,
    required this.onChanged,
  });

  /// 页签文案（按顺序）
  final List<String> tabs;

  final int selectedIndex;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 窄屏 / 大字号时页签放不下可横向滚动，不溢出
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < tabs.length; i++) ...[
                if (i > 0) const SizedBox(width: 26),
                _Tab(
                  label: tabs[i],
                  selected: i == selectedIndex,
                  onTap: () => onChanged(i),
                ),
              ],
            ],
          ),
        ),
        const ArchiveDivider(),
      ],
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          hoverColor: tone.raisedHigh,
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          child: IntrinsicWidth(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 8),
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    style: ArchiveType.body.copyWith(
                      fontSize: 13.5,
                      height: 1.2,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? tone.ink : tone.muted,
                    ),
                  ),
                ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                  height: 2,
                  color: selected ? tone.ink : Colors.transparent,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
