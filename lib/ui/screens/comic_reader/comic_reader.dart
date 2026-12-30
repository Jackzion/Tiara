import 'dart:io';
import 'dart:ui' as ui;

import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movies/data/models/anime_details.dart';
import 'package:movies/data/models/comic_source.dart';
import 'package:movies/data/database/models/gallery_models.dart';
import 'package:movies/providers.dart';
import 'package:movies/router/app_routes.dart';
import 'package:movies/services/commic/commic_image_loader.dart';
import 'package:movies/services/image_saver/image_saver.dart';
import 'package:movies/state/comic_reader_controller.dart';
import 'package:movies/ui/theme/theme.dart';
import 'package:movies/ui/widgets/archive/archive_focus_pager.dart';
import 'package:movies/ui/widgets/archive/archive_work_link.dart';
import 'package:movies/ui/widgets/not_ready.dart';
import 'package:movies/ui/widgets/reader/save_image_button.dart';
import 'package:movies/utils/utils.dart';

/// 图片适配模式：整页（默认，完整可见）/ 宽适应（铺满宽度，可捏合缩小看全貌）
enum ComicFitMode {
  contain('整页', BoxFit.contain),
  width('宽适应', BoxFit.fitWidth);

  const ComicFitMode(this.label, this.fit);

  final String label;
  final BoxFit fit;

  static ComicFitMode parse(String? raw) => raw == width.name ? width : contain;
}

/// 设置键：图片适配模式（Prefs 持久化）
const String _comicFitModeKey = 'ComicFitMode';

/// 漫画阅读页（对标 Venera 画廊模式）：
/// 横向 PageView 翻页 + InteractiveViewer 缩放 + 页码/进度 + 点击区域翻页
@RoutePage(name: 'ComicReaderRoute')
class ComicReader extends ConsumerStatefulWidget {
  const ComicReader({
    required this.sourceKey,
    required this.comicId,
    required this.epId,
    required this.title,
    this.epTitle = '',
    super.key,
    this.animeDetail,
    this.animeId,
  });

  final String sourceKey;
  final String comicId;
  final String epId;
  final AnimeDetails? animeDetail;

  /// 作品编号（Bangumi ID）：顶栏右上角「ARCHIVE / WK-xxxxx」跳详情用。
  /// 续看入口没有完整详情时单独传；缺省回退 animeDetail.bangumiId。
  final int? animeId;

  /// 漫画标题（章名未加载出时的顶栏兜底）
  final String title;

  /// 章名（入参兜底，正常以 controller 加载的为准）
  final String epTitle;

  @override
  ConsumerState<ComicReader> createState() => _ComicReaderState();
}

class _ComicReaderState extends ConsumerState<ComicReader>
    with SingleTickerProviderStateMixin<ComicReader> {
  PageController _pageController = PageController();

  /// 当前页（0-based，不含末尾「下一章」页）
  int _currentPage = 0;

  /// 顶/底栏显隐（底部栏高度带中间区域切换）
  bool _showChrome = true;

  /// 顶/底栏挤压动画（1 = 展开，0 = 收起）：显隐时真正改变画廊视口高度
  late final AnimationController _chromeController;

  /// 底部栏 key：动态测量底部栏高度（切栏热区高度），不写死
  final GlobalKey _bottomBarKey = GlobalKey();

  /// 动态测得的底部栏高度（含底部安全区）
  double _bottomBarHeight = 0;

  bool _bottomBarMeasureScheduled = false;

  /// 画廊区域 key：点击时取画廊视口尺寸与局部坐标
  final GlobalKey _galleryKey = GlobalKey();

  /// 当前是否缩放中：放大时锁住 PageView 横滑，避免拖动平移图片时误触翻页
  /// （空白区域点击翻页/切栏不受影响）
  bool _zoomed = false;

  /// 各图片页的 State 引用（按「页序号:imageKey」索引），供点击时询问当前页命中
  final Map<String, GlobalKey<_ComicPageViewState>> _pageKeys = {};

  GlobalKey<_ComicPageViewState> _pageKey(int index, ComicPage page) =>
      _pageKeys.putIfAbsent(
        '$index:${page.imageKey}',
        () => GlobalKey<_ComicPageViewState>(),
      );

  /// 页面 hover 热区：只驱动「保存图片」按钮显隐，不触发整页 rebuild
  final ValueNotifier<bool> _pageHover = ValueNotifier<bool>(false);

  /// 图片适配模式（Prefs 持久化）
  final ComicFitMode _fitMode = ComicFitMode.contain;

  @override
  void initState() {
    super.initState();
    _chromeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
      value: 1,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _notifyVisible(0);
      _recordRead();
    });
  }

  /// 记录「上次读到哪一话」：只写本地书库，失败不影响阅读
  void _recordRead() {
    ref
        .read(libraryRepositoryProvider)
        .saveComicRead(
          sourceKey: widget.sourceKey,
          comicId: widget.comicId,
          title: widget.title,
          epId: widget.epId,
          epTitle: widget.epTitle,
          bangumiId: widget.animeDetail?.bangumiId,
          type: widget.animeDetail?.type,
          posterUrl: widget.animeDetail?.imageUrl,
        )
        .catchError((Object error) {
          debugPrint('saveComicRead failed: $error');
        });
  }

  @override
  void dispose() {
    _chromeController.dispose();
    _pageController.dispose();
    _pageHover.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(ComicReader oldWidget) {
    super.didUpdateWidget(oldWidget);
    // rebuild pageController
    if (oldWidget.sourceKey != widget.sourceKey ||
        oldWidget.comicId != widget.comicId ||
        oldWidget.epId != widget.epId) {
      _currentPage = 0;
      _zoomed = false;
      _showChrome = true;
      _chromeController.value = 1;
      _pageHover.value = false;
      _pageKeys.clear();

      // 换 epId 时旧 controller 位置不可信，直接换新
      _pageController.dispose();
      _pageController = PageController();

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _notifyVisible(0);
        _recordRead();
      });
    }
  }

  /// 作品编号：优先详情，其次显式传入
  int? get _animeId => widget.animeDetail?.bangumiId ?? widget.animeId;

  void _notifyVisible(int index) {
    ref
        .read(
          comicReaderControllerProvider(
            widget.sourceKey,
            widget.comicId,
            widget.epId,
          ).notifier,
        )
        .notifyVisible(index);
  }

  void _goToPage(int index, int maxIndex) {
    if (!_pageController.hasClients) return;
    final target = index.clamp(0, maxIndex);
    _pageController.animateToPage(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  void _toggleChrome() {
    final next = !_showChrome;
    setState(() => _showChrome = next);
    if (next) {
      _chromeController.forward();
    } else {
      _chromeController.reverse();
    }
  }

  /// 布局后测量底部栏实际高度（含底部安全区），变化时更新切栏热区
  void _scheduleBottomBarMeasure() {
    if (_bottomBarMeasureScheduled) return;
    _bottomBarMeasureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _bottomBarMeasureScheduled = false;
      if (!mounted) return;
      final renderObject = _bottomBarKey.currentContext?.findRenderObject();
      if (renderObject is! RenderBox || !renderObject.hasSize) return;
      final height = renderObject.size.height;
      if (height > 0 && (height - _bottomBarHeight).abs() > 0.5) {
        setState(() => _bottomBarHeight = height);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final readerAsync = ref.watch(
      comicReaderControllerProvider(
        widget.sourceKey,
        widget.comicId,
        widget.epId,
      ),
    );
    final state = readerAsync.value;
    _scheduleBottomBarMeasure();
    return Scaffold(
      backgroundColor: ArchiveTone.of(context).pageEnd,
      // 挤压式布局：顶/底栏显隐时真正收缩/扩展中间画廊视口高度
      body: Column(
        children: [
          // 顶部栏：章名 · 页码
          SizeTransition(
            sizeFactor: _chromeController,
            alignment: Alignment.topCenter,
            child: IgnorePointer(
              ignoring: !_showChrome,
              child: _TopBar(
                title: state != null && state.chapterTitle.isNotEmpty
                    ? state.chapterTitle
                    : (widget.epTitle.isNotEmpty
                          ? widget.epTitle
                          : widget.title),
                pageLabel: _pageLabel(state),
                animeId: _animeId,
                onBack: () => ref.read(appRouterProvider).maybePop(),
              ),
            ),
          ),
          // 正文：横向画廊（随工具栏显隐挤压/扩展）
          Expanded(
            child: readerAsync.when(
              loading: () => const NotReady(),
              error: (e, st) => _ErrorView(
                message: '$e',
                onRetry: () => ref.invalidate(
                  comicReaderControllerProvider(
                    widget.sourceKey,
                    widget.comicId,
                    widget.epId,
                  ),
                ),
              ),
              data: _buildGallery,
            ),
          ),
          // 底部：页码分页 + 进度条 + 适配切换
          SizeTransition(
            sizeFactor: _chromeController,
            alignment: Alignment.bottomCenter,
            child: IgnorePointer(
              ignoring: !_showChrome,
              child: NotificationListener<SizeChangedLayoutNotification>(
                onNotification: (_) {
                  _scheduleBottomBarMeasure();
                  return true;
                },
                child: SizeChangedLayoutNotifier(
                  child: _BottomBar(
                    key: _bottomBarKey,
                    progress: _progress(state),
                    pageLabel: _pageLabel(state),
                    onToggleChrome: _toggleChrome,
                    pageCount: state?.pages.length ?? 0,
                    currentPage: state == null || state.pages.isEmpty
                        ? 0
                        : _currentPage.clamp(0, state.pages.length - 1),
                    onPageChanged: (page) {
                      final maxIndex =
                          (state?.pages.length ?? 0) +
                          ((state?.nextEpId != null) ? 1 : 0) -
                          1;
                      _goToPage(page, maxIndex);
                    },
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 页码文案：n/m（在「下一章」页时钳到 m/m）
  String _pageLabel(ComicReaderState? state) {
    if (state == null || state.pages.isEmpty) return '';
    final total = state.pages.length;
    final cur = (_currentPage + 1).clamp(1, total);
    return '$cur/$total';
  }

  double? _progress(ComicReaderState? state) {
    if (state == null || state.pages.isEmpty) return null;
    return ((_currentPage + 1) / state.pages.length).clamp(0, 1).toDouble();
  }

  Widget _buildGallery(ComicReaderState state) {
    if (state.pages.isEmpty) {
      return Center(child: Text('本章无图', style: body2Regular));
    }
    final hasNext = state.nextEpId != null;
    final loader = ref.read(comicImageLoaderProvider);
    // 保存按钮只作用于「图片页」；当前页是末位「下一章」时不显示
    final showSave =
        state.pages.isNotEmpty && _currentPage < state.pages.length;
    final saveIndex = _currentPage.clamp(0, state.pages.length - 1);

    return MouseRegion(
      onEnter: (_) => _pageHover.value = true,
      onExit: (_) => _pageHover.value = false,
      child: Stack(
        children: [
          // 翻页/切工具栏的手势只包住 PageView：保存按钮是**兄弟节点**，
          // 不和翻页手势抢竞技场（点按钮不可能翻页）
          Positioned.fill(
            child: GestureDetector(
              key: _galleryKey,
              behavior: HitTestBehavior.translucent,
              onTapUp: (details) => _onTap(details, state),
              child: PageView.builder(
                key: ValueKey(
                  '${widget.sourceKey}/${widget.comicId}/${widget.epId}',
                ),
                controller: _pageController,
                // 缩放中交给 InteractiveViewer 平移，不让 PageView 抢横向拖动
                physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
                itemCount: state.pages.length + (hasNext ? 1 : 0),
                onPageChanged: (index) {
                  setState(() => _currentPage = index);
                  _notifyVisible(index.clamp(0, state.pages.length - 1));
                },
                itemBuilder: (context, index) {
                  // 末位：「下一章」页
                  if (index >= state.pages.length) {
                    return _NextChapterPage(
                      title: state.nextEpTitle ?? '',
                      onTap: () => context.router.replace(
                        ComicReaderRoute(
                          sourceKey: widget.sourceKey,
                          comicId: widget.comicId,
                          epId: state.nextEpId!,
                          title: '',
                          epTitle: state.nextEpTitle ?? '',
                          animeDetail: widget.animeDetail,
                          animeId: widget.animeId,
                        ),
                      ),
                    );
                  }
                  return _ComicPageView(
                    key: _pageKey(index, state.pages[index]),
                    page: state.pages[index],
                    loader: loader,
                    sourceKey: widget.sourceKey,
                    comicId: widget.comicId,
                    epId: widget.epId,
                    fitMode: _fitMode,
                    onVisible: () => _notifyVisible(index),
                    onZoomChanged: (zoomed) {
                      if (_zoomed != zoomed) setState(() => _zoomed = zoomed);
                    },
                  );
                },
              ),
            ),
          ),
          if (showSave)
            // 竖直居中贴右侧：避开顶部栏与底部进度条（两者都在上层 Stack 里）。
            // 桌面端 hover 才出现；触屏没有 hover，常驻显示。
            Positioned(
              top: 0,
              bottom: 0,
              right: 12,
              child: Center(
                child: ValueListenableBuilder<bool>(
                  valueListenable: _pageHover,
                  builder: (context, hovered, _) {
                    final visible = !isDesktop() || hovered;
                    return IgnorePointer(
                      ignoring: !visible,
                      child: AnimatedOpacity(
                        opacity: visible ? 1 : 0,
                        duration: const Duration(milliseconds: 150),
                        curve: Curves.easeOut,
                        child: SaveImageButton(
                          task: () => _savePage(state, saveIndex, loader),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 保存当前页：漫画页本来就在本地缓存里，这里复制进图库。
  Future<SaveResult> _savePage(
    ComicReaderState state,
    int index,
    ComicImageLoader loader,
  ) async {
    final page = state.pages[index];
    try {
      final file = await loader.ensure(
        page,
        sourceKey: widget.sourceKey,
        comicId: widget.comicId,
        epId: widget.epId,
      );
      // await 一次：让 catch 真正覆盖保存过程中的异步异常
      return await ImageSaver.instance.saveFile(
        file,
        saveName: _pageSaveName(state, index),
        folders: ['comic', _titleFolder()],
        // 落盘同时写图库索引：图库页就不用回头解析文件名
        index: GalleryIndexInput(
          kind: GalleryKind.comic,
          workTitle: _titleFolder(),
          chapterTitle: _chapterName(state),
          pageIndex: index + 1,
          bangumiId: widget.animeDetail?.bangumiId,
        ),
      );
    } catch (e) {
      return SaveResult.failed(SaveFailure.sourceMissing, '$e');
    }
  }

  /// 作品目录名：只按作品名建一层（不逐话建目录，话名留在文件名里）
  String _titleFolder() =>
      widget.title.isNotEmpty ? widget.title : widget.comicId;

  /// 话名（索引表里用来分组）
  String? _chapterName(ComicReaderState state) {
    final chapter = state.chapterTitle.isNotEmpty
        ? state.chapterTitle
        : widget.epTitle;
    return chapter.isEmpty ? null : chapter;
  }

  /// 落盘文件名：`<漫画名>_<话名>_p003`
  String _pageSaveName(ComicReaderState state, int index) {
    final title = widget.title.isNotEmpty ? widget.title : widget.comicId;
    final chapter = state.chapterTitle.isNotEmpty
        ? state.chapterTitle
        : widget.epTitle;
    final pageNo = (index + 1).toString().padLeft(3, '0');
    return chapter.isEmpty
        ? '${title}_p$pageNo'
        : '${title}_${chapter}_p$pageNo';
  }

  /// 点击逻辑：
  /// 1. 切栏热区：画廊底部「底部栏高度」带 × 横向中间 1/3（高度动态测量），
  ///    优先判定，保证任何适配模式/图片比例下都能切换顶/底栏；
  /// 2. 点在当前图片的实际绘制区域内：不翻页、不切栏，交给 InteractiveViewer；
  /// 3. 图片外空白：仅左右 1/3 翻页，其余空白不翻页。
  void _onTap(TapUpDetails details, ComicReaderState state) {
    final total = state.pages.length + (state.nextEpId != null ? 1 : 0);
    if (total <= 0) return;
    final maxIndex = total - 1;

    final galleryBox = _galleryKey.currentContext?.findRenderObject();
    final hasGalleryBox = galleryBox is RenderBox && galleryBox.hasSize;
    final Size gallerySize = hasGalleryBox
        ? galleryBox.size
        : MediaQuery.sizeOf(context);
    final Offset local = hasGalleryBox
        ? galleryBox.globalToLocal(details.globalPosition)
        : details.localPosition;

    // 切栏热区：底部栏高度带内、横向中间 1/3
    if (_bottomBarHeight > 0 &&
        local.dy >= gallerySize.height - _bottomBarHeight &&
        local.dx >= gallerySize.width / 3 &&
        local.dx <= gallerySize.width * 2 / 3) {
      _toggleChrome();
      return;
    }

    // 当前页是图片页时，询问该页点击是否落在图片实际绘制区域内
    if (_currentPage >= 0 && _currentPage < state.pages.length) {
      final page = state.pages[_currentPage];
      final pageState =
          _pageKeys['$_currentPage:${page.imageKey}']?.currentState;
      if (pageState != null && pageState.isTapOnImage(details.globalPosition)) {
        return;
      }
    }

    // 图片外空白：左右侧翻页，其余空白不翻页
    if (local.dx < gallerySize.width / 3) {
      _goToPage(_currentPage - 1, maxIndex);
    } else if (local.dx > gallerySize.width * 2 / 3) {
      _goToPage(_currentPage + 1, maxIndex);
    }
  }
}

/// 顶部栏：返回 + 章名 + 页码 + 作品档案标牌（跳详情）
class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.pageLabel,
    required this.animeId,
    required this.onBack,
  });

  final String title;
  final String pageLabel;
  final int? animeId;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return Container(
      color: tone.surface,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              IconButton(onPressed: onBack, icon: const Icon(Icons.arrow_back)),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MediaQuery.sizeOf(context).width < 600
                      ? Theme.of(context).textTheme.titleMedium
                      : Theme.of(context).textTheme.headlineMedium,
                ),
              ),
              if (animeId != null && animeId! > 0) ...[
                const SizedBox(width: 10),
                ArchiveWorkLink(animeId: animeId),
              ],
              const SizedBox(width: 12),
            ],
          ),
        ),
      ),
    );
  }
}

/// 底部：页码聚焦分页 + 进度条 + 适配模式切换
class _BottomBar extends StatelessWidget {
  const _BottomBar({
    super.key,
    required this.progress,
    required this.pageLabel,
    required this.onToggleChrome,
    required this.pageCount,
    required this.currentPage,
    required this.onPageChanged,
  });

  final double? progress;
  final String pageLabel;

  /// 点底部栏空白中间区域时切换顶/底栏显隐
  final VoidCallback onToggleChrome;

  /// 本章图片页数（不含末尾「下一章」页）
  final int pageCount;

  /// 当前图片页（0 起，已钳到图片页范围）
  final int currentPage;

  final ValueChanged<int> onPageChanged;

  void _handleBackgroundTap(BuildContext context, TapUpDetails details) {
    final renderObject = context.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return;
    final width = renderObject.size.width;
    final dx = details.localPosition.dx;
    if (dx >= width / 3 && dx <= width * 2 / 3) {
      onToggleChrome();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) => _handleBackgroundTap(context, details),
      child: Container(
        color: tone.surface,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 页码聚焦分页：在当前页附近平滑缩放，翻页整条滑移
              if (pageCount > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 2, 8, 0),
                  child: ArchiveFocusPager(
                    page: currentPage,
                    totalPages: pageCount,
                    onPageChanged: onPageChanged,
                    onCurrentTap: onToggleChrome,
                  ),
                ),
              LinearProgressIndicator(
                value: progress,
                minHeight: 2,
                backgroundColor: tone.hairline,
                color: tone.ink,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 末位「下一章」页
class _NextChapterPage extends StatelessWidget {
  const _NextChapterPage({required this.title, required this.onTap});

  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.menu_book, color: ArchiveTone.of(context).muted, size: 48),
          const SizedBox(height: 16),
          FilledButton(onPressed: onTap, child: Text('下一章 · $title')),
        ],
      ),
    );
  }
}

/// 单张图：ensure() 本地 Future + InteractiveViewer 缩放 + 错误重试
class _ComicPageView extends StatefulWidget {
  const _ComicPageView({
    required this.page,
    required this.loader,
    required this.sourceKey,
    required this.comicId,
    required this.epId,
    required this.fitMode,
    required this.onVisible,
    required this.onZoomChanged,
    super.key,
  });

  final ComicPage page;
  final ComicImageLoader loader;
  final String sourceKey;
  final String comicId;
  final String epId;
  final ComicFitMode fitMode;
  final VoidCallback onVisible;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_ComicPageView> createState() => _ComicPageViewState();
}

class _ComicPageViewState extends State<_ComicPageView> {
  /// 本地记忆 Future：rebuild 不重发（ensure 内部还有缓存/在途去重双保险）
  late Future<File> _future;

  /// 缩放矩阵（每页独立；监听用于判断「缩放中」）
  final TransformationController _transform = TransformationController();

  /// 图片原始像素尺寸（每页只解析一次；null 表示尚未解析/解析失败）
  Size? _imageSize;

  /// 已解析尺寸对应的文件路径（重试换文件时重新解析）
  String? _imageSizePath;

  /// 异步解析序号：重试/销毁后丢弃过期结果
  int _imageSizeToken = 0;

  @override
  void initState() {
    super.initState();
    _future = _load();
    _transform.addListener(_onTransform);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onVisible();
    });
  }

  @override
  void dispose() {
    _imageSizeToken++;
    _transform.removeListener(_onTransform);
    _transform.dispose();
    super.dispose();
  }

  void _onTransform() {
    final scale = _transform.value.getMaxScaleOnAxis();
    widget.onZoomChanged(scale > 1.05 || scale < 0.95);
  }

  // imageLoader 加载图片；拿到本地文件后解析一次原始尺寸（不阻塞渲染）
  Future<File> _load() {
    final future = widget.loader.ensure(
      widget.page,
      sourceKey: widget.sourceKey,
      comicId: widget.comicId,
      epId: widget.epId,
    );
    future.then(
      (file) {
        if (!mounted) return;
        _resolveImageSize(file);
      },
      onError: (Object _) {
        // 加载失败由 FutureBuilder 展示错误页
      },
    );
    return future;
  }

  /// 解析图片原始宽高：每页只做一次，结果缓存到 _imageSize
  void _resolveImageSize(File file) {
    if (_imageSizePath == file.path) return;
    _imageSizePath = file.path;
    final token = ++_imageSizeToken;
    _readImageSize(file).then((size) {
      if (!mounted || token != _imageSizeToken) return;
      if (size == null) {
        _imageSizePath = null;
        return;
      }
      setState(() => _imageSize = size);
    });
  }

  /// 读取编码图的原始宽高：ImageDescriptor 只解析文件头，不做整张解码，
  /// 也不会分配 ui.Image；descriptor / buffer 在 finally 里及时释放。
  Future<Size?> _readImageSize(File file) async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    try {
      buffer = await ui.ImmutableBuffer.fromFilePath(file.path);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      return Size(descriptor.width.toDouble(), descriptor.height.toDouble());
    } catch (_) {
      return null;
    } finally {
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  /// 判断点击（全局坐标）是否落在当前图片的实际绘制区域内。
  /// 只在 onTapUp 时调用；缩放/平移用逆矩阵换算回子坐标系再与图片矩形比较。
  bool isTapOnImage(Offset globalPosition) {
    final imageSize = _imageSize;
    if (imageSize == null) return false;
    // _ComicPageView 的根 RenderObject 即 InteractiveViewer 的视口布局盒
    final renderObject = context.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return false;
    final viewport = renderObject.size;
    if (viewport.isEmpty) return false;

    // 全局坐标 → InteractiveViewer 视口局部坐标
    final viewportPoint = renderObject.globalToLocal(globalPosition);

    // 与 Image 的 fit 保持一致：contain 会 letterbox，fitWidth 铺满宽度
    final fitted = applyBoxFit(widget.fitMode.fit, imageSize, viewport);
    final dst = fitted.destination;
    final imageRect = Rect.fromLTWH(
      (viewport.width - dst.width) / 2,
      (viewport.height - dst.height) / 2,
      dst.width,
      dst.height,
    );

    // 视口坐标 → InteractiveViewer 子坐标系（逆变换）
    final scenePoint = _transform.toScene(viewportPoint);
    return imageRect.contains(scenePoint);
  }

  // 删缓存重试
  void _retry() {
    _imageSizeToken++;
    _imageSizePath = null;
    setState(() {
      _imageSize = null;
      _future = widget.loader
          .evict(
            imageKey: widget.page.imageKey,
            sourceKey: widget.sourceKey,
            comicId: widget.comicId,
            epId: widget.epId,
          )
          .then((_) => _load());
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<File>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _PageError(onRetry: _retry, detail: '${snapshot.error}');
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final file = snapshot.data!;
        // 限宽解码：物理像素宽，防大图撑爆内存
        final mq = MediaQuery.of(context);
        final targetWidth = (mq.size.width * mq.devicePixelRatio).round();
        return InteractiveViewer(
          transformationController: _transform,
          // 宽适应允许缩到 0.5 看全貌；整页模式从 1 起步
          minScale: widget.fitMode == ComicFitMode.width ? 0.5 : 1,
          maxScale: 5,
          child: SizedBox.expand(
            child: Image(
              image: ResizeImage(
                FileImage(file),
                width: targetWidth,
                allowUpscaling: false,
              ),
              fit: widget.fitMode.fit,
              gaplessPlayback: true,
              errorBuilder: (_, err, _) =>
                  _PageError(onRetry: _retry, detail: '$err'),
            ),
          ),
        );
      },
    );
  }
}

class _PageError extends StatelessWidget {
  const _PageError({required this.onRetry, this.detail});

  final VoidCallback onRetry;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.broken_image,
            color: ArchiveTone.of(context).muted,
            size: 40,
          ),
          const SizedBox(height: 8),
          TextButton(onPressed: onRetry, child: const Text('加载失败 · 重试')),
          if (detail != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                detail!,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: body3Regular.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 12),
          FilledButton(onPressed: onRetry, child: const Text('重试')),
        ],
      ),
    );
  }
}
