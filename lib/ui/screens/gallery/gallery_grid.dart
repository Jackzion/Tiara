import 'dart:io';

import 'package:flutter/material.dart';
import 'package:movies/data/database/models/gallery_models.dart';
import 'package:movies/ui/screens/gallery/gallery_utils.dart';
import 'package:movies/ui/theme/archive_tokens.dart';
import 'package:movies/ui/widgets/archive/archive_ui.dart';
import 'package:movies/utils/utils.dart';

/// 列数：1280 窗宽（extended rail 256 + sources 240）主区约 640 → 3 列
int galleryColumnsFor(double width) {
  if (width >= 1000) return 4;
  if (width >= 560) return 3;
  if (width >= 380) return 2;
  return 1;
}

/// 网格视图
class GalleryGrid extends StatelessWidget {
  const GalleryGrid({
    super.key,
    required this.images,
    required this.onOpen,
    required this.onReveal,
    required this.onDelete,
  });

  final List<GalleryImageRow> images;
  final ValueChanged<int> onOpen;
  final ValueChanged<GalleryImageRow> onReveal;
  final ValueChanged<GalleryImageRow> onDelete;

  static const double _gap = 16;
  static const double _footerHeight = 28;
  static const double _aspect = 0.74;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = galleryColumnsFor(constraints.maxWidth);
        final cardWidth =
            (constraints.maxWidth - _gap * (columns - 1)) / columns;
        final cardHeight = cardWidth / _aspect + _footerHeight;
        final dpr = MediaQuery.devicePixelRatioOf(context);
        return GridView.builder(
          padding: const EdgeInsets.only(bottom: 4),
          itemCount: images.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: _gap,
            mainAxisSpacing: _gap,
            mainAxisExtent: cardHeight,
          ),
          itemBuilder: (context, index) => _GalleryCard(
            row: images[index],
            footerHeight: _footerHeight,
            // 按卡片实际宽度解码，避免整页大图进 imageCache
            imageCacheWidth: (cardWidth * dpr).round(),
            onTap: () => onOpen(index),
            onReveal: () => onReveal(images[index]),
            onDelete: () => onDelete(images[index]),
          ),
        );
      },
    );
  }
}

class _GalleryCard extends StatefulWidget {
  const _GalleryCard({
    required this.row,
    required this.footerHeight,
    required this.imageCacheWidth,
    required this.onTap,
    required this.onReveal,
    required this.onDelete,
  });

  final GalleryImageRow row;
  final double footerHeight;
  final int imageCacheWidth;
  final VoidCallback onTap;
  final VoidCallback onReveal;
  final VoidCallback onDelete;

  @override
  State<_GalleryCard> createState() => _GalleryCardState();
}

class _GalleryCardState extends State<_GalleryCard> {
  final ValueNotifier<bool> _hovered = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _hovered.dispose();
    super.dispose();
  }

  /// 触屏没有 hover：长按卡片弹出操作面板（显示位置 / 删除）
  Future<void> _showTouchActions() async {
    final tone = ArchiveTone.of(context);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: tone.surface,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  widget.row.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ArchiveType.code.copyWith(color: tone.ink),
                ),
              ),
            ),
            if (isDesktop())
              ListTile(
                leading: Icon(Icons.folder_open_rounded, color: tone.ink),
                title: Text(
                  '显示位置',
                  style: ArchiveType.body.copyWith(color: tone.ink),
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  widget.onReveal();
                },
              ),
            ListTile(
              leading: Icon(Icons.delete_outline_rounded, color: tone.error),
              title: Text(
                '删除',
                style: ArchiveType.body.copyWith(color: tone.error),
              ),
              onTap: () {
                Navigator.of(sheetContext).pop();
                widget.onDelete();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);

    return MouseRegion(
      onEnter: (_) => _hovered.value = true,
      onExit: (_) => _hovered.value = false,
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        onLongPress: _showTouchActions,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: tone.surface,
            borderRadius: BorderRadius.circular(ArchiveGeometry.coverRadius),
            border: Border.all(
              color: tone.hairline,
              width: ArchiveGeometry.hairlineWidth,
            ),
          ),
          child: Column(
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(
                      color: tone.raised,
                      child: Image.file(
                        File(widget.row.path),
                        fit: BoxFit.cover,
                        cacheWidth: widget.imageCacheWidth,
                        gaplessPlayback: true,
                        errorBuilder: (context, error, stack) =>
                            _MissingFile(tone: tone),
                      ),
                    ),
                    ValueListenableBuilder<bool>(
                      valueListenable: _hovered,
                      builder: (context, hovered, _) => IgnorePointer(
                        ignoring: !hovered,
                        child: AnimatedOpacity(
                          opacity: hovered ? 1 : 0,
                          duration: const Duration(milliseconds: 140),
                          child: _HoverBar(
                            onReveal: widget.onReveal,
                            onDelete: widget.onDelete,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                height: widget.footerHeight,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: tone.surface,
                  border: Border(
                    top: BorderSide(
                      color: tone.hairline,
                      width: ArchiveGeometry.hairlineWidth,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.row.fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ArchiveType.code.copyWith(
                          fontSize: 9.5,
                          color: tone.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      widget.row.pageIndex > 0
                          ? widget.row.pageIndex.toString().padLeft(2, '0')
                          : '—',
                      style: ArchiveType.code.copyWith(color: tone.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 卡片悬停操作条：显示位置 / 删除
class _HoverBar extends StatelessWidget {
  const _HoverBar({required this.onReveal, required this.onDelete});

  final VoidCallback onReveal;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(8, 26, 8, 8),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.black.withValues(alpha: 0),
              Colors.black.withValues(alpha: 0.62),
            ],
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _HoverPill(label: '显示位置', onTap: onReveal),
            const SizedBox(width: 8),
            _HoverPill(label: '删除', onTap: onDelete, danger: true),
          ],
        ),
      ),
    );
  }
}

class _HoverPill extends StatelessWidget {
  const _HoverPill({
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return Material(
      color: tone.milk,
      borderRadius: BorderRadius.circular(4),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Text(
            label,
            style: ArchiveType.micro.copyWith(
              fontSize: 11,
              color: danger ? tone.error : tone.ink,
            ),
          ),
        ),
      ),
    );
  }
}

class _MissingFile extends StatelessWidget {
  const _MissingFile({required this.tone});

  final ArchiveTone tone;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: tone.raised,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.broken_image_outlined, size: 22, color: tone.muted),
            const SizedBox(height: 6),
            Text('文件已丢失', style: ArchiveType.micro.copyWith(color: tone.muted)),
          ],
        ),
      ),
    );
  }
}

/// 列表视图：缩略图 + 文件名 + 体积/时间 + 操作
class GalleryListView extends StatelessWidget {
  const GalleryListView({
    super.key,
    required this.images,
    required this.onOpen,
    required this.onReveal,
    required this.onDelete,
  });

  final List<GalleryImageRow> images;
  final ValueChanged<int> onOpen;
  final ValueChanged<GalleryImageRow> onReveal;
  final ValueChanged<GalleryImageRow> onDelete;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return ListView.separated(
      padding: EdgeInsets.zero,
      itemCount: images.length,
      separatorBuilder: (context, index) => Divider(
        height: 0.7,
        thickness: ArchiveGeometry.hairlineWidth,
        color: tone.hairline,
      ),
      itemBuilder: (context, index) {
        final row = images[index];
        return InkWell(
          onTap: () => onOpen(index),
          hoverColor: tone.raisedHigh,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: SizedBox(
                    width: 40,
                    height: 54,
                    child: Image.file(
                      File(row.path),
                      fit: BoxFit.cover,
                      cacheWidth: (40 * dpr).round(),
                      errorBuilder: (context, error, stack) => ColoredBox(
                        color: tone.raised,
                        child: Icon(
                          Icons.broken_image_outlined,
                          size: 16,
                          color: tone.muted,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        row.fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ArchiveType.meta.copyWith(
                          fontSize: 12.5,
                          color: tone.ink,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${row.workTitle} · ${row.chapterLabel} · '
                        '${formatBytes(row.bytes)} · ${formatStamp(row.savedAt)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ArchiveType.code.copyWith(color: tone.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (isDesktop())
                  ArchiveTextButton(
                    onPressed: () => onReveal(row),
                    child: const Text('显示位置'),
                  ),
                ArchiveTextButton(
                  onPressed: () => onDelete(row),
                  child: Text('删除', style: TextStyle(color: tone.error)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
