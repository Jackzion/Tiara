import 'package:drift/drift.dart';
import 'package:movies/data/database/drift/anime_database.dart';
import 'package:movies/data/database/models/gallery_models.dart';

/// 图库索引表的 drift 实现（全部 typed 查询，不写裸 SQL）。
///
/// 注意两套 select API 的差异（drift 2.35）：
/// - `selectOnly(...)` → `SelectStatement`：`where(Expression)`、`orderBy(List<OrderingTerm>)`
/// - `select(...)`     → `SimpleSelectStatement`：`where((t) => …)`、`orderBy([(t) => …])`
class GalleryDao implements GalleryStore {
  GalleryDao(this._db);

  final AnimeDatabase _db;

  $GalleryImageTable get _t => _db.galleryImage;

  @override
  Future<List<GalleryWork>> works({String? query, GalleryKind? kind}) async {
    final fileCount = countAll();
    final maxBangumi = _t.bangumiId.max();
    final lastSaved = _t.savedAt.max();

    final builder = _db.selectOnly(_t)
      ..addColumns([_t.kind, _t.workTitle, maxBangumi, fileCount, lastSaved])
      ..groupBy([_t.kind, _t.workTitle])
      ..orderBy([
        OrderingTerm.asc(_t.kind),
        OrderingTerm.asc(_t.workTitle.collate(Collate.noCase)),
      ]);
    final filter = _filter(kind: kind, search: query);
    if (filter != null) builder.where(filter);

    final rows = await builder.get();
    return [
      for (final row in rows)
        GalleryWork(
          kind: GalleryKind.fromDir(row.read(_t.kind)!),
          workTitle: row.read(_t.workTitle)!,
          bangumiId: row.read(maxBangumi),
          fileCount: row.read(fileCount) ?? 0,
          lastSavedAt: row.read(lastSaved),
        ),
    ];
  }

  @override
  Future<List<GalleryChapter>> chapters({
    required GalleryKind kind,
    required String workTitle,
  }) async {
    final fileCount = countAll();
    final firstPage = _t.pageIndex.min();

    final rows =
        await (_db.selectOnly(_t)
              ..addColumns([_t.chapterTitle, fileCount, firstPage])
              ..where(_t.kind.equals(kind.dir) & _t.workTitle.equals(workTitle))
              ..groupBy([_t.chapterTitle])
              ..orderBy([
                OrderingTerm.asc(firstPage),
                OrderingTerm.asc(_t.chapterTitle.collate(Collate.noCase)),
              ]))
            .get();

    return [
      for (final row in rows)
        GalleryChapter(
          chapterTitle: row.read(_t.chapterTitle),
          fileCount: row.read(fileCount) ?? 0,
        ),
    ];
  }

  @override
  Future<GalleryPage> images({
    GalleryKind? kind,
    String? workTitle,
    String? chapterTitle,
    String? query,
    int limit = 24,
    int offset = 0,
  }) async {
    final filter = _filter(
      kind: kind,
      workTitle: workTitle,
      chapterTitle: chapterTitle,
      search: query,
    );

    final total = countAll();
    final countBuilder = _db.selectOnly(_t)..addColumns([total]);
    if (filter != null) countBuilder.where(filter);
    final countRow = await countBuilder.getSingle();
    final totalCount = countRow.read(total) ?? 0;
    if (totalCount == 0) return GalleryPage.empty;

    final builder = _db.select(_t)
      ..orderBy([
        (t) => OrderingTerm.asc(t.workTitle.collate(Collate.noCase)),
        (t) => OrderingTerm.asc(t.chapterTitle.collate(Collate.noCase)),
        (t) => OrderingTerm.asc(t.pageIndex),
        (t) => OrderingTerm.asc(t.fileName),
      ])
      ..limit(limit, offset: offset);
    if (filter != null) builder.where((_) => filter);

    final rows = await builder.get();
    return GalleryPage(
      total: totalCount,
      items: [
        for (final row in rows)
          GalleryImageRow(
            path: row.path,
            kind: GalleryKind.fromDir(row.kind),
            workTitle: row.workTitle,
            chapterTitle: row.chapterTitle,
            pageIndex: row.pageIndex,
            bangumiId: row.bangumiId,
            fileName: row.fileName,
            bytes: row.bytes,
            savedAt: row.savedAt,
          ),
      ],
    );
  }

  @override
  Future<GalleryStats> stats() async {
    final fileCount = countAll();
    final totalBytes = _t.bytes.sum();
    final row = await (_db.selectOnly(
      _t,
    )..addColumns([fileCount, totalBytes])).getSingle();

    return GalleryStats(
      // 作品数 = group by(kind, work_title) 的组数
      workCount: (await works()).length,
      fileCount: row.read(fileCount) ?? 0,
      totalBytes: row.read(totalBytes) ?? 0,
    );
  }

  @override
  Future<Set<String>> indexedPaths() async {
    final rows = await (_db.selectOnly(_t)..addColumns([_t.path])).get();
    return {
      for (final row in rows)
        if (row.read(_t.path) != null) row.read(_t.path)!,
    };
  }

  @override
  Future<void> upsert(GalleryImageRow row) async {
    await _db
        .into(_t)
        .insertOnConflictUpdate(
          GalleryImageCompanion.insert(
            path: row.path,
            kind: row.kind.dir,
            workTitle: row.workTitle,
            chapterTitle: Value(row.chapterTitle),
            pageIndex: Value(row.pageIndex),
            bangumiId: Value(row.bangumiId),
            fileName: row.fileName,
            bytes: Value(row.bytes),
            savedAt: row.savedAt,
          ),
        );
  }

  @override
  Future<void> deleteByPath(String path) => deleteByPaths([path]);

  @override
  Future<void> deleteByPaths(Iterable<String> paths) async {
    final list = paths.toList(growable: false);
    if (list.isEmpty) return;
    // 分批 IN，避免 SQLite 变量上限
    const batch = 200;
    for (var start = 0; start < list.length; start += batch) {
      final chunk = list.sublist(
        start,
        start + batch > list.length ? list.length : start + batch,
      );
      await (_db.delete(_t)..where((t) => t.path.isIn(chunk))).go();
    }
  }

  @override
  Future<Map<String, int>> libraryTitleToBangumiId() async {
    final entry = _db.libraryEntry;
    final maxBangumi = entry.bangumiId.max();
    final rows =
        await (_db.selectOnly(entry)
              ..addColumns([entry.title, maxBangumi])
              ..where(entry.bangumiId.isNotNull())
              ..groupBy([entry.title]))
            .get();

    return {
      for (final row in rows)
        if (row.read(entry.title) != null && row.read(maxBangumi) != null)
          row.read(entry.title)!: row.read(maxBangumi)!,
    };
  }

  // ── 过滤条件（列表 / 计数 / 分页共用同一套）──────────────────────

  Expression<bool>? _filter({
    GalleryKind? kind,
    String? workTitle,
    String? chapterTitle,
    String? search,
  }) {
    Expression<bool>? where;

    if (kind != null) {
      where = _and(where, _t.kind.equals(kind.dir));
    }
    if (workTitle != null) {
      where = _and(where, _t.workTitle.equals(workTitle));
    }
    if (chapterTitle != null) {
      // '' 表示「未分类」：chapter_title 为空串或 NULL
      where = _and(
        where,
        chapterTitle.isEmpty
            ? (_t.chapterTitle.isNull() | _t.chapterTitle.equals(''))
            : _t.chapterTitle.equals(chapterTitle),
      );
    }
    final keyword = _like(search);
    if (keyword != null) {
      // 与旧实现一致：作品名 / 文件名 / bangumi id 三路 LIKE
      where = _and(
        where,
        _t.workTitle.like(keyword) |
            _t.fileName.like(keyword) |
            _t.bangumiId.cast<String>().like(keyword),
      );
    }
    return where;
  }

  static Expression<bool> _and(
    Expression<bool>? left,
    Expression<bool> right,
  ) => left == null ? right : (left & right);

  static String? _like(String? query) {
    final q = query?.trim();
    if (q == null || q.isEmpty) return null;
    return '%$q%';
  }
}
