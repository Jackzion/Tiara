import 'package:movies/data/models/anime.dart';
import 'package:movies/data/models/genre_state.dart';
import 'package:movies/providers.dart';
import 'package:movies/state/search_state.dart';
import 'package:movies/utils/utils.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'genre_controller.g.dart';

/// 选中类型存储键
const String genreStringKey = 'GenreKey';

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
    this.isLoading = false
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
    bool? isLoading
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

  @override
  Future<GenrePageState> build() async {
    // 数据层就绪门已保证 animeGenres 就绪；此处兜底空列表
    final genres = ref.read(animeRepositoryProvider).animeGenres ?? const [];
    final genreStates = [
      for (final genre in genres) GenreState(genre: genre, isSelected: false),
    ];
    return GenrePageState(genreStates: await _restoreSelected(genreStates));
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
    pageState = pageState.copyWith(
      typeFilter: request.typeFilter,
      page: 0,
    );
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

  /// 切换排序方式
  void setSort(Sorting sorting) {
    state = AsyncData(state.value!.copyWith(selectedSort: sorting));
  }

  /// 按当前 keyword + 已选 chip + 外部 tag 搜索并刷新结果
  Future<bool> search() async {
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
    if (query.isEmpty && selectedTags.isEmpty) {
      // 空条件不打请求；但要把可能残留的加载态收掉，否则进度条会一直滑
      if (requestState.isLoading) {
        state = AsyncData(requestState.copyWith(isLoading: false));
      }
      return false;
    }

    // 进入加载态：UI 显示不确定进度条（不断滑动），旧结果继续留在屏幕上
    state = AsyncData(requestState.copyWith(isLoading: true));

    // 搜索动漫
    final searchResult = await ref
        .read(animeRepositoryProvider)
        .searchAnimes(
          query,
          page,
          selectedTags.isEmpty ? null : selectedTags,
          typeFilter: requestState.typeFilter,
        );
    if (!ref.mounted) {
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
