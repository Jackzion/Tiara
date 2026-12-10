import 'package:drift/drift.dart';
import 'package:movies/data/database/drift/anime_database.dart';
import 'package:movies/data/database/models/gallery_models.dart';

/// 图库索引表的 SQL 实现。
///
/// 刻意不走 drift 的 table 声明：新增一张表要重跑 build_runner 生成
/// `anime_database.g.dart`，而图库只用到简单聚合/分页，手写 SQL 更轻，
/// 也不用把 9 个方法塞进 `IDatabase`。建表语句放在 `AnimeDatabase` 的迁移里，
/// 与 schemaVersion 一起管理。
class GalleryDao implements GalleryStore {
  GalleryDao(this._db);

  final AnimeDatabase _db;

  @override
  Future<List<GalleryWork>> works({String? query, GalleryKind? kind}) async {
    final where = <String>[];
    final vars = <Variable<Object>>[];

    if (kind != null) {
      where.add('kind = ?');
      vars.add(Variable.withString(kind.dir));
    }
    final keyword = _like(query);
    if (keyword != null) {
      where.add(
        '(work_title LIKE ? OR file_name LIKE ? OR CAST(bangumi_id AS TEXT) LIKE ?)',
      );
      vars.addAll([
        Variable.withString(keyword),
        Variable.withString(keyword),
        Variable.withString(keyword),
      ]);
    }

    final rows = await _db.customSelect('''
SELECT kind,
       work_title,
       MAX(bangumi_id) AS bangumi_id,
       COUNT(*)        AS file_count,
       MAX(saved_at)   AS last_at
FROM gallery_image
${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}
GROUP BY kind, work_title
ORDER BY kind ASC, work_title COLLATE NOCASE ASC
''', variables: vars).get();

    return [
      for (final row in rows)
        GalleryWork(
          kind: GalleryKind.fromDir(row.data['kind'] as String),
          workTitle: row.data['work_title'] as String,
          bangumiId: row.data['bangumi_id'] as int?,
          fileCount: row.data['file_count'] as int,
          lastSavedAt: _dateTime(row.data['last_at']),
        ),
    ];
  }

  @override
  Future<List<GalleryChapter>> chapters({
    required GalleryKind kind,
    required String workTitle,
  }) async {
    final rows = await _db
        .customSelect(
          '''
SELECT chapter_title,
       COUNT(*)      AS file_count,
       MIN(page_index) AS first_page
FROM gallery_image
WHERE kind = ? AND work_title = ?
GROUP BY chapter_title
ORDER BY first_page ASC, chapter_title COLLATE NOCASE ASC
''',
          variables: [
            Variable.withString(kind.dir),
            Variable.withString(workTitle),
          ],
        )
        .get();

    return [
      for (final row in rows)
        GalleryChapter(
          chapterTitle: row.data['chapter_title'] as String?,
          fileCount: row.data['file_count'] as int,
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
    final where = <String>[];
    final vars = <Variable<Object>>[];

    if (kind != null) {
      where.add('kind = ?');
      vars.add(Variable.withString(kind.dir));
    }
    if (workTitle != null) {
      where.add('work_title = ?');
      vars.add(Variable.withString(workTitle));
    }
    if (chapterTitle != null) {
      // null 表示「未分类」
      if (chapterTitle.isEmpty) {
        where.add('(chapter_title IS NULL OR chapter_title = \'\')');
      } else {
        where.add('chapter_title = ?');
        vars.add(Variable.withString(chapterTitle));
      }
    }
    final keyword = _like(query);
    if (keyword != null) {
      where.add(
        '(work_title LIKE ? OR file_name LIKE ? OR CAST(bangumi_id AS TEXT) LIKE ?)',
      );
      vars.addAll([
        Variable.withString(keyword),
        Variable.withString(keyword),
        Variable.withString(keyword),
      ]);
    }
    final whereSql = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';

    final countRow = await _db
        .customSelect(
          'SELECT COUNT(*) AS c FROM gallery_image $whereSql',
          variables: vars,
        )
        .getSingle();
    final total = (countRow.data['c'] as int?) ?? 0;
    if (total == 0) {
      return GalleryPage.empty;
    }

    final rows = await _db
        .customSelect(
          '''
SELECT path, kind, work_title, chapter_title, page_index, bangumi_id,
       file_name, bytes, saved_at
FROM gallery_image
$whereSql
ORDER BY work_title COLLATE NOCASE ASC, chapter_title COLLATE NOCASE ASC,
         page_index ASC, file_name ASC
LIMIT ? OFFSET ?
''',
          variables: [
            ...vars,
            Variable.withInt(limit),
            Variable.withInt(offset),
          ],
        )
        .get();

    return GalleryPage(
      total: total,
      items: [
        for (final row in rows)
          GalleryImageRow(
            path: row.data['path'] as String,
            kind: GalleryKind.fromDir(row.data['kind'] as String),
            workTitle: row.data['work_title'] as String,
            chapterTitle: row.data['chapter_title'] as String?,
            pageIndex: (row.data['page_index'] as int?) ?? 0,
            bangumiId: row.data['bangumi_id'] as int?,
            fileName: row.data['file_name'] as String,
            bytes: (row.data['bytes'] as int?) ?? 0,
            savedAt: _dateTime(row.data['saved_at']) ?? DateTime(1970),
          ),
      ],
    );
  }

  @override
  Future<GalleryStats> stats() async {
    final row = await _db.customSelect('''
SELECT COUNT(*)                          AS file_count,
       COALESCE(SUM(bytes), 0)            AS total_bytes,
       COUNT(DISTINCT kind || '/' || work_title) AS work_count
FROM gallery_image
''').getSingle();
    return GalleryStats(
      workCount: (row.data['work_count'] as int?) ?? 0,
      fileCount: (row.data['file_count'] as int?) ?? 0,
      totalBytes: (row.data['total_bytes'] as int?) ?? 0,
    );
  }

  @override
  Future<Set<String>> indexedPaths() async {
    final rows = await _db.customSelect('SELECT path FROM gallery_image').get();
    return {for (final row in rows) row.data['path'] as String};
  }

  @override
  Future<void> upsert(GalleryImageRow row) async {
    await _db.customStatement(
      '''
INSERT INTO gallery_image
  (path, kind, work_title, chapter_title, page_index, bangumi_id,
   file_name, bytes, saved_at)
VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
ON CONFLICT(path) DO UPDATE SET
  kind = excluded.kind,
  work_title = excluded.work_title,
  chapter_title = excluded.chapter_title,
  page_index = excluded.page_index,
  bangumi_id = excluded.bangumi_id,
  file_name = excluded.file_name,
  bytes = excluded.bytes,
  saved_at = excluded.saved_at
''',
      [
        Variable.withString(row.path),
        Variable.withString(row.kind.dir),
        Variable.withString(row.workTitle),
        Variable<String>(row.chapterTitle),
        Variable.withInt(row.pageIndex),
        Variable<int>(row.bangumiId),
        Variable.withString(row.fileName),
        Variable.withInt(row.bytes),
        Variable.withInt(row.savedAt.millisecondsSinceEpoch ~/ 1000),
      ],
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
      final marks = List.filled(chunk.length, '?').join(',');
      await _db.customStatement(
        'DELETE FROM gallery_image WHERE path IN ($marks)',
        [for (final path in chunk) Variable.withString(path)],
      );
    }
  }

  @override
  Future<Map<String, int>> libraryTitleToBangumiId() async {
    final rows = await _db.customSelect('''
SELECT title, MAX(bangumi_id) AS bangumi_id
FROM library_entry
WHERE bangumi_id IS NOT NULL
GROUP BY title
''').get();
    return {
      for (final row in rows)
        if (row.data['bangumi_id'] != null)
          row.data['title'] as String: row.data['bangumi_id'] as int,
    };
  }

  static String? _like(String? query) {
    final q = query?.trim();
    if (q == null || q.isEmpty) return null;
    // 不转义 % 与 _：SQL 没声明 ESCAPE，转了反而匹配不到（含 `7.1_p004` 这类查询）
    return '%$q%';
  }

  static DateTime? _dateTime(Object? value) {
    if (value is! int) return null;
    return DateTime.fromMillisecondsSinceEpoch(value * 1000);
  }
}
