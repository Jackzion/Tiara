import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movies/data/models/anime.dart';
import 'package:movies/providers.dart';
import 'package:movies/router/app_routes.dart';
import 'package:movies/state/genre_controller.dart';
import 'package:movies/state/genre_view_mode.dart';
import 'package:movies/state/search_state.dart';
import 'package:movies/ui/screens/genres/genre_search_row.dart';
import 'package:movies/ui/screens/genres/genre_section.dart';
import 'package:movies/ui/theme/theme.dart';
import 'package:movies/ui/widgets/archive/archive_focus_pager.dart';
import 'package:movies/ui/widgets/archive/archive_sort_drawer.dart';
import 'package:movies/ui/widgets/archive/archive_ui.dart';
import 'package:movies/ui/widgets/not_ready.dart';
import 'package:movies/ui/widgets/vert_anime_list.dart';
import 'package:movies/utils/utils.dart';

/// 类型页面
/// 布局：顶部搜索 + 筛选栏（排序 / 视图切换），下方左侧作品列表 + 右侧筛选面板
@RoutePage(name: 'GenreRoute')
class GenreScreen extends ConsumerStatefulWidget {
  const GenreScreen({super.key});

  @override
  ConsumerState<GenreScreen> createState() => _GenreScreenState();
}

class _GenreScreenState extends ConsumerState<GenreScreen> {
  /// 已调度的跨页请求序号（避免重复 postFrame）
  int _lastRequestSeq = 0;

  @override
  Widget build(BuildContext context) {
    // 数据层就绪（标签预热完成）后才渲染
    final dataReadyAsync = ref.watch(dataReadyProvider);
    return dataReadyAsync.when(
      error: (e, st) => ArchiveLoadError(message: e.toString()),
      loading: () => const NotReady(),
      data: (_) {
        // 分类页状态（chip 选中 + 搜索结果），controller 状态变化自动 rebuild
        final genreAsync = ref.watch(genreControllerProvider);
        return genreAsync.when(
          error: (e, st) => ArchiveLoadError(message: e.toString()),
          loading: () => const NotReady(),
          data: buildScreen,
        );
      },
    );
  }

  Widget buildScreen(GenrePageState pageState) {
    // 跨页搜索请求（全局搜索 / SearchDialog / 详情页点标签）：
    // 只登记序号，postFrame 消费，build 期不写任何状态
    final request = ref.watch(searchStateProvider);
    if (request.seq != 0 && request.seq != _lastRequestSeq) {
      _lastRequestSeq = request.seq;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _finishSearch(
          // buildRequest -> controller -> ui rebuild
          ref.read(genreControllerProvider.notifier).applyRequest(request),
        );
      });
    }
    return _genreBody(context, pageState);
  }

  /// 等搜索完成（controller 内部更新 state 后 UI 自动重建）
  Future<void> _finishSearch(Future<bool> search) async {
    await search;
  }

  Widget _genreBody(BuildContext context, GenrePageState pageState) {
    final tone = ArchiveTone.of(context);
    // 列表展示模式：prefs 持久化（切换后重启保留）
    final viewMode = ref.watch(genreViewModeProvider);
    final animes = _sortedForView(
      pageState.currentAnimeList,
      pageState.selectedSort,
    );
    final media = MediaQuery.of(context);
    return Atmosphere(
      child: Stack(
        children: [
          Positioned.fill(
            child: Padding(
              // 分页器直接贴底：底部只留 12，安全区高度已由 media.padding.bottom 计入
              padding: EdgeInsets.fromLTRB(
                media.padding.left + 16,
                media.padding.top + 12,
                media.padding.right + 16,
                media.padding.bottom + 12,
              ),
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1180),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      // 窄屏（手机竖屏）：右侧 242 筛选栏会把结果区挤没，
                      // 改成筛选栏进底部面板，结果区独占整宽。
                      final wide = constraints.maxWidth >= 760;
                      return Stack(
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              GenreSearchRow(pageState.keyword, (searchString) {
                                _finishSearch(
                                  ref
                                      .read(genreControllerProvider.notifier)
                                      .searchByKeyword(searchString),
                                );
                                FocusScope.of(context).unfocus();
                              }),
                              addVerticalSpace(12),
                              _buildFilterBar(
                                pageState,
                                showFilterButton: !wide,
                                viewMode: viewMode,
                              ),
                              addVerticalSpace(16),
                              // 结果计数 + 发丝线；not ready 时换成不确定进度条（不断滑动）
                              pageState.isLoading
                                  ? const SizedBox(
                                      height: 2,
                                      child: LinearProgressIndicator(
                                        minHeight: 2,
                                      ),
                                    )
                                  : Row(
                                      children: [
                                        ArchiveCode(
                                          '${animes.length.toString().padLeft(3, '0')} ENTRIES',
                                        ),
                                        const SizedBox(width: 9),
                                        Expanded(
                                          child: Divider(
                                            height: 1,
                                            thickness:
                                                ArchiveGeometry.dividerWidth,
                                            color: tone.hairline,
                                          ),
                                        ),
                                        const SizedBox(width: 5),
                                        SizedBox(
                                          width: 3,
                                          height: 3,
                                          child: ColoredBox(color: tone.ink),
                                        ),
                                      ],
                                    ),
                              addVerticalSpace(12),
                              Expanded(
                                child: wide
                                    ? Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            child: _buildResults(
                                              pageState,
                                              animes,
                                              viewMode,
                                            ),
                                          ),
                                          addHorizontalSpace(20),
                                          SizedBox(
                                            width: 242,
                                            child: _buildGenreSection(
                                              pageState,
                                            ),
                                          ),
                                        ],
                                      )
                                    : _buildResults(
                                        pageState,
                                        animes,
                                        viewMode,
                                      ),
                              ),
                              const SizedBox(height: 8),
                              Divider(
                                height: 1,
                                thickness: ArchiveGeometry.dividerWidth,
                                color: tone.hairline,
                              ),
                              // 分页器固定在页面底部（列表下方、分割线之后）
                              if (animes.isNotEmpty)
                                ArchiveFocusPager(
                                  page: pageState.page,
                                  totalPages:
                                      (pageState.total / pageState.pageSize)
                                          .ceil(),
                                  onPageChanged: (int page) {
                                    ref
                                        .read(genreControllerProvider.notifier)
                                        .setPage(page);
                                  },
                                ),
                            ],
                          ),
                          if (!wide)
                            Positioned(
                              right: 16,
                              bottom: 64,
                              child: ArchiveIconButton(
                                icon: Icons.tune_rounded,
                                label: '筛选',
                                size: 44,
                                iconSize: 22,
                                onPressed: _openFilterSheet,
                              ),
                            ),
                        ],
                      );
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

  /// 筛选面板（宽屏在右侧，窄屏在底部面板里复用）
  Widget _buildGenreSection(GenrePageState pageState) {
    return GenreSection(
      genreStates: pageState.genreStates,
      externalTags: pageState.externalTags,
      typeFilter: pageState.typeFilter,
      onTypeSelected: (filter) {
        _finishSearch(
          ref.read(genreControllerProvider.notifier).setTypeFilter(filter),
        );
      },
      onGenresSelected: (fullList) {
        // 保持全量列表，只同步选中状态（内部会持久化并重搜）
        _finishSearch(
          ref.read(genreControllerProvider.notifier).updateSelections(fullList),
        );
      },
      onRemoveExternalTag: (tag) {
        _finishSearch(
          ref.read(genreControllerProvider.notifier).removeExternalTag(tag),
        );
      },
    );
  }

  /// 窄屏：筛选面板放进底部弹层，控制器变化时通过 Consumer 自动重建
  Future<void> _openFilterSheet() async {
    final tone = ArchiveTone.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: tone.surface,
      builder: (sheetContext) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
          ),
          child: SafeArea(
            top: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.78,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                child: Consumer(
                  builder: (context, ref, _) {
                    final pageState = ref.watch(genreControllerProvider).value;
                    if (pageState == null) {
                      return const SizedBox.shrink();
                    }
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '筛选',
                                style: ArchiveType.section.copyWith(
                                  color: tone.ink,
                                ),
                              ),
                            ),
                            ArchiveIconButton(
                              icon: Icons.close_rounded,
                              label: '关闭',
                              size: 36,
                              iconSize: 18,
                              onPressed: () => Navigator.of(sheetContext).pop(),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Flexible(child: _buildGenreSection(pageState)),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// 顶部筛选栏：左侧排序 pill（可横向滚动），右侧筛选入口 + 视图切换
  Widget _buildFilterBar(
    GenrePageState pageState, {
    required bool showFilterButton,
    required AnimeViewMode viewMode,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 160,
          child: ArchiveSortDrawer<Sorting>(
            selected: pageState.selectedSort,
            values: Sorting.values,
            labelOf: _sortLabel,
            onSelected: (sort) =>
                ref.read(genreControllerProvider.notifier).setSort(sort),
          ),
        ),
        const Spacer(),
        // 右侧按钮组：固定高度和左侧触发器一致，内部垂直居中
        SizedBox(
          height: 32, // 和 ArchiveSortDrawer 触发器高度保持一致，按实际微调
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              for (final mode in const [
                AnimeViewMode.list,
                AnimeViewMode.detail,
                AnimeViewMode.grid,
              ]) ...[_viewButton(mode, viewMode), addHorizontalSpace(3)],
            ],
          ),
        ),
      ],
    );
  }

  String _sortLabel(Sorting sort) {
    switch (sort) {
      case Sorting.aToz:
        return '名称';
      case Sorting.zToa:
        return '倒序';
      case Sorting.rating:
        return '评分';
      case Sorting.year:
        return '年份';
      case Sorting.heat:
        return '热度';
    }
  }

  Widget _sortPill({
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    final tone = ArchiveTone.of(context);
    return Material(
      color: active ? tone.ink : Colors.transparent,
      borderRadius: BorderRadius.circular(ArchiveGeometry.coverRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(ArchiveGeometry.coverRadius),
        hoverColor: tone.raisedHigh,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          child: Text(
            label,
            style: ArchiveType.body.copyWith(
              fontSize: 12,
              height: 1,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              color: active ? tone.surface : tone.muted,
            ),
          ),
        ),
      ),
    );
  }

  Widget _sortDropdown({
    required Sorting selected,
    required ValueChanged<Sorting> onSelected,
  }) {
    final tone = ArchiveTone.of(context);
    return PopupMenuButton<Sorting>(
      tooltip: '排序',
      initialValue: selected,
      onSelected: onSelected,
      color: tone.milk,
      elevation: 4,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ArchiveGeometry.coverRadius),
        side: BorderSide(
          color: tone.hairline,
          width: ArchiveGeometry.hairlineWidth,
        ),
      ),
      itemBuilder: (context) => [
        for (final sort in Sorting.values)
          PopupMenuItem<Sorting>(
            value: sort,
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 14,
                  child: sort == selected
                      ? Icon(Icons.check, size: 13, color: tone.ink)
                      : null,
                ),
                Text(
                  _sortLabel(sort),
                  style: ArchiveType.body.copyWith(
                    fontSize: 12,
                    color: sort == selected ? tone.ink : tone.muted,
                    fontWeight: sort == selected
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
      ],
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: ShapeDecoration(
          color: tone.milk,
          shape: StadiumBorder(
            side: BorderSide(
              color: tone.hairline,
              width: ArchiveGeometry.hairlineWidth,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '排序',
              style: ArchiveType.code.copyWith(fontSize: 11, color: tone.muted),
            ),
            const SizedBox(width: 6),
            Text(
              _sortLabel(selected),
              style: ArchiveType.body.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: tone.ink,
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.expand_more_rounded, size: 16, color: tone.muted),
          ],
        ),
      ),
    );
  }

  Widget _viewButton(AnimeViewMode mode, AnimeViewMode viewMode) {
    final tone = ArchiveTone.of(context);
    final active = viewMode == mode;
    return Material(
      color: active ? tone.ink : Colors.transparent,
      borderRadius: BorderRadius.circular(ArchiveGeometry.coverRadius),
      child: InkWell(
        onTap: () => ref.read(genreViewModeProvider.notifier).setMode(mode),
        borderRadius: BorderRadius.circular(ArchiveGeometry.coverRadius),
        hoverColor: tone.raisedHigh,
        child: SizedBox(
          width: 32,
          height: 20,
          child: Center(
            child: _viewIcon(mode, active ? tone.surface : tone.muted),
          ),
        ),
      ),
    );
  }

  /// 三个视图模式的迷你图标（固定 16×12 图标盒，同 mockup）
  Widget _viewIcon(AnimeViewMode mode, Color color) {
    Widget bar(double w, double h) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(1),
      ),
    );
    const gapV = 2.5;
    switch (mode) {
      case AnimeViewMode.list:
        return SizedBox(
          width: 16,
          height: 11,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [bar(16, 2), bar(16, 2), bar(16, 2)],
          ),
        );
      case AnimeViewMode.detail:
        return SizedBox(
          width: 17,
          height: 12,
          child: Row(
            children: [
              bar(5, 12),
              addHorizontalSpace(2),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [bar(10, 2), bar(10, 2), bar(7, 2)],
                ),
              ),
            ],
          ),
        );
      case AnimeViewMode.grid:
        return SizedBox(
          width: 15,
          height: 11,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [bar(6, 4.5), addHorizontalSpace(gapV), bar(6, 4.5)],
              ),
              Row(
                children: [bar(6, 4.5), addHorizontalSpace(gapV), bar(6, 4.5)],
              ),
            ],
          ),
        );
    }
  }

  /// 左侧结果区
  Widget _buildResults(
    GenrePageState pageState,
    List<Anime> animes,
    AnimeViewMode viewMode,
  ) {
    if (animes.isEmpty) {
      final filtered =
          pageState.keyword.trim().isNotEmpty ||
          pageState.genreStates.any((state) => state.isSelected) ||
          pageState.externalTags.isNotEmpty;
      return Center(
        child: Text(
          filtered ? '没有找到匹配的作品' : '选择标签或输入关键词开始搜索',
          style: ArchiveType.body.copyWith(
            fontSize: 13,
            color: ArchiveTone.of(context).muted,
          ),
        ),
      );
    }
    return CustomScrollView(
      slivers: [
        VerticalAnimeList(
          animes: animes,
          onAnimeTap: (animeId, heroTag) {
            context.router.push(
              AnimeDetailRoute(animeId: animeId, heroTag: heroTag),
            );
          },
          viewMode: viewMode,
        ),
      ],
    );
  }

  /// 展示排序：按当前排序方式整理结果（A-Z / Z-A / 评分 / 年份）
  List<Anime> _sortedForView(List<Anime> animes, Sorting sort) {
    final copy = List<Anime>.of(animes);
    switch (sort) {
      case Sorting.aToz:
        copy.sort(
          (a, b) => (a.title ?? '').toLowerCase().compareTo(
            (b.title ?? '').toLowerCase(),
          ),
        );
      case Sorting.zToa:
        copy.sort(
          (a, b) => (b.title ?? '').toLowerCase().compareTo(
            (a.title ?? '').toLowerCase(),
          ),
        );
      case Sorting.rating:
        copy.sort((a, b) => (b.score ?? -1).compareTo(a.score ?? -1));
      case Sorting.year:
        copy.sort(
          (a, b) => (b.aired?.year ?? -1).compareTo(a.aired?.year ?? -1),
        );
      case Sorting.heat:
        // 服务端已按热度（Next trends / v0 heat）排序，保持返回顺序
        return copy;
    }
    return copy;
  }
}
