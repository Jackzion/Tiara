import 'package:lumberdash/lumberdash.dart';
import 'package:movies/data/database/models/library_models.dart';
import 'package:movies/data/repositories/library_repository.dart';
import 'package:movies/services/follow/follow_models.dart';

/// 拉取某部番「已播分集」的回调（注入进来，让判定逻辑不依赖网络）。
typedef EpisodeLoader = Future<List<FollowUnit>> Function(int bangumiId);

/// 追更判定：**唯一**一处「怎么算更新」。
///
/// 三个入口（番剧详情页 / 漫画阅读器 / 小说阅读器）都走这里：
/// 阅读器本来就要加载章节表，所以是零额外请求；详情页由 [EpisodeLoader]
/// 拉一次 `/v0/episodes`。
///
/// 判定规则：
/// - 没有基线的第一次检查 → 只写基线，**不报更新**（否则首次全是红点）
/// - 番剧：`已播话数 > 上次看到第几集`
/// - 漫画/小说：`最新单元 id != 上次看到的那一话`
/// - 总数变少（源删章/重排）→ 只更新基线，不报更新
class FollowTracker {
  FollowTracker({
    required this.library,
    required this.loadEpisodes,
    this.minInterval = const Duration(minutes: 5),
  });

  final LibraryRepository library;

  /// 番剧分集拉取（漫画/小说不调用）
  final EpisodeLoader loadEpisodes;

  /// 同一部作品在这个时间内不重复检查（点开→返回→再点开不会重复打）
  final Duration minInterval;

  /// 番剧详情页打开时调用（1 个请求）
  Future<FollowCheckResult?> checkAnime(
    int bangumiId, {
    bool force = false,
  }) async {
    final row = await library.findAnime(bangumiId);
    if (row == null) return null;
    if (!force && _isFresh(row)) return null;
    final units = await loadEpisodes(bangumiId);
    if (units.isEmpty) return null;
    return observe(row: row, kind: FollowKind.anime, units: units);
  }

  /// 漫画阅读器打开时调用（章节表已在手，零请求）
  Future<FollowCheckResult?> checkComic({
    required String sourceKey,
    required String comicId,
    required List<FollowUnit> units,
    bool force = false,
  }) async {
    final row = await library.findComic(sourceKey: sourceKey, comicId: comicId);
    if (row == null) return null;
    if (!force && _isFresh(row)) return null;
    return observe(row: row, kind: FollowKind.comic, units: units);
  }

  /// 小说阅读器打开时调用（目录已在手，零请求）
  Future<FollowCheckResult?> checkNovel({
    required String sourceKey,
    required String bookId,
    required List<FollowUnit> units,
    bool force = false,
  }) async {
    final row = await library.findNovel(sourceKey: sourceKey, bookId: bookId);
    if (row == null) return null;
    if (!force && _isFresh(row)) return null;
    return observe(row: row, kind: FollowKind.novel, units: units);
  }

  /// 纯判定 + 落库（[units] 必须按阅读顺序升序，最后一个是「最新」）
  Future<FollowCheckResult> observe({
    required LibraryResume row,
    required FollowKind kind,
    required List<FollowUnit> units,
  }) async {
    final now = DateTime.now();
    final count = units.length;
    final latest = units.isEmpty ? null : units.last;
    // 有检查时间但从未发现过更新 → 仍然是「已建基线」
    final isBaseline = row.followCheckedAt == null;

    var hasUpdate = false;
    var delta = 0;
    final previousCount = row.latestUnitCount;

    if (!isBaseline && latest != null) {
      if (kind == FollowKind.anime) {
        // 没看过任何一集时，以「上次检查到的集数」为基线，
        // 否则第一次发现更新会把整季都算成新增
        final read = row.lastEpisode ?? previousCount ?? 0;
        if (count > read) {
          hasUpdate = true;
          delta = count - read;
        }
      } else {
        final previousLatest = row.latestUnitId ?? row.lastUnitId;
        if (latest.id != previousLatest) {
          hasUpdate = true;
          final grew = previousCount != null && count > previousCount;
          delta = grew ? count - previousCount : 1;
        }
      }
    }

    try {
      await library.saveFollowState(
        LibraryFollowState(
          uid: row.uid,
          latestUnitCount: count,
          latestUnitId: latest?.id,
          latestUnitTitle: latest?.title,
          checkedAt: now,
          // 只有真的发现更新才刷新活性时间
          updatedAt: hasUpdate ? now : null,
        ),
      );
    } catch (e) {
      logError('[Follow] 写追更状态失败 ${row.uid}: $e');
    }

    logMessage(
      '[Follow] ${row.uid} kind=$kind count=$count '
      'baseline=$isBaseline update=$hasUpdate +$delta',
    );
    return FollowCheckResult(
      hasUpdate: hasUpdate,
      delta: delta,
      isBaseline: isBaseline,
      unitCount: count,
      previousCount: previousCount,
      latestTitle: latest?.title,
    );
  }

  bool _isFresh(LibraryResume row) {
    final at = row.followCheckedAt;
    if (at == null) return false;
    return DateTime.now().difference(at) < minInterval;
  }
}
