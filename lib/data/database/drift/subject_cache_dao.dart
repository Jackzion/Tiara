import 'package:drift/drift.dart';
import 'package:movies/data/database/drift/anime_database.dart';
import 'package:movies/data/database/models/cached_subject.dart';

/// `subject_cache` 表的 DAO：详情快照的读写与滚动清理。
///
/// 这张表是**纯缓存**，可以整条删除；清理时永远保留 library_entry 里出现过的
/// bangumiId（收藏/续看的条目不淘汰）。
class SubjectCacheDao {
  SubjectCacheDao(this._db);

  final AnimeDatabase _db;

  /// 写生成表类型（写 DSL 的 `SubjectCache` 会丢掉表实现）
  $SubjectCacheTable get _t => _db.subjectCache;

  Future<CachedSubject?> read(int bangumiId) async {
    final row =
        await (_db.select(_t)
              ..where((t) => t.bangumiId.equals(bangumiId))
              ..limit(1))
            .getSingleOrNull();
    if (row == null) return null;
    return CachedSubject(
      bangumiId: row.bangumiId,
      payload: row.payloadJson,
      fetchedAt: row.fetchedAt,
    );
  }

  Future<void> write(int bangumiId, String payload, DateTime fetchedAt) async {
    await _db
        .into(_t)
        .insertOnConflictUpdate(
          SubjectCacheCompanion.insert(
            bangumiId: Value(bangumiId),
            payloadJson: payload,
            fetchedAt: fetchedAt,
          ),
        );
  }

  /// 删除 [from, to) 时间窗内、且不属于 library 的缓存行（每日滚动清理）
  Future<void> evictWindow({
    required DateTime from,
    required DateTime to,
  }) async {
    final entry = _db.libraryEntry;
    final keepIds = _db.selectOnly(entry)
      ..addColumns([entry.bangumiId])
      ..where(entry.bangumiId.isNotNull());

    await (_db.delete(_t)..where(
          (t) =>
              t.fetchedAt.isBiggerOrEqualValue(from) &
              t.fetchedAt.isSmallerThanValue(to) &
              t.bangumiId.isNotInQuery(keepIds),
        ))
        .go();
  }

  /// 超出容量时，按最旧优先淘汰非 library 条目，最多删 [batch] 条
  Future<void> trim({required int keep, int batch = 200}) async {
    final total = await count();
    if (total <= keep) return;
    final excess = (total - keep).clamp(1, batch);

    final entry = _db.libraryEntry;
    final keepIds = _db.selectOnly(entry)
      ..addColumns([entry.bangumiId])
      ..where(entry.bangumiId.isNotNull());

    final victims =
        await (_db.selectOnly(_t)
              ..addColumns([_t.bangumiId])
              ..where(_t.bangumiId.isNotInQuery(keepIds))
              ..orderBy([OrderingTerm.asc(_t.fetchedAt)])
              ..limit(excess))
            .get();
    final ids = [
      for (final row in victims)
        if (row.read(_t.bangumiId) != null) row.read(_t.bangumiId)!,
    ];
    if (ids.isEmpty) return;
    await (_db.delete(_t)..where((t) => t.bangumiId.isIn(ids))).go();
  }

  Future<int> count() async {
    final total = countAll();
    final row = await (_db.selectOnly(_t)..addColumns([total])).getSingle();
    return row.read(total) ?? 0;
  }
}
