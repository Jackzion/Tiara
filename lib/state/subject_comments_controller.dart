import 'package:movies/data/models/subject_comment.dart';
import 'package:movies/providers.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'subject_comments_controller.g.dart';

/// 条目短评列表状态
class SubjectCommentsState {
  const SubjectCommentsState({
    this.items = const [],
    this.total = 0,
    this.loadingMore = false,
    this.loadMoreFailed = false,
  });

  /// 已加载的短评（首屏 20 条，之后逐页追加）
  final List<SubjectComment> items;

  /// 服务端总条数
  final int total;

  /// 正在加载下一页
  final bool loadingMore;

  /// 加载下一页失败（旧数据保留，只标记，UI 给「重试」）
  final bool loadMoreFailed;

  /// 还有下一页可拉
  bool get hasMore => items.length < total;

  SubjectCommentsState copyWith({
    List<SubjectComment>? items,
    int? total,
    bool? loadingMore,
    bool? loadMoreFailed,
  }) {
    return SubjectCommentsState(
      items: items ?? this.items,
      total: total ?? this.total,
      loadingMore: loadingMore ?? this.loadingMore,
      loadMoreFailed: loadMoreFailed ?? this.loadMoreFailed,
    );
  }
}

/// 条目短评控制器：分页拉取（每页 20 条）。
///
/// - 首屏随详情页区块出现时加载
/// - `loadMore()` 滚动到底追加下一页；失败保留已加载数据
/// - 评论时效性强，不进 subject_cache 快照
@riverpod
class SubjectCommentsController extends _$SubjectCommentsController {
  static const pageSize = 20;

  int _offset = 0;
  bool _fetchingMore = false;

  @override
  Future<SubjectCommentsState> build(int subjectId) async {
    _offset = 0;
    final page = await _fetchPage(0);
    _offset = page.items.length;
    return SubjectCommentsState(items: page.items, total: page.total);
  }

  /// 追加下一页（并发调用合并为一次）
  Future<void> loadMore() async {
    final current = state.value;
    if (current == null ||
        _fetchingMore ||
        current.loadingMore ||
        !current.hasMore) {
      return;
    }
    _fetchingMore = true;
    state = AsyncData(current.copyWith(loadingMore: true, loadMoreFailed: false));
    try {
      final page = await _fetchPage(_offset);
      _offset += page.items.length;
      if (!ref.mounted) return;
      state = AsyncData(
        (state.value ?? current).copyWith(
          items: [...?state.value?.items, ...page.items],
          total: page.total,
          loadingMore: false,
        ),
      );
    } catch (_) {
      if (!ref.mounted) return;
      // 旧数据继续用，只标记失败
      state = AsyncData(
        (state.value ?? current).copyWith(
          loadingMore: false,
          loadMoreFailed: true,
        ),
      );
    } finally {
      _fetchingMore = false;
    }
  }

  Future<SubjectCommentPage> _fetchPage(int offset) async {
    final response = await ref
        .read(bangumiNextApiServiceProvider)
        .getSubjectComments(subjectId, limit: pageSize, offset: offset);
    final data = response.data;
    if (data is! Map<String, dynamic>) {
      throw Exception('加载短评失败（subjectId: $subjectId）');
    }
    return SubjectCommentPage.fromBangumi(data);
  }
}
