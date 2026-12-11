import 'dart:async';

import 'package:lumberdash/lumberdash.dart';
import 'package:movies/data/database/models/library_models.dart';
import 'package:movies/data/repositories/comic_repository.dart';
import 'package:movies/data/repositories/library_repository.dart';
import 'package:movies/data/repositories/novel_repository.dart';
import 'package:movies/services/follow/follow_models.dart';
import 'package:movies/services/follow/follow_tracker.dart';

/// 一类追更的调度参数。
class FollowPolicy {
  const FollowPolicy({required this.minInterval, required this.activeWindow});

  /// 同一部作品最短检查间隔
  final Duration minInterval;

  /// 活性窗口：上次「发现更新」在这段时间内，才按 [minInterval] 检查
  final Duration activeWindow;
}

/// 追更轮询调度器。
///
/// 设计（和用户确认过的版本一致）：
/// - **预算**：每个 tick 只检查 1 部，tick 间隔 12 分钟 → 每 6 小时 30 个请求；
/// - **活性窗口**：番 30 天 / 漫画 180 天 / 小说 365 天。窗口内按最小间隔查，
///   窗口外改成 7 天低频探活（否则 split-cour、慢更作品会被永久跳过）；
/// - **最小间隔**：番 6h / 漫画 12h / 小说 24h；
/// - **失败熔断**：同一部连续失败 [maxFailures] 次 → 冷却 1 小时。
///
/// 它只负责「没点开过的作品也能在收藏页看到有更新」；点开时的检查由
/// FollowTracker 直接承担，优先级更高、不受预算限制。
class FollowScheduler {
  FollowScheduler({
    required this.library,
    required this.tracker,
    required this.comicRepository,
    required this.novelRepository,
    this.tick = const Duration(minutes: 12),
  });

  final LibraryRepository library;
  final FollowTracker tracker;
  final Future<ComicRepository> Function() comicRepository;
  final NovelRepository Function() novelRepository;

  /// 每个 tick 的时间间隔（预算 = 1 部 / tick）
  final Duration tick;

  static const FollowPolicy animePolicy = FollowPolicy(
    minInterval: Duration(hours: 6),
    activeWindow: Duration(days: 30),
  );
  static const FollowPolicy comicPolicy = FollowPolicy(
    minInterval: Duration(hours: 12),
    activeWindow: Duration(days: 180),
  );
  static const FollowPolicy novelPolicy = FollowPolicy(
    minInterval: Duration(hours: 24),
    activeWindow: Duration(days: 365),
  );

  /// 窗口外的低频探活间隔
  static const Duration _probeInterval = Duration(days: 7);

  /// 连续失败多少次后冷却
  static const int maxFailures = 3;
  static const Duration _cooldown = Duration(hours: 1);

  Timer? _timer;
  Timer? _kickTimer;
  bool _busy = false;
  final Map<String, int> _failures = {};
  final Map<String, DateTime> _cooldownUntil = {};

  bool get isRunning => _timer != null;

  /// [firstDelay]：首轮延后，避开启动时的首页请求与规则加载；
  /// 之后每个 [tick] 只检查一部。
  void start({Duration firstDelay = const Duration(seconds: 45)}) {
    if (_timer != null) return;
    _timer = Timer.periodic(tick, (_) => unawaited(_runOnce()));
    _kickTimer = Timer(firstDelay, () => unawaited(_runOnce()));
  }

  void stop() {
    _timer?.cancel();
    _kickTimer?.cancel();
    _timer = null;
    _kickTimer = null;
  }

  FollowPolicy policyOf(LibraryResume row) {
    if (row.isAnime) return animePolicy;
    if (row.isComic) return comicPolicy;
    return novelPolicy;
  }

  /// 跑一轮：挑一部该检查的，检查一次。公开出来便于手动触发/调试。
  Future<FollowCheckResult?> runOnce() => _runOnce();

  Future<FollowCheckResult?> _runOnce() async {
    if (_busy) return null;
    _busy = true;
    try {
      final now = DateTime.now();
      final rows = await library.followFeed(limit: 200);
      final due = [
        for (final row in rows)
          if (_isDue(row, now)) row,
      ]..sort((a, b) => _priority(a).compareTo(_priority(b)));
      if (due.isEmpty) return null;

      final row = due.first;
      return await _check(row, now);
    } catch (e) {
      logError('[Follow] 调度失败: $e');
      return null;
    } finally {
      _busy = false;
    }
  }

  /// 越小越先检查：从没查过的 → 活跃连载（最近发现更新）→ 最久没查的
  int _priority(LibraryResume row) {
    if (row.followCheckedAt == null) return -2;
    // followUpdatedAt 越新越靠前（用负的时间戳排序）
    final updated = row.followUpdatedAt?.millisecondsSinceEpoch ?? 0;
    return -updated ~/ 1000000;
  }

  bool _isDue(LibraryResume row, DateTime now) {
    final uid = row.uid;
    final cooldown = _cooldownUntil[uid];
    if (cooldown != null && now.isBefore(cooldown)) return false;

    final policy = policyOf(row);
    final checked = row.followCheckedAt;
    final updated = row.followUpdatedAt;

    // 窗口外：只做 7 天一次的探活
    final outsideWindow =
        updated != null && now.difference(updated) > policy.activeWindow;
    final interval = outsideWindow ? _probeInterval : policy.minInterval;
    if (checked != null && now.difference(checked) < interval) return false;
    return true;
  }

  Future<FollowCheckResult?> _check(LibraryResume row, DateTime now) async {
    final kind = row.isAnime
        ? FollowKind.anime
        : row.isComic
        ? FollowKind.comic
        : FollowKind.novel;

    try {
      final result = await switch (kind) {
        FollowKind.anime =>
          row.bangumiId == null
              ? null
              : await tracker.checkAnime(row.bangumiId!, force: true),
        FollowKind.comic => await _checkComic(row),
        FollowKind.novel => await _checkNovel(row),
      };
      _failures.remove(row.uid);
      return result;
    } catch (e) {
      final count = (_failures[row.uid] ?? 0) + 1;
      _failures[row.uid] = count;
      logError('[Follow] 检查失败 ${row.uid} ($count/${maxFailures}): $e');
      if (count >= maxFailures) {
        _cooldownUntil[row.uid] = now.add(_cooldown);
        _failures.remove(row.uid);
        logMessage('[Follow] ${row.uid} 进入冷却 ${_cooldown.inMinutes} 分钟');
      }
      return null;
    }
  }

  Future<FollowCheckResult?> _checkComic(LibraryResume row) async {
    final sourceKey = row.sourceKey;
    final comicId = row.remoteId;
    if (sourceKey == null || comicId == null) return null;
    final repo = await comicRepository();
    final chapters = await repo.loadChapters(sourceKey, comicId);
    return tracker.observe(
      row: row,
      kind: FollowKind.comic,
      units: [
        for (final chapter in chapters)
          FollowUnit(id: chapter.epId, title: chapter.title),
      ],
    );
  }

  Future<FollowCheckResult?> _checkNovel(LibraryResume row) async {
    final sourceKey = row.sourceKey;
    final bookId = row.remoteId;
    if (sourceKey == null || bookId == null) return null;
    final detail = await novelRepository().loadInfo(sourceKey, bookId);
    return tracker.observe(
      row: row,
      kind: FollowKind.novel,
      units: [
        for (final chapter in detail.chapters)
          FollowUnit(id: chapter.chapterId, title: chapter.title),
      ],
    );
  }
}
