/// 图库（Pictures/Tiara）索引模型。
///
/// 磁盘布局（保存时确定，图库只读不猜）：
///   `comic/<作品名>/<作品名>_<话名>_p005.jpg`
///   `novel/<书名>/<书名>_<章名>_img4.jpg`
///
/// 「话/章」在文件名里而不是目录里，所以图库靠这张索引表来分组、搜索与分页；
/// 老文件由 [GalleryIndexer] 解析文件名补建索引。
library;

/// 图库条目类别：对应磁盘上的两个顶层目录
enum GalleryKind {
  comic('comic', '漫画'),
  novel('novel', '小说');

  const GalleryKind(this.dir, this.label);

  /// 磁盘目录名，同时也是 DB 里 `kind` 列的值
  final String dir;

  /// 界面上的中文名
  final String label;

  static GalleryKind fromDir(String value) => GalleryKind.values.firstWhere(
    (k) => k.dir == value,
    orElse: () => GalleryKind.comic,
  );
}

/// 一个作品（磁盘上的一级目录）
class GalleryWork {
  const GalleryWork({
    required this.kind,
    required this.workTitle,
    required this.fileCount,
    this.bangumiId,
    this.lastSavedAt,
  });

  final GalleryKind kind;

  /// 目录名（保存时的作品名/书名）
  final String workTitle;

  /// 条目 id；本地反查不到时为 null
  final int? bangumiId;

  final int fileCount;
  final DateTime? lastSavedAt;

  /// 树里用于展开状态去重的键
  String get key => '${kind.dir}/$workTitle';
}

/// 一个作品下的一话/一章（从文件名解析出来的分组）
class GalleryChapter {
  const GalleryChapter({required this.chapterTitle, required this.fileCount});

  /// 话名/章名；null 表示文件名解析不出来的「未分类」
  final String? chapterTitle;
  final int fileCount;

  bool get isUnclassified => chapterTitle == null || chapterTitle!.isEmpty;

  String get label => isUnclassified ? '未分类' : chapterTitle!;
}

/// 索引表里的一行（= 一张图）
class GalleryImageRow {
  const GalleryImageRow({
    required this.path,
    required this.kind,
    required this.workTitle,
    required this.fileName,
    required this.pageIndex,
    required this.bytes,
    required this.savedAt,
    this.chapterTitle,
    this.bangumiId,
  });

  /// 绝对路径（主键，重扫幂等）
  final String path;
  final GalleryKind kind;
  final String workTitle;

  /// 话名/章名（可为空 → 未分类）
  final String? chapterTitle;

  /// 页序号（1 起；0 表示未解析出来）
  final int pageIndex;

  final int? bangumiId;
  final String fileName;
  final int bytes;
  final DateTime savedAt;

  String get chapterLabel =>
      (chapterTitle == null || chapterTitle!.isEmpty) ? '未分类' : chapterTitle!;
}

/// 保存时写给索引器/索引表的最小上下文
class GalleryIndexInput {
  const GalleryIndexInput({
    required this.kind,
    required this.workTitle,
    this.chapterTitle,
    this.pageIndex = 0,
    this.bangumiId,
  });

  final GalleryKind kind;
  final String workTitle;
  final String? chapterTitle;
  final int pageIndex;
  final int? bangumiId;
}

/// 图库总览（页头用）
class GalleryStats {
  const GalleryStats({
    required this.workCount,
    required this.fileCount,
    required this.totalBytes,
  });

  final int workCount;
  final int fileCount;
  final int totalBytes;

  static const empty = GalleryStats(workCount: 0, fileCount: 0, totalBytes: 0);
}

/// 分页结果
class GalleryPage {
  const GalleryPage({required this.items, required this.total});

  final List<GalleryImageRow> items;
  final int total;

  static const empty = GalleryPage(items: [], total: 0);
}

/// 数据访问接口（由 drift 实现；图库页只依赖它，方便将来换存储）
abstract class GalleryStore {
  /// 作品列表（按类别 + 作品名分组）；[query] 命中作品名/文件名/id 任一
  Future<List<GalleryWork>> works({String? query, GalleryKind? kind});

  /// 某个作品下的话/章分组
  Future<List<GalleryChapter>> chapters({
    required GalleryKind kind,
    required String workTitle,
  });

  /// 图片分页查询；[query] 非空时跨作品搜索
  Future<GalleryPage> images({
    GalleryKind? kind,
    String? workTitle,
    String? chapterTitle,
    String? query,
    int limit = 24,
    int offset = 0,
  });

  /// 总览统计
  Future<GalleryStats> stats();

  /// 已索引的全部路径（扫描时跳过，避免重复解析）
  Future<Set<String>> indexedPaths();

  /// 写入/更新一行
  Future<void> upsert(GalleryImageRow row);

  Future<void> deleteByPath(String path);

  Future<void> deleteByPaths(Iterable<String> paths);

  /// `library_entry.title → bangumiId`，用于把磁盘目录映射回条目
  Future<Map<String, int>> libraryTitleToBangumiId();
}
