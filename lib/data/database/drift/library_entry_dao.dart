import 'package:drift/drift.dart';
import 'package:movies/data/database/drift/anime_database.dart';
import 'package:movies/data/database/models/database_models.dart';

/// `library_entry` 表的 DAO：收藏 / 续看续读 / 追更。
///
/// 这三件事共用同一行（uid = bangumiId 的纯数字串，或 `comic:<源>:<id>`），
/// 所以放在同一个 DAO 里；图库、详情缓存各有自己的 DAO。
class LibraryEntryDao {
  LibraryEntryDao(this._db);

  final AnimeDatabase _db;

  /// 写生成表类型：写成 DSL 的 `LibraryEntry` 会把表实现藏掉
  $LibraryEntryTable get _t => _db.libraryEntry;

  // ── 收藏 ──────────────────────────────────────────────

  Future<List<DBFavorite>> favorites() async {
    final rows =
        await (_db.select(_t)
              ..where((t) => t.favorite.equals(true))
              ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
            .get();
    return rows.map(_toFavorite).toList();
  }

  Future<bool> removeFavorite(int id) async {
    final count = await (_db.delete(_t)..where((t) => t.id.equals(id))).go();
    return count > 0;
  }

  /// 收藏：按 uid 幂等 upsert（同一部番重复收藏不会产生第二行）
  Future<void> saveFavorite(DBFavorite favorite) async {
    final now = DateTime.now();
    await _db
        .into(_t)
        .insert(
          LibraryEntryCompanion.insert(
            uid: _animeUid(favorite.animeId),
            bangumiId: Value(favorite.animeId),
            type: Value(favorite.type),
            title: favorite.title,
            posterUrl: Value(favorite.posterPath),
            favorite: Value(favorite.favorite),
            createdAt: now,
            updatedAt: now,
          ),
          onConflict: DoUpdate(
            (old) => LibraryEntryCompanion(
              bangumiId: Value(favorite.animeId),
              type: favorite.type == null
                  ? const Value.absent()
                  : Value(favorite.type!),
              title: Value(favorite.title),
              posterUrl: Value(favorite.posterPath),
              favorite: Value(favorite.favorite),
              updatedAt: Value(now),
            ),
            target: [_t.uid],
          ),
        );
  }

  // ── 续看 / 续读 ────────────────────────────────────────

  /// 记录「续看/续读」：只更新播放定位与上下文，不动 favorite/createdAt
  Future<void> savePlay(LibraryPlayUpdate update) async {
    final now = DateTime.now();
    await _db
        .into(_t)
        .insert(
          LibraryEntryCompanion.insert(
            uid: update.uid,
            type: Value(update.type),
            bangumiId: Value(update.bangumiId),
            title: update.title,
            posterUrl: Value(update.posterUrl ?? ''),
            favorite: const Value(false),
            createdAt: now,
            updatedAt: now,
            sourceKey: Value(update.sourceKey),
            remoteId: Value(update.remoteId),
            detailUrl: Value(update.detailUrl),
            ruleJson: Value(update.ruleJson),
            roadsJson: Value(update.roadsJson),
            playParamsJson: Value(update.playParamsJson),
            lastRoadIndex: Value(update.lastRoadIndex),
            lastEpisode: Value(update.lastEpisode),
            lastEpisodeUrl: Value(update.lastEpisodeUrl),
            lastUnitId: Value(update.lastUnitId),
            lastUnitTitle: Value(update.lastUnitTitle),
          ),
          onConflict: DoUpdate(
            (old) => LibraryEntryCompanion(
              bangumiId: update.bangumiId != null
                  ? Value(update.bangumiId!)
                  : const Value.absent(),
              type: update.type != null
                  ? Value(update.type!)
                  : const Value.absent(),
              title: Value(update.title),
              posterUrl: update.posterUrl != null
                  ? Value(update.posterUrl!)
                  : const Value.absent(),
              sourceKey: Value(update.sourceKey),
              remoteId: Value(update.remoteId),
              detailUrl: Value(update.detailUrl),
              ruleJson: Value(update.ruleJson),
              roadsJson: Value(update.roadsJson),
              playParamsJson: Value(update.playParamsJson),
              lastRoadIndex: Value(update.lastRoadIndex),
              lastEpisode: Value(update.lastEpisode),
              lastEpisodeUrl: Value(update.lastEpisodeUrl),
              lastUnitId: Value(update.lastUnitId),
              lastUnitTitle: Value(update.lastUnitTitle),
              updatedAt: Value(now),
            ),
            target: [_t.uid],
          ),
        );
  }

  /// 最近播放/阅读（有进度指针的条目），用于「继续观看」
  Future<List<LibraryResume>> recentPlays({int limit = 20}) async {
    final rows =
        await (_db.select(_t)
              ..where(
                (t) => t.lastEpisode.isNotNull() | t.lastUnitId.isNotNull(),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)])
              ..limit(limit))
            .get();
    return rows.map(_toResume).toList();
  }

  Future<LibraryResume?> findAnime(int bangumiId) => _findByUid('$bangumiId');

  Future<LibraryResume?> findComic({
    required String sourceKey,
    required String comicId,
  }) => _findBySource(sourceKey, comicId);

  Future<LibraryResume?> findNovel({
    required String sourceKey,
    required String bookId,
  }) => _findBySource(sourceKey, bookId);

  /// 删除一条书库记录（uid 幂等键）；不存在时静默返回
  Future<void> deleteByUid(String uid) async {
    await (_db.delete(_t)..where((t) => t.uid.equals(uid))).go();
  }

  // ── 追更 ──────────────────────────────────────────────

  /// 写入一次检查结果：只动追更列；`followUpdatedAt` 用 absent 表达
  /// 「没发现更新就不刷新活性时间」。
  Future<void> saveFollowState(LibraryFollowState state) async {
    await (_db.update(_t)..where((t) => t.uid.equals(state.uid))).write(
      LibraryEntryCompanion(
        latestUnitCount: Value(state.latestUnitCount),
        latestUnitId: Value(state.latestUnitId),
        latestUnitTitle: Value(state.latestUnitTitle),
        followCheckedAt: Value(state.checkedAt),
        followUpdatedAt: state.updatedAt == null
            ? const Value.absent()
            : Value(state.updatedAt),
      ),
    );
  }

  Future<LibraryResume?> findFollow(String uid) => _findByUid(uid);

  /// 收藏/追更 feed：**有更新的排最前**。
  ///
  /// 「有没有更新」的语义在 [LibraryResume.hasUpdate]；SQL 只取候选集，
  /// 排序放 Dart（条目量级几十~几百）。
  Future<List<LibraryResume>> followFeed({int limit = 200}) async {
    final rows =
        await (_db.select(_t)
              ..where(
                (t) =>
                    t.lastEpisode.isNotNull() |
                    t.lastUnitId.isNotNull() |
                    t.favorite.equals(true),
              )
              ..limit(limit))
            .get();

    return rows.map(_toResume).toList()..sort((a, b) {
      if (a.hasUpdate != b.hasUpdate) return a.hasUpdate ? -1 : 1;
      final ua = a.followUpdatedAt;
      final ub = b.followUpdatedAt;
      if (ua != null && ub != null) return ub.compareTo(ua);
      if (ua == null && ub != null) return 1;
      if (ua != null && ub == null) return -1;
      return b.updatedAt.compareTo(a.updatedAt);
    });
  }

  // ── 内部 ──────────────────────────────────────────────

  Future<LibraryResume?> _findByUid(String uid) async {
    final row =
        await (_db.select(_t)
              ..where((t) => t.uid.equals(uid))
              ..limit(1))
            .getSingleOrNull();
    return row == null ? null : _toResume(row);
  }

  /// 旧复合 uid 的兜底查找（uid 已收敛为 bangumiId 后按源列查）
  Future<LibraryResume?> _findBySource(
    String sourceKey,
    String remoteId,
  ) async {
    final row =
        await (_db.select(_t)
              ..where(
                (t) =>
                    t.sourceKey.equals(sourceKey) & t.remoteId.equals(remoteId),
              )
              ..orderBy([
                (t) => OrderingTerm(
                  expression: t.bangumiId.isNull(),
                  mode: OrderingMode.asc,
                ),
                (t) => OrderingTerm.desc(t.updatedAt),
              ])
              ..limit(1))
            .getSingleOrNull();
    return row == null ? null : _toResume(row);
  }

  static String _animeUid(int bangumiId) => '$bangumiId';

  /// 旧 UI 模型映射：评分/简介/banner 不再持久化，回源获取
  DBFavorite _toFavorite(LibraryEntryData row) => DBFavorite(
    id: row.id,
    animeId: row.bangumiId ?? 0,
    posterPath: row.posterUrl,
    type: row.type,
    bannerPath: null,
    favorite: row.favorite,
    popularity: 0,
    releaseDate: row.updatedAt,
    title: row.title,
    overview: '',
  );

  LibraryResume _toResume(LibraryEntryData row) => LibraryResume(
    id: row.id,
    uid: row.uid,
    type: row.type,
    bangumiId: row.bangumiId,
    title: row.title,
    posterUrl: row.posterUrl,
    updatedAt: row.updatedAt,
    sourceKey: row.sourceKey,
    remoteId: row.remoteId,
    detailUrl: row.detailUrl,
    ruleJson: row.ruleJson,
    roadsJson: row.roadsJson,
    playParamsJson: row.playParamsJson,
    lastRoadIndex: row.lastRoadIndex,
    lastEpisode: row.lastEpisode,
    lastEpisodeUrl: row.lastEpisodeUrl,
    lastUnitId: row.lastUnitId,
    lastUnitTitle: row.lastUnitTitle,
    favorite: row.favorite,
    latestUnitCount: row.latestUnitCount,
    latestUnitId: row.latestUnitId,
    latestUnitTitle: row.latestUnitTitle,
    followCheckedAt: row.followCheckedAt,
    followUpdatedAt: row.followUpdatedAt,
  );
}
