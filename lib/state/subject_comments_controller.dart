import 'package:movies/data/models/subject_comment.dart';
import 'package:movies/providers.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'subject_comments_controller.g.dart';

/// 条目短评列表状态（按页替换，不累加）。
class SubjectCommentsState {
  const SubjectCommentsState({
    this.items = const [],
    this.total = 0,
    this.page = 0,
    this.loading = false,
    this.failed = false,
  });

  /// 每页条数
  static const pageSize = 6;

  /// 当前页的短评
  final List<SubjectComment> items;

  /// 服务端总条数
  final int total;

  /// 当前页（0 起）
  final int page;

  /// 正在翻页
  final bool loading;

  /// 翻页失败（旧页数据仍保留）
  final bool failed;

  int get pageCount {
    if (total <= 0) return 1;
    return (total / pageSize).ceil();
  }

  SubjectCommentsState copyWith({
    List<SubjectComment>? items,
    int? total,
    int? page,
    bool? loading,
    bool? failed,
  }) {
    return SubjectCommentsState(
      items: items ?? this.items,
      total: total ?? this.total,
      page: page ?? this.page,
      loading: loading ?? this.loading,
      failed: failed ?? this.failed,
    );
  }
}

/// 条目短评控制器：按页拉取（每页 20 条），翻页替换当前页。
///
/// - 首屏随「短评」页签出现时加载第 0 页
/// - `goToPage()` 由分页器触发；失败保留当前页数据，只标记 failed
/// - 短评时效性强，不进 subject_cache 快照
@riverpod
class SubjectCommentsController extends _$SubjectCommentsController {
  @override
  Future<SubjectCommentsState> build(int subjectId) async {
    final first = await _fetchPage(0);
    return SubjectCommentsState(items: first.items, total: first.total);
  }

  /// 翻到 [page]（0 起）。
  Future<void> goToPage(int page) async {
    final current = state.value;
    if (current == null || current.loading) return;
    if (page < 0 || page >= current.pageCount || page == current.page) return;
    await _loadPage(page);
  }

  /// 当前页重试（翻页失败后）。
  Future<void> reload() async {
    final current = state.value;
    if (current == null || current.loading) return;
    await _loadPage(current.page);
  }

  Future<void> _loadPage(int page) async {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.copyWith(loading: true, failed: false));
    try {
      final result = await _fetchPage(page * SubjectCommentsState.pageSize);
      if (!ref.mounted) return;
      state = AsyncData(
        SubjectCommentsState(
          items: result.items,
          total: result.total,
          page: page,
        ),
      );
    } catch (_) {
      if (!ref.mounted) return;
      // 旧页数据继续用，只标记失败，由 UI 给「重试」
      state = AsyncData(
        (state.value ?? current).copyWith(loading: false, failed: true),
      );
    }
  }

  Future<SubjectCommentPage> _fetchPage(int offset) async {
    final response = await ref
        .read(bangumiNextApiServiceProvider)
        .getSubjectComments(
          subjectId,
          limit: SubjectCommentsState.pageSize,
          offset: offset,
        );
    final data = response.data;
    if (data is! Map<String, dynamic>) {
      throw Exception('加载短评失败（subjectId: $subjectId）');
    }
    return SubjectCommentPage.fromBangumi(data);
  }
}
