import 'package:flutter/material.dart';
import 'package:movies/data/database/models/gallery_models.dart';
import 'package:movies/ui/theme/archive_tokens.dart';
import 'package:movies/ui/widgets/archive/archive_ui.dart';
import 'package:movies/utils/utils.dart';

/// 图库左栏：搜索 + 按磁盘路径分组的两级树（TIARA / COMIC|NOVEL → 作品 → 话）。
class GallerySourcesRail extends StatelessWidget {
  const GallerySourcesRail({
    super.key,
    required this.queryController,
    required this.onQueryChanged,
    required this.kind,
    required this.onKindChanged,
    required this.works,
    required this.comicCount,
    required this.novelCount,
    required this.selectedWork,
    required this.selectedChapter,
    required this.expandedKeys,
    required this.chaptersOf,
    required this.onToggleWork,
    required this.onSelectWork,
    required this.onSelectChapter,
    required this.rootPath,
    required this.onOpenRoot,
  });

  final TextEditingController queryController;
  final ValueChanged<String> onQueryChanged;

  /// null = 全部
  final GalleryKind? kind;
  final ValueChanged<GalleryKind?> onKindChanged;

  final List<GalleryWork> works;
  final int comicCount;
  final int novelCount;

  final GalleryWork? selectedWork;

  /// null = 不按话筛选；空串 = 未分类
  final String? selectedChapter;

  final Set<String> expandedKeys;
  final Map<String, List<GalleryChapter>> chaptersOf;

  final ValueChanged<GalleryWork> onToggleWork;
  final ValueChanged<GalleryWork> onSelectWork;
  final void Function(GalleryWork work, String? chapter) onSelectChapter;

  final String rootPath;
  final VoidCallback onOpenRoot;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 来源码 + 发丝线
        Row(
          children: [
            ArchiveCode('SOURCES'),
            const SizedBox(width: 8),
            Text('来源', style: ArchiveType.micro.copyWith(color: tone.muted)),
            const SizedBox(width: 10),
            Expanded(
              child: Divider(
                height: 1,
                thickness: ArchiveGeometry.dividerWidth,
                color: tone.hairline,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _buildKindTabs(tone),
        const SizedBox(height: 10),
        _buildSearch(tone),
        const SizedBox(height: 10),
        Divider(
          height: 0.7,
          thickness: ArchiveGeometry.hairlineWidth,
          color: tone.hairline,
        ),
        const SizedBox(height: 6),
        Expanded(child: _buildTree(tone)),
        Divider(
          height: 0.7,
          thickness: ArchiveGeometry.hairlineWidth,
          color: tone.hairline,
        ),
        const SizedBox(height: 8),
        Text(
          rootPath,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ArchiveType.code.copyWith(color: tone.ink),
        ),
        // 桌面端才能用资源管理器打开目录；移动端只展示路径
        if (isDesktop()) ...[
          const SizedBox(height: 10),
          InkWell(
            onTap: onOpenRoot,
            hoverColor: tone.raisedHigh,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Text(
                    '打开图库目录',
                    style: ArchiveType.meta.copyWith(
                      fontSize: 12.5,
                      color: tone.ink,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildKindTabs(ArchiveTone tone) {
    final items = <({String label, int count, GalleryKind? value})>[
      (label: '全部', count: comicCount + novelCount, value: null),
      (label: '漫画', count: comicCount, value: GalleryKind.comic),
      (label: '小说', count: novelCount, value: GalleryKind.novel),
    ];
    return Row(
      children: [
        for (final item in items)
          Padding(
            padding: const EdgeInsets.only(right: 26),
            child: InkWell(
              onTap: () => onKindChanged(item.value),
              hoverColor: Colors.transparent,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        item.label,
                        style: ArchiveType.meta.copyWith(
                          fontSize: 12.5,
                          color: kind == item.value ? tone.ink : tone.muted,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${item.count}',
                        style: ArchiveType.code.copyWith(
                          color: kind == item.value ? tone.ink : tone.muted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Container(
                    height: 1.4,
                    width: 44,
                    color: kind == item.value ? tone.ink : Colors.transparent,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSearch(ArchiveTone tone) {
    return Container(
      height: 32,
      decoration: BoxDecoration(
        color: tone.surface,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: tone.hairline,
          width: ArchiveGeometry.hairlineWidth,
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 15, color: tone.muted),
          const SizedBox(width: 6),
          Expanded(
            child: TextField(
              controller: queryController,
              onChanged: onQueryChanged,
              style: ArchiveType.meta.copyWith(fontSize: 12, color: tone.ink),
              cursorColor: tone.ink,
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: '搜索作品 / 文件名',
                hintStyle: ArchiveType.meta.copyWith(
                  fontSize: 12,
                  color: tone.muted.withValues(alpha: 0.7),
                ),
              ),
            ),
          ),
          if (queryController.text.isNotEmpty)
            InkWell(
              onTap: () {
                queryController.clear();
                onQueryChanged('');
              },
              child: Icon(Icons.close_rounded, size: 14, color: tone.muted),
            ),
        ],
      ),
    );
  }

  Widget _buildTree(ArchiveTone tone) {
    if (works.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Text(
          '没有匹配的作品',
          style: ArchiveType.meta.copyWith(color: tone.muted),
        ),
      );
    }

    final children = <Widget>[];
    for (final groupKind in GalleryKind.values) {
      final groupWorks = works
          .where((w) => w.kind == groupKind)
          .toList(growable: false);
      if (groupWorks.isEmpty) continue;

      children.add(
        Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 4),
          child: Row(
            children: [
              ArchiveCode('TIARA / ${groupKind.dir.toUpperCase()}'),
              const SizedBox(width: 6),
              Text(
                groupKind.label,
                style: ArchiveType.micro.copyWith(
                  fontSize: 10,
                  color: tone.muted,
                ),
              ),
              const Spacer(),
              ArchiveCode('${groupWorks.length} WORK', color: tone.muted),
            ],
          ),
        ),
      );

      for (final work in groupWorks) {
        final selected = selectedWork?.key == work.key;
        children.add(_buildWorkRow(tone, work, selected));
        if (expandedKeys.contains(work.key)) {
          final chapters = chaptersOf[work.key];
          if (chapters == null) {
            children.add(
              Padding(
                padding: const EdgeInsets.only(left: 20, top: 4, bottom: 6),
                child: ArchiveCode('LOADING', color: tone.muted),
              ),
            );
          } else if (chapters.isEmpty) {
            children.add(
              Padding(
                padding: const EdgeInsets.only(left: 20, top: 4, bottom: 6),
                child: Text(
                  '没有可展开的话',
                  style: ArchiveType.micro.copyWith(color: tone.muted),
                ),
              ),
            );
          } else {
            for (final chapter in chapters) {
              children.add(_buildChapterRow(tone, work, chapter));
            }
          }
        }
      }
      children.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Divider(
            height: 0.7,
            thickness: ArchiveGeometry.hairlineWidth,
            color: tone.hairline,
          ),
        ),
      );
    }

    return ListView(padding: EdgeInsets.zero, children: children);
  }

  Widget _buildWorkRow(ArchiveTone tone, GalleryWork work, bool selected) {
    final expanded = expandedKeys.contains(work.key);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? tone.ink : Colors.transparent,
        borderRadius: BorderRadius.circular(ArchiveGeometry.coverRadius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onSelectWork(work),
          hoverColor: selected ? Colors.transparent : tone.raisedHigh,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 8, 6),
            child: Row(
              children: [
                InkWell(
                  onTap: () => onToggleWork(work),
                  hoverColor: Colors.transparent,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Icon(
                      expanded
                          ? Icons.keyboard_arrow_down_rounded
                          : Icons.keyboard_arrow_right_rounded,
                      size: 14,
                      color: selected ? tone.milk : tone.muted,
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        work.workTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ArchiveType.title.copyWith(
                          fontSize: 13,
                          color: selected ? tone.milk : tone.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        work.bangumiId != null
                            ? 'WK-${work.bangumiId} · ${work.fileCount} PAGE'
                            : 'LOCAL · ${work.fileCount} FILE',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ArchiveType.code.copyWith(
                          color: selected
                              ? tone.milk.withValues(alpha: 0.66)
                              : tone.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildChapterRow(
    ArchiveTone tone,
    GalleryWork work,
    GalleryChapter chapter,
  ) {
    final value = chapter.isUnclassified ? '' : chapter.chapterTitle;
    final selected = selectedWork?.key == work.key && selectedChapter == value;
    return Padding(
      padding: const EdgeInsets.only(left: 18, bottom: 1),
      child: InkWell(
        onTap: () => onSelectChapter(work, value),
        hoverColor: tone.raisedHigh,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          child: Row(
            children: [
              Container(
                width: 10,
                height: ArchiveGeometry.hairlineWidth,
                color: tone.hairlineStrong,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  chapter.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ArchiveType.meta.copyWith(
                    fontSize: 12,
                    color: selected ? tone.ink : tone.muted,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${chapter.fileCount}',
                style: ArchiveType.code.copyWith(color: tone.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
