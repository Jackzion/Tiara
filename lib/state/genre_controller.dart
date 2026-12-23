import 'package:movies/data/models/anime.dart';
import 'package:movies/data/models/genre_state.dart';
import 'package:movies/providers.dart';
import 'package:movies/state/search_state.dart';
import 'package:movies/utils/utils.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'genre_controller.g.dart';

/// 选中类型存储键
const String genreStringKey = 'GenreKey';

/// 排序方式存储键（存 Sorting.index）
const String genreSortKey = 'GenreSort';

/// 类型 tab 存储键（存 SubjectTypeFilter.name）
const String genreTypeFilterKey = 'GenreTypeFilter';

/// Genre 页 tab（ALL 不限 type / Book 书籍 / Anime 动画）→ 映射为 Bangumi types
enum SubjectTypeFilter {
  all('ALL', []), // 空列表 = 不写 filter.type，不限类型
  comic('Comic', [1], metaTag: '漫画'),
  novel('Novel', [1], metaTag: '小说'),
  anime('Anime', [2]);

  const SubjectTypeFilter(this.label, this.types, {this.metaTag});
  final String label;
  final List<int> types;
  final String? metaTag;

  // map to http query params
  Map<String, dynamic> toQuery() {
    final q = <String, dynamic>{};
    if (types.isNotEmpty) q['type'] = types;
    // 分类过滤走 meta_tags 公共标签
    if (metaTag != null) q['meta_tags'] = [metaTag];
    return q;
  }
}

/// 分类页状态（chip 选中 + 外部 tag + 搜索结果 + 排序）
class GenrePageState {
  const GenrePageState({
    this.genreStates = const [],
    this.currentAnimeList = const [],
    this.selectedSort = Sorting.aToz,
    this.keyword = '',
    this.externalTags = const [],
    this.typeFilter = SubjectTypeFilter.all,
    this.page = 1,
    this.total = 0,
    this.isLoading = false,
  });

  /// 类型 chip 状态列表
  final List<GenreState> genreStates;

  /// 当前搜索结果
  final List<Anime> currentAnimeList;

  /// 排序方式
  final Sorting selectedSort;

  /// 当前搜索关键字（搜索框显示 / 重搜）
  final String keyword;

  /// 外部注入的临时 tag（详情页点标签），展示为前置 chip
  final List<String> externalTags;

  /// 当前选中的类型 tab
  final SubjectTypeFilter typeFilter;

  /// 已选中的类型名
  List<String> selectedNames() => [
    for (final state in genreStates)
      if (state.isSelected) state.genre.name,
  ];

  /// 0 - first page, 1 - second page, etc
  final int page;
  final int total;

  /// 每页条数（根据当前条件派生，不存进状态）：
  /// 热度 + 无关键词 + 具体分类走 Next 浏览（24 条/页），其余走 v0 搜索（10 条/页）
  int get pageSize {
    final nextTrends =
        selectedSort == Sorting.heat &&
        keyword.trim().isEmpty &&
        typeFilter != SubjectTypeFilter.all;
    return nextTrends ? nextBrowsePageSize : animeSearchPageSize;
  }

  /// isLoading ?
  final bool isLoading;

  GenrePageState copyWith({
    List<GenreState>? genreStates,
    List<Anime>? currentAnimeList,
    Sorting? selectedSort,
    String? keyword,
    List<String>? externalTags,
    SubjectTypeFilter? typeFilter,
    int? page,
    int? total,
    bool? isLoading,
  }) {
    return GenrePageState(
      genreStates: genreStates ?? this.genreStates,
      currentAnimeList: currentAnimeList ?? this.currentAnimeList,
      selectedSort: selectedSort ?? this.selectedSort,
      keyword: keyword ?? this.keyword,
      externalTags: externalTags ?? this.externalTags,
      typeFilter: typeFilter ?? this.typeFilter,
      page: page ?? this.page,
      total: total ?? this.total,
      isLoading: isLoading ?? this.isLoading,
    );
  }
}

/// 分类页控制器（keepAlive：搜索会话跨 Tab 切换复用）
/// 持有 chip 选中态、外部 tag 与搜索结果，负责类型持久化与搜索编排
@Riverpod(keepAlive: true)
class GenreController extends _$GenreController {
  /// 已消费的跨页请求序号（幂等：同序号只应用一次）
  int _appliedSeq = 0;

  /// 搜索请求序号：只应用最新一次搜索的结果，避免切换排序/关键词时旧响应覆盖新结果。
  /// 允许为空：热重载时旧 controller 实例尚未初始化该字段。
  int? _searchSeq;

  @override
  Future<GenrePageState> build() async {
    // 数据层就绪门已保证 animeGenres 就绪；此处兜底空列表
    final genres = ref.read(animeRepositoryProvider).animeGenres ?? const [];
    final genreStates = [
      for (final genre in genres) GenreState(genre: genre, isSelected: false),
    ];
    final prefs = await ref.read(prefsProvider.future);
    return GenrePageState(
      genreStates: await _restoreSelected(genreStates),
      selectedSort: _parseSort(prefs.getInt(genreSortKey)),
      typeFilter: _parseTypeFilter(prefs.getString(genreTypeFilterKey)),
    );
  }

  /// 解析持久化的排序下标；越界 / 缺省回退 A-Z
  Sorting _parseSort(int? raw) {
    if (raw == null || raw < 0 || raw >= Sorting.values.length) {
      return Sorting.aToz;
    }
    return Sorting.values[raw];
  }

  /// 解析持久化的类型 tab；缺省 / 非法值回退 ALL
  SubjectTypeFilter _parseTypeFilter(String? raw) {
    for (final filter in SubjectTypeFilter.values) {
      if (filter.name == raw) return filter;
    }
    return SubjectTypeFilter.all;
  }

  Future<void> _saveSort(Sorting sorting) async {
    try {
      final prefs = await ref.read(prefsProvider.future);
      await prefs.setInt(genreSortKey, sorting.index);
    } catch (_) {
      // 持久化失败不影响本次切换
    }
  }

  Future<void> _saveTypeFilter(SubjectTypeFilter filter) async {
    try {
      final prefs = await ref.read(prefsProvider.future);
      await prefs.setString(genreTypeFilterKey, filter.name);
    } catch (_) {
      // 持久化失败不影响本次切换
    }
  }

  /// 从本地存储恢复选中状态（只改 isSelected，不重建列表）
  Future<List<GenreState>> _restoreSelected(List<GenreState> states) async {
    final prefs = await ref.read(prefsProvider.future);
    final raw = prefs.getString(genreStringKey);
    if (raw == null || raw.isEmpty) {
      return states;
    }
    final selectedNames = raw.split(',').where((s) => s.isNotEmpty).toSet();
    if (selectedNames.isEmpty) {
      return states;
    }
    return [
      for (final state in states)
        state.copyWith(isSelected: selectedNames.contains(state.genre.name)),
    ];
  }

  /// 同序号只应用一次，页面重建 / Tab 切回不会重复打请求
  /// 消费一次跨页搜索请求（全局搜索 / SearchDialog / 详情页点标签）
  Future<bool> applyRequest(SearchRequest request) async {
    // 非最新请求，直接返回
    if (request.seq <= _appliedSeq) {
      return false;
    }
    _appliedSeq = request.seq;
    var pageState = state.value!;
    // set keyword
    if (request.keyword != null) {
      pageState = pageState.copyWith(keyword: request.keyword);
    }
    // set tag
    final tag = request.extraTag;
    if (tag != null &&
        tag.trim().isNotEmpty &&
        !pageState.externalTags.contains(tag)) {
      // extraTag 直接 pageState.externalTags 到末尾
      pageState = pageState.copyWith(
        externalTags: [...pageState.externalTags, tag],
      );
    }
    // set type filter
    pageState = pageState.copyWith(typeFilter: request.typeFilter, page: 0);
    state = AsyncData(pageState);
    return search();
  }

  /// 本地搜索框提交
  Future<bool> searchByKeyword(String keyword) async {
    state = AsyncData(state.value!.copyWith(keyword: keyword, page: 0));
    return search();
  }

  /// 更新 chip 选中状态（保持全量列表）并持久化，然后重搜
  Future<bool> updateSelections(List<GenreState> fullList) async {
    state = AsyncData(state.value!.copyWith(genreStates: fullList, page: 0));
    await saveSelectedGenres();
    return search();
  }

  Future<bool> setTypeFilter(SubjectTypeFilter filter) async {
    state = AsyncData(state.value!.copyWith(typeFilter: filter, page: 0));
    await _saveTypeFilter(filter);
    return search();
  }

  /// update the offset
  Future<bool> setPage(int page) async {
    state = AsyncData(state.value!.copyWith(page: page));
    return search();
  }

  /// 移除外部临时 tag 并重搜
  Future<bool> removeExternalTag(String tag) async {
    final pageState = state.value!;
    state = AsyncData(
      pageState.copyWith(
        externalTags: [
          for (final t in pageState.externalTags)
            if (t != tag) t,
        ],
        page: 0,
      ),
    );
    return search();
  }

  /// 仅保存已选中的类型名
  Future<void> saveSelectedGenres() async {
    final prefs = await ref.read(prefsProvider.future);
    await prefs.setString(
      genreStringKey,
      state.value!.selectedNames().join(','),
    );
  }

  /// 已选中的类型名
  List<String> selectedNames() => state.value?.selectedNames() ?? const [];

  /// 切换排序方式。
  /// 热度排序的数据源/服务端排序与其它排序不同（Next trends 或 v0 sort=heat），
  /// 切换进/出热度时重置页码并重新请求；其它排序仍只做本地重排。
  Future<bool> setSort(Sorting sorting) async {
    final current = state.value;
    if (current == null || current.selectedSort == sorting) {
      return false;
    }
    final needsSearch =
        current.selectedSort == Sorting.heat || sorting == Sorting.heat;
    state = AsyncData(
      current.copyWith(
        selectedSort: sorting,
        page: needsSearch ? 0 : current.page,
      ),
    );
    await _saveSort(sorting);
    if (!needsSearch) {
      return false;
    }
    return search();
  }

  /// 按当前 keyword + 已选 chip + 外部 tag 搜索并刷新结果
  Future<bool> search() async {
    final seq = (_searchSeq ?? 0) + 1;
    _searchSeq = seq;
    final requestState = state.value!;
    final query = requestState.keyword.trim();
    final page = requestState.page;
    final selectedTags = <String>[];

    void addTag(String tag) {
      if (tag.trim().isNotEmpty && !selectedTags.contains(tag)) {
        selectedTags.add(tag);
      }
    }

    // append selectedTags from genreStates
    for (final name in requestState.selectedNames()) {
      addTag(name);
    }
    // append externalTags from pageState
    for (final tag in requestState.externalTags) {
      addTag(tag);
    }
    // 热度 + 无关键词 + 具体分类：走 Next 的月度趋势（全部分类无 Next 对应 type）
    final queryNextTrends =
        requestState.selectedSort == Sorting.heat &&
        query.isEmpty &&
        requestState.typeFilter != SubjectTypeFilter.all;
    if (query.isEmpty && selectedTags.isEmpty && !queryNextTrends) {
      // 空条件不打请求；但要把可能残留的加载态收掉，否则进度条会一直滑
      state = AsyncData(
        requestState.copyWith(
          currentAnimeList: const [],
          total: 0,
          isLoading: false,
        ),
      );
      return false;
    }

    // 进入加载态：UI 显示不确定进度条（不断滑动），旧结果继续留在屏幕上
    state = AsyncData(requestState.copyWith(isLoading: true));

    // 搜索动漫：热度无关键词走 Next；其余（含有关键词）仍走 v0
    final repo = ref.read(animeRepositoryProvider);
    final searchResult = queryNextTrends
        ? await repo.browseTrendingAnimes(
            nextApiService: ref.read(bangumiNextApiServiceProvider),
            typeFilter: requestState.typeFilter,
            page: page,
            tags: selectedTags.isEmpty ? null : selectedTags,
          )
        : await repo.searchAnimes(
            query,
            page,
            selectedTags.isEmpty ? null : selectedTags,
            typeFilter: requestState.typeFilter,
            sort: requestState.selectedSort == Sorting.heat ? 'heat' : null,
          );
    if (!ref.mounted || seq != _searchSeq) {
      return true;
    }
    // 用请求前的快照会把那些改动覆盖掉
    final latest = state.value ?? requestState;
    state = AsyncData(
      latest.copyWith(
        currentAnimeList: searchResult?.animeList ?? const [],
        total: searchResult?.total ?? 0,
        isLoading: false,
      ),
    );
    return true;
  }
}
