import 'package:flutter/material.dart';
import 'package:movies/data/database/models/gallery_models.dart';
import 'package:movies/services/novel/novel_navigation.dart';
import 'package:movies/services/novel/novel_pagination.dart';
import 'package:movies/ui/widgets/reader/downloadable_image.dart';
import 'package:movies/ui/widgets/resilient_network_image.dart';

/// 横排分页视图：PageView 翻页 + 左右 1/3 点击翻页 + 中央点击回调。
///
/// 片段按引擎给出的 rect 精确定位（行边界装页，段落可跨页）；
/// 插图片段独占整页（一图一页，与滚动模式一致）。
class NovelPagedView extends StatefulWidget {
  const NovelPagedView({
    super.key,
    required this.pages,
    required this.paragraphs,
    required this.layout,
    required this.initialPage,
    required this.textColor,
    this.highlights = const {},
    required this.saveFolder,
    required this.saveNamePrefix,
    this.bangumiId,
    required this.onPageChanged,
    required this.onTapCenter,
  });

  final List<NovelPage> pages;
  final List<String> paragraphs;
  final NovelLayout layout;
  final int initialPage;
  final Color textColor;

  /// 章内查找高亮：段落 → 段内区间列表（片段内自动裁剪）
  final Map<int, List<(int, int)>> highlights;

  /// 插图保存到图库的二级目录（只按书名）
  final String saveFolder;

  /// 插图文件名前缀（书名_章名，末尾再拼 imgN）
  final String saveNamePrefix;

  /// 保存时写进图库索引的条目 id
  final int? bangumiId;

  final ValueChanged<int> onPageChanged;

  /// 点击屏幕中央（chrome 显隐）
  final VoidCallback onTapCenter;

  @override
  State<NovelPagedView> createState() => _NovelPagedViewState();
}

class _NovelPagedViewState extends State<NovelPagedView> {
  late final PageController _controller = PageController(
    initialPage: widget.initialPage,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onTapUp(TapUpDetails details) {
    final width = MediaQuery.of(context).size.width;
    final dx = details.localPosition.dx;
    if (dx <= width / 3) {
      _controller.previousPage(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    } else if (dx >= width * 2 / 3) {
      _controller.nextPage(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    } else {
      widget.onTapCenter();
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapUp: _onTapUp,
      child: PageView.builder(
        controller: _controller,
        itemCount: widget.pages.length,
        onPageChanged: widget.onPageChanged,
        itemBuilder: (context, index) => _buildPage(widget.pages[index], index),
      ),
    );
  }

  /// 文件名前缀去掉书名后剩下的就是章名（没有就是 null）
  String? _chapterOf(NovelPagedView view) {
    final prefix = view.saveNamePrefix;
    final book = view.saveFolder;
    if (prefix.isEmpty || prefix == book) return null;
    final stripped = prefix.startsWith('${book}_')
        ? prefix.substring(book.length + 1)
        : prefix;
    return stripped.isEmpty ? null : stripped;
  }

  Widget _buildPage(NovelPage page, int pageIndex) {
    final style = TextStyle(
      fontSize: widget.layout.fontSize,
      height: widget.layout.lineHeight,
      letterSpacing: widget.layout.letterSpacing,
      color: widget.textColor,
    );
    return Center(
      child: SizedBox(
        width: widget.layout.width,
        height: widget.layout.height,
        child: Stack(
          children: [
            for (final fragment in page.fragments)
              Positioned.fromRect(
                rect: fragment.rect,
                child: fragment.isImage
                    ? _PageImage(
                        url: fragment.url!,
                        saveName:
                            '${widget.saveNamePrefix}_img${pageIndex + 1}',
                        saveFolder: widget.saveFolder,
                        chapterTitle: _chapterOf(widget),
                        pageIndex: pageIndex + 1,
                        bangumiId: widget.bangumiId,
                      )
                    : Text.rich(
                        buildHighlightedSpan(
                          widget.paragraphs[fragment.paragraph]
                              .substring(fragment.start, fragment.end),
                          style,
                          widget.highlights[fragment.paragraph] ?? const [],
                          base: fragment.start,
                        ),
                      ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 整页插图（一图一页；双路加载 + hover 保存）
class _PageImage extends StatelessWidget {
  const _PageImage({
    required this.url,
    required this.saveName,
    required this.saveFolder,
    this.chapterTitle,
    this.pageIndex = 0,
    this.bangumiId,
  });

  final String? chapterTitle;
  final int pageIndex;
  final int? bangumiId;

  final String url;

  /// 落盘文件名（不带扩展名）
  final String saveName;

  /// 图库二级目录（书名_章名）
  final String saveFolder;

  @override
  Widget build(BuildContext context) {
    return DownloadableImage.network(
      url,
      headers: wenku8ImageHeaders(url),
      fit: BoxFit.contain,
      saveName: saveName,
      saveFolders: ['novel', saveFolder],
      galleryIndex: GalleryIndexInput(
        kind: GalleryKind.novel,
        workTitle: saveFolder,
        chapterTitle: chapterTitle,
        pageIndex: pageIndex,
        bangumiId: bangumiId,
      ),
    );
  }
}
