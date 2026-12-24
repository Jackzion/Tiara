import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movies/data/database/models/library_models.dart';
import 'package:movies/providers.dart';
import 'package:movies/services/follow/anime_episode_source.dart';
import 'package:movies/services/follow/follow_scheduler.dart';
import 'package:movies/services/follow/follow_tracker.dart';

/// 追更相关 provider。
///
/// 刻意用普通 `Provider`（不进 codegen）：加 `@riverpod` 需要重跑
/// build_runner 才能更新 `providers.g.dart`，这里用等价写法绕开。
final animeEpisodeSourceProvider = Provider<AnimeEpisodeSource>((ref) {
  return AnimeEpisodeSource(ref.watch(bangumiApiServiceProvider));
});

final followTrackerProvider = Provider<FollowTracker>((ref) {
  return FollowTracker(
    library: ref.read(libraryRepositoryProvider),
    // 每次拉取时再取当前 source：端点切换后无需重启追更调度器
    loadEpisodes: (id) => ref.read(animeEpisodeSourceProvider).airedEpisodes(id),
  );
});

/// 详情页的追更批注：按 uid（= bangumiId 串）读一行。
///
/// 检查完成后 `ref.invalidate(detailFollowProvider(uid))` 就能刷新批注。
final detailFollowProvider = FutureProvider.family<LibraryResume?, String>((
  ref,
  uid,
) {
  return ref.read(libraryRepositoryProvider).findFollow(uid);
});

/// 收藏/追更 feed（有更新的排最前）。
final followFeedProvider = FutureProvider<List<LibraryResume>>((ref) {
  return ref.read(libraryRepositoryProvider).followFeed();
});

/// 追更轮询（每 12 分钟一个请求预算，见 FollowScheduler）。
///
/// 只在应用启动时 `start()` 一次；provider 销毁时停表。
final followSchedulerProvider = Provider<FollowScheduler>((ref) {
  final scheduler = FollowScheduler(
    library: ref.read(libraryRepositoryProvider),
    tracker: ref.read(followTrackerProvider),
    comicRepository: () => ref.read(comicRepositoryProvider.future),
    novelRepository: () => ref.read(novelRepositoryProvider),
  );
  ref.onDispose(scheduler.stop);
  return scheduler;
});
