import 'package:flutter/material.dart';
import 'package:movies/ui/theme/archive_tokens.dart';
import 'package:movies/utils/utils.dart';

class ArchiveSortDrawer<T> extends StatefulWidget {
  const ArchiveSortDrawer({
    super.key,
    required this.selected,
    required this.values,
    required this.labelOf,
    required this.onSelected,
    this.title = '排序',
  });

  final T selected;
  final List<T> values;
  final String Function(T) labelOf;
  final ValueChanged<T> onSelected;
  final String title;

  @override
  State<ArchiveSortDrawer<T>> createState() => _ArchiveSortDrawerState<T>();
}

class _ArchiveSortDrawerState<T> extends State<ArchiveSortDrawer<T>> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    final values = widget.values;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: () => setState(() => _open = !_open),
          borderRadius: BorderRadius.circular(4),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: tone.hairline,
                  width: ArchiveGeometry.hairlineWidth * 2,
                ),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.title,
                  style: ArchiveType.code.copyWith(
                    fontSize: 11,
                    color: tone.muted,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  widget.labelOf(widget.selected),
                  style: ArchiveType.body.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tone.ink,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  _open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  size: 16,
                  color: tone.muted,
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topLeft,
          child: _open
              ? Container(
                  margin: const EdgeInsets.only(top: 6),
                  decoration: BoxDecoration(
                    color: tone.milk,
                    border: Border.all(
                      color: tone.hairline,
                      width: ArchiveGeometry.hairlineWidth,
                    ),
                    borderRadius: BorderRadius.circular(
                      ArchiveGeometry.coverRadius,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < values.length; i++) ...[
                        _drawerItem(tone: tone, index: i + 1, value: values[i]),
                        if (i != values.length - 1)
                          Divider(
                            height: 1,
                            thickness: ArchiveGeometry.hairlineWidth,
                            color: tone.hairline,
                          ),
                      ],
                    ],
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  Widget _drawerItem({
    required ArchiveTone tone,
    required int index,
    required T value,
  }) {
    final active = widget.selected == value;
    return InkWell(
      onTap: () {
        widget.onSelected(value);
        setState(() => _open = false);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        color: active ? tone.raisedHigh : Colors.transparent,
        child: Row(
          children: [
            SizedBox(
              width: 22,
              child: Text(
                index.toString().padLeft(2, '0'),
                style: ArchiveType.code.copyWith(
                  fontSize: 10,
                  color: tone.muted,
                ),
              ),
            ),
            Expanded(
              child: Text(
                widget.labelOf(value),
                style: ArchiveType.body.copyWith(
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                  color: active ? tone.ink : tone.muted,
                ),
              ),
            ),
            if (active)
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: tone.ink,
                  shape: BoxShape.circle,
                ),
              ),
          ],
        ),
      ),
    );
  }
}