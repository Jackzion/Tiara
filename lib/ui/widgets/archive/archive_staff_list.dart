import 'package:flutter/material.dart';
import 'package:movies/ui/theme/archive_tokens.dart';
import 'package:movies/ui/widgets/archive/archive_ui.dart';

/// 制作人员条目：职位（relation）+ 人名，与数据模型解耦。
@immutable
class ArchiveStaffEntry {
  const ArchiveStaffEntry({required this.relation, required this.name});

  /// 职位，如「导演」「系列构成」「原画」
  final String relation;

  final String name;
}

/// 档案式制作人员名单：按职位分组，左列职位、右列人名。
///
/// 长名单（动画条目常有几十个职位、几百人）默认只展开前
/// [visibleGroups] 组，其余用「展开全部」放出，避免详情页被拉成
/// 一面人名墙。调用方负责按主次排好序。
class ArchiveStaffList extends StatefulWidget {
  const ArchiveStaffList({
    super.key,
    required this.staff,
    this.visibleGroups = 10,
  });

  final List<ArchiveStaffEntry> staff;

  /// 折叠时显示的职位组数
  final int visibleGroups;

  @override
  State<ArchiveStaffList> createState() => _ArchiveStaffListState();
}

class _ArchiveStaffListState extends State<ArchiveStaffList> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    final groups = _grouped();
    final collapsed = !_expanded && groups.length > widget.visibleGroups;
    final Iterable<({String relation, List<String> names})> visible = collapsed
        ? groups.take(widget.visibleGroups)
        : groups;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const ArchiveCode('PRODUCTION'),
            const Spacer(),
            ArchiveCode('${widget.staff.length} PEOPLE'),
          ],
        ),
        const SizedBox(height: 10),
        const ArchiveDivider(),
        for (final group in visible) _buildGroupRow(tone, group),
        if (collapsed) ...[
          const SizedBox(height: 6),
          ArchiveTextButton(
            onPressed: () => setState(() => _expanded = true),
            icon: Icons.expand_more_rounded,
            child: Text('展开全部 ${groups.length} 组'),
          ),
        ],
      ],
    );
  }

  /// 按职位合并（保持调用方给的顺序），空职位归到「其他」。
  List<({String relation, List<String> names})> _grouped() {
    final map = <String, List<String>>{};
    for (final entry in widget.staff) {
      final relation = entry.relation.trim();
      map
          .putIfAbsent(relation.isEmpty ? '其他' : relation, () => [])
          .add(entry.name);
    }
    return [
      for (final entry in map.entries)
        (relation: entry.key, names: entry.value),
    ];
  }

  Widget _buildGroupRow(
    ArchiveTone tone,
    ({String relation, List<String> names}) group,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Text(
              group.relation,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: ArchiveType.micro.copyWith(
                fontSize: 11,
                height: 1.6,
                fontWeight: FontWeight.w600,
                color: tone.muted,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              group.names.join(' / '),
              style: ArchiveType.body.copyWith(
                fontSize: 13,
                height: 1.7,
                color: tone.ink.withValues(alpha: 0.86),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
