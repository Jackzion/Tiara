import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movies/data/database/models/gallery_models.dart';
import 'package:movies/data/repositories/gallery_repository.dart';
import 'package:movies/providers.dart';
import 'package:movies/services/gallery/gallery_providers.dart';
import 'package:movies/ui/screens/gallery/gallery_grid.dart';
import 'package:movies/ui/screens/gallery/gallery_preview.dart';
import 'package:movies/ui/screens/gallery/gallery_sources_rail.dart';
import 'package:movies/ui/screens/gallery/gallery_utils.dart';
import 'package:movies/ui/search/global_search_scope.dart';
import 'package:movies/ui/theme/archive_tokens.dart';
import 'package:movies/ui/widgets/archive/archive_focus_pager.dart';
import 'package:movies/ui/widgets/archive/archive_ui.dart';
import 'package:movies/ui/widgets/not_ready.dart';
import 'package:movies/ui/widgets/toast/toast_controller.dart';
import 'package:movies/ui/widgets/toast/toast_scope.dart';
import 'package:movies/utils/utils.dart';

/// 网格 / 列表视图偏好（prefs 持久化）
const String galleryGridPrefsKey = 'gallery_grid';

/// 图库页（第 4 个导航 tab）
///
/// 左栏是磁盘路径的镜像：`TIARA / COMIC|NOVEL → 作品 → 话`；
/// 主区是图片网格/列表 + 搜索 + 分页。数据全部来自 `gallery_image` 索引表。
class GalleryScreen extends ConsumerStatefulWidget {
  const GalleryScreen({super.key});

  @override
  ConsumerState<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends ConsumerState<GalleryScreen> {
  final TextEditingController _queryCtrl = TextEditingController();
  Timer? _debounce;

  GalleryKind? _kind;
  String _query = '';
  GalleryWork? _work;

  /// null = 不按话筛选；空串 = 未分类
  String? _chapter;

  final Set<String> _expanded = {};
  final Map<String, List<GalleryChapter>> _chapters = {};

  bool _grid = true;
  int _page = 0;
  String _rootPath = '';

  Future<_GalleryData>? _future;

  /// 窄屏来源面板独立于页面重建：数据/展开章节变化时用它驱动面板刷新
  final ValueNotifier<int> _sheetTick = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    _bootstrap();
    _loadViewMode();
  }

  /// 恢复网格 / 列表偏好
  Future<void> _loadViewMode() async {
    try {
      final prefs = await ref.read(prefsProvider.future);
      final raw = prefs.getString(galleryGridPrefsKey);
      if (!mounted || raw == null) return;
      setState(() => _grid = raw != 'list');
    } catch (_) {
      // 读取失败沿用默认网格
    }
  }

  /// 切换网格 / 列表并持久化
  void _setGrid(bool grid) {
    if (_grid == grid) return;
    setState(() => _grid = grid);
    ref
        .read(prefsProvider.future)
        .then(
          (prefs) =>
              prefs.setString(galleryGridPrefsKey, grid ? 'grid' : 'list'),
        )
        .catchError((Object _) {});
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _sheetTick.dispose();
    _queryCtrl.dispose();
    super.dispose();
  }

  GalleryRepository get _repo => ref.read(galleryRepositoryProvider);

  Future<void> _bootstrap() async {
    final repo = _repo;
    // 首次进图库：把历史文件扫进索引（之后靠保存时的增量写入）
    await repo.ensureIndexed();
    final root = await repo.rootPath();
    if (!mounted) return;
    setState(() => _rootPath = root);
    _reload();
  }

  void _reload() {
    final repo = _repo;
    final work = _work;
    final future = () async {
      final works = await repo.works(query: _query, kind: _kind);
      final stats = await repo.stats();
      final page = await repo.images(
        // 选中作品时以作品自身的类别为准（同名漫画/小说不会串）
        kind: work?.kind ?? _kind,
        workTitle: work?.workTitle,
        chapterTitle: _chapter,
        query: _query.isEmpty ? null : _query,
        page: _page,
      );
      return _GalleryData(works: works, stats: stats, page: page);
    }();
    setState(() {
      _future = future;
    });
    _sheetTick.value++;
  }

  Future<void> _ensureChapters(GalleryWork work) async {
    if (_chapters.containsKey(work.key)) return;
    try {
      final chapters = await _repo.chapters(work);
      if (!mounted) return;
      setState(() => _chapters[work.key] = chapters);
    } catch (_) {
      if (!mounted) return;
      setState(() => _chapters[work.key] = const []);
    }
    _sheetTick.value++;
  }

  // ── 交互 ────────────────────────────────────────────────

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      setState(() {
        _query = value.trim();
        _work = null;
        _chapter = null;
        _page = 0;
      });
      _reload();
    });
  }

  void _onKindChanged(GalleryKind? kind) {
    setState(() {
      _kind = kind;
      _work = null;
      _chapter = null;
      _page = 0;
    });
    _reload();
  }

  void _onSelectWork(GalleryWork work) {
    setState(() {
      if (_work?.key == work.key) {
        _work = null;
      } else {
        _work = work;
        _expanded.add(work.key);
      }
      _chapter = null;
      _page = 0;
    });
    _ensureChapters(work);
    _reload();
  }

  void _onToggleWork(GalleryWork work) {
    setState(() {
      if (!_expanded.remove(work.key)) {
        _expanded.add(work.key);
      }
    });
    _ensureChapters(work);
  }

  void _onSelectChapter(GalleryWork work, String? chapter) {
    setState(() {
      _work = work;
      _chapter = chapter;
      _page = 0;
    });
    _reload();
  }

  Future<void> _onRefresh() async {
    final toaster = ToastScope.of(context);
    try {
      final result = await _repo.rescan();
      _chapters.clear();
      _reload();
      toaster.show(
        '索引已刷新 · 新增 ${result.imported}，清理 ${result.removed}',
        kind: ToastKind.success,
        groupKey: 'gallery-refresh',
      );
    } catch (e) {
      toaster.show('刷新失败：$e', kind: ToastKind.error);
    }
  }

  Future<void> _onDelete(GalleryImageRow row) async {
    final ok = await deleteGalleryImage(context, repository: _repo, row: row);
    if (!ok || !mounted) return;
    // 当前页只剩这一张且不是第一页 → 退回上一页
    final data = await _future;
    if (data != null && data.page.items.length <= 1 && _page > 0) {
      _page -= 1;
    }
    _reload();
  }

  Future<void> _onOpenPreview(List<GalleryImageRow> images, int index) async {
    await showGalleryPreview(
      context,
      images: images,
      initialIndex: index,
      onDelete: (row) async {
        final ok = await deleteGalleryImage(
          context,
          repository: _repo,
          row: row,
        );
        if (ok && mounted) _reload();
        return ok;
      },
      onChanged: () {
        if (mounted) _reload();
      },
    );
  }

  Future<void> _openRoot() async {
    try {
      await _repo.revealRoot();
    } catch (_) {
      // 打开目录失败不打断页面
    }
  }

  // ── 渲染 ────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    final touch = !isDesktop();
    return ArchivePage(
      title: '图库',
      code: 'ARCHIVE / GALLERY',
      actions: [
        if (touch)
          ArchiveIconButton(
            icon: Icons.search_rounded,
            label: '搜索',
            onPressed: () => GlobalSearchScope.open(context),
          ),
        if (!touch)
          ArchiveIconButton(
            icon: Icons.folder_open_rounded,
            label: '打开目录',
            onPressed: _openRoot,
          ),
        ArchiveIconButton(
          icon: Icons.refresh_rounded,
          label: '刷新',
          onPressed: _onRefresh,
        ),
      ],
      child: Padding(
        padding: archivePagePadding(context).copyWith(bottom: 16),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1180),
            child: LayoutBuilder(
              builder: (context, constraints) {
                // 窄屏（手机竖屏）：左栏 240 会把主区挤到几乎为 0，
                // 改成「筛选摘要 + 底部面板」承载来源树与搜索。
                final wide = constraints.maxWidth >= 760;
                return FutureBuilder<_GalleryData>(
                  future: _future,
                  builder: (context, snapshot) {
                    final data = snapshot.data;
                    final main = _buildMainFuture(snapshot, tone);
                    if (!wide) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildCompactFilterBar(tone),
                          const SizedBox(height: 10),
                          Expanded(child: main),
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: 240,
                          child: GallerySourcesRail(
                            queryController: _queryCtrl,
                            onQueryChanged: _onQueryChanged,
                            kind: _kind,
                            onKindChanged: _onKindChanged,
                            works: data?.works ?? const [],
                            comicCount: _countWorks(data, GalleryKind.comic),
                            novelCount: _countWorks(data, GalleryKind.novel),
                            selectedWork: _work,
                            selectedChapter: _chapter,
                            expandedKeys: _expanded,
                            chaptersOf: _chapters,
                            onToggleWork: _onToggleWork,
                            onSelectWork: _onSelectWork,
                            onSelectChapter: _onSelectChapter,
                            rootPath: _rootPath,
                            onOpenRoot: _openRoot,
                          ),
                        ),
                        const SizedBox(width: 24),
                        Container(
                          width: ArchiveGeometry.hairlineWidth,
                          color: tone.hairline,
                        ),
                        const SizedBox(width: 24),
                        Expanded(child: main),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// 主区三态：错误 / 加载 / 数据
  Widget _buildMainFuture(
    AsyncSnapshot<_GalleryData> snapshot,
    ArchiveTone tone,
  ) {
    if (snapshot.hasError) {
      return ArchiveLoadError(message: '图库加载失败：${snapshot.error}');
    }
    final data = snapshot.data;
    if (data == null) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    // 删到当前页空了：退回第一页重查，避免停在空白页
    if (data.page.items.isEmpty && data.page.total > 0 && _page > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() => _page = 0);
        _reload();
      });
    }
    return _buildMain(tone, data);
  }

  /// 窄屏顶部：当前筛选摘要 + 打开来源树面板
  Widget _buildCompactFilterBar(ArchiveTone tone) {
    final chapter = _chapter;
    final summary = _query.isNotEmpty
        ? '搜索「$_query」'
        : _work != null
        ? '${_work!.workTitle}'
              '${chapter == null ? '' : ' · ${chapter.isEmpty ? '未分类' : chapter}'}'
        : switch (_kind) {
            GalleryKind.comic => '漫画',
            GalleryKind.novel => '小说',
            null => '全部图片',
          };
    return Row(
      children: [
        Expanded(
          child: Text(
            summary,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ArchiveType.meta.copyWith(color: tone.muted),
          ),
        ),
        const SizedBox(width: 8),
        ArchiveIconButton(
          icon: Icons.tune_rounded,
          label: '来源与筛选',
          onPressed: _openSourcesSheet,
        ),
      ],
    );
  }

  /// 窄屏：来源树 + 搜索放进底部面板（选中作品/章节后自动收起）
  Future<void> _openSourcesSheet() async {
    final tone = ArchiveTone.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: tone.surface,
      builder: (sheetContext) {
        // 面板是独立路由，不随页面 setState 重建：监听 _sheetTick 刷新数据
        return ValueListenableBuilder<int>(
          valueListenable: _sheetTick,
          builder: (context, _, _) {
            final height = MediaQuery.sizeOf(context).height * 0.72;
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: SafeArea(
                top: false,
                child: SizedBox(
                  height: height,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                    child: FutureBuilder<_GalleryData>(
                      future: _future,
                      builder: (context, snapshot) {
                        final data = snapshot.data;
                        return GallerySourcesRail(
                          queryController: _queryCtrl,
                          onQueryChanged: _onQueryChanged,
                          kind: _kind,
                          onKindChanged: _onKindChanged,
                          works: data?.works ?? const [],
                          comicCount: _countWorks(data, GalleryKind.comic),
                          novelCount: _countWorks(data, GalleryKind.novel),
                          selectedWork: _work,
                          selectedChapter: _chapter,
                          expandedKeys: _expanded,
                          chaptersOf: _chapters,
                          onToggleWork: _onToggleWork,
                          onSelectWork: (work) {
                            _onSelectWork(work);
                            Navigator.of(sheetContext).maybePop();
                          },
                          onSelectChapter: (work, chapter) {
                            _onSelectChapter(work, chapter);
                            Navigator.of(sheetContext).maybePop();
                          },
                          rootPath: _rootPath,
                          onOpenRoot: _openRoot,
                        );
                      },
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  int _countWorks(_GalleryData? data, GalleryKind kind) {
    if (data == null) return 0;
    return data.works.where((w) => w.kind == kind).length;
  }

  Widget _buildMain(ArchiveTone tone, _GalleryData data) {
    final total = data.page.total;
    final pages = (total / _repo.pageSize).ceil();
    final start = total == 0 ? 0 : _page * _repo.pageSize + 1;
    final end = (_page + 1) * _repo.pageSize;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildTitleRow(tone, data),
        const SizedBox(height: 14),
        Divider(
          height: 1,
          thickness: ArchiveGeometry.hairlineWidth,
          color: tone.hairline,
        ),
        const SizedBox(height: 12),
        _buildToolbar(tone, data.page.items.length, total),
        const SizedBox(height: 12),
        Expanded(
          child: total == 0
              ? _buildEmpty(tone)
              : (_grid
                    ? GalleryGrid(
                        images: data.page.items,
                        onOpen: (index) =>
                            _onOpenPreview(data.page.items, index),
                        onReveal: (row) => _repo.revealImage(row),
                        onDelete: _onDelete,
                      )
                    : GalleryListView(
                        images: data.page.items,
                        onOpen: (index) =>
                            _onOpenPreview(data.page.items, index),
                        onReveal: (row) => _repo.revealImage(row),
                        onDelete: _onDelete,
                      )),
        ),
        const SizedBox(height: 10),
        Divider(
          height: 1,
          thickness: ArchiveGeometry.hairlineWidth,
          color: tone.hairline,
        ),
        _buildPager(tone, pages, start, end, total),
      ],
    );
  }

  Widget _buildTitleRow(ArchiveTone tone, _GalleryData data) {
    final work = _work;
    final code = _query.isNotEmpty
        ? 'TIARA / SEARCH'
        : work != null
        ? 'TIARA / ${work.kind.dir.toUpperCase()}'
        : 'TIARA / ALL';
    final title = _query.isNotEmpty
        ? '搜索「$_query」'
        : work != null
        ? work.workTitle
        : '全部图片';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ArchiveCode(code),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ArchiveType.display.copyWith(
                  fontSize: 26,
                  color: tone.ink,
                ),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (work?.bangumiId != null)
                  ArchiveCode('WK-${work!.bangumiId}', color: tone.ink),
                const SizedBox(height: 3),
                Text(
                  '${data.stats.fileCount} FILES · '
                  '${formatBytes(data.stats.totalBytes)}',
                  style: ArchiveType.code.copyWith(color: tone.muted),
                ),
              ],
            ),
          ],
        ),
        if (_chapter != null && work != null) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              ArchiveCode(
                _chapter!.isEmpty ? '未分类' : _chapter!,
                color: tone.ink,
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: () {
                  setState(() {
                    _chapter = null;
                    _page = 0;
                  });
                  _reload();
                },
                child: Text(
                  '清除',
                  style: ArchiveType.micro.copyWith(color: tone.muted),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildToolbar(ArchiveTone tone, int pageItems, int total) {
    return Row(
      children: [
        Text(
          '文件名',
          style: ArchiveType.meta.copyWith(fontSize: 12.5, color: tone.ink),
        ),
        const SizedBox(width: 12),
        ArchiveCode(
          total == 0 ? '0 ITEM' : '$pageItems / $total ITEM',
          color: tone.muted,
        ),
        const Spacer(),
        _ViewToggle(grid: _grid, onChanged: _setGrid),
      ],
    );
  }

  Widget _buildEmpty(ArchiveTone tone) {
    final searching = _query.isNotEmpty;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            searching ? Icons.search_off_rounded : Icons.photo_library_outlined,
            size: 28,
            color: tone.muted,
          ),
          const SizedBox(height: 12),
          Text(
            searching ? '没有匹配的图片' : '图库还是空的',
            style: ArchiveType.section.copyWith(color: tone.ink),
          ),
          const SizedBox(height: 8),
          Text(
            searching
                ? '换个关键词试试：作品名 / 文件名 / bangumi id'
                : '在漫画 / 小说阅读器里点图片上的保存按钮，存到图库',
            style: ArchiveType.meta.copyWith(color: tone.muted),
          ),
        ],
      ),
    );
  }

  Widget _buildPager(
    ArchiveTone tone,
    int pages,
    int start,
    int end,
    int total,
  ) {
    return SizedBox(
      height: 40,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // 窄屏左右两段编号会把分页条挤到裁切，只保留分页器本身
          final compact = constraints.maxWidth < 480;
          return Row(
            children: [
              if (!compact)
                ArchiveCode(
                  'PAGE ${(_page + 1).toString().padLeft(2, '0')} / '
                  '${(pages < 1 ? 1 : pages).toString().padLeft(2, '0')}',
                  color: tone.muted,
                ),
              Expanded(
                child: Center(
                  child: ArchiveFocusPager(
                    page: _page,
                    totalPages: pages < 1 ? 1 : pages,
                    totalEntries: total,
                    onPageChanged: (page) {
                      setState(() => _page = page);
                      _reload();
                    },
                  ),
                ),
              ),
              if (!compact)
                Text(
                  total == 0
                      ? '0 / 0'
                      : '$start–${end > total ? total : end} / $total',
                  style: ArchiveType.code.copyWith(color: tone.muted),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// 网格 / 列表切换
class _ViewToggle extends StatelessWidget {
  const _ViewToggle({required this.grid, required this.onChanged});

  final bool grid;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    Widget button({
      required bool active,
      required IconData icon,
      required bool value,
    }) {
      return Padding(
        padding: const EdgeInsets.only(left: 6),
        child: Material(
          color: active ? tone.ink : tone.surface,
          borderRadius: BorderRadius.circular(ArchiveGeometry.coverRadius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onChanged(value),
            child: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                border: Border.all(
                  color: active ? tone.ink : tone.hairline,
                  width: ArchiveGeometry.hairlineWidth,
                ),
                borderRadius: BorderRadius.circular(
                  ArchiveGeometry.coverRadius,
                ),
              ),
              child: Icon(icon, size: 15, color: active ? tone.milk : tone.ink),
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button(active: grid, icon: Icons.grid_view_rounded, value: true),
        button(active: !grid, icon: Icons.view_list_rounded, value: false),
      ],
    );
  }
}

class _GalleryData {
  const _GalleryData({
    required this.works,
    required this.stats,
    required this.page,
  });

  final List<GalleryWork> works;
  final GalleryStats stats;
  final GalleryPage page;
}
