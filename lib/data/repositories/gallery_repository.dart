import 'dart:io';

import 'package:lumberdash/lumberdash.dart';
import 'package:movies/data/database/models/gallery_models.dart';
import 'package:movies/services/gallery/gallery_indexer.dart';
import 'package:movies/services/image_saver/image_saver.dart';
import 'package:path/path.dart' as p;

/// 图库数据仓库：索引维护 + 树/搜索/分页查询 + 删除。
///
/// UI 只跟它打交道，不再碰文件系统细节。
class GalleryRepository {
  GalleryRepository({
    required this.store,
    required this.rootDir,
    this.pageSize = 24,
  });

  final GalleryStore store;

  /// 图库根目录（复用 ImageSaver 的探测逻辑）
  final Future<Directory> Function() rootDir;

  /// 每页图片数
  final int pageSize;

  bool _indexedThisRun = false;

  GalleryIndexer get _indexer => GalleryIndexer(store: store, rootDir: rootDir);

  // ── 索引 ────────────────────────────────────────────────

  /// 每次进程进图库扫一遍盘：补上「保存时没写索引」的历史文件与外部放进来
  /// 的文件，并清掉已被删除的失效行。
  ///
  /// 不用 prefs 记「已索引」跨进程缓存：那样在「保存过但没打开过图库」的
  /// 会话里会漏行。
  Future<void> ensureIndexed() async {
    if (_indexedThisRun) return;
    _indexedThisRun = true;
    try {
      final result = await _indexer.scan(prune: true);
      if (result.imported > 0 || result.removed > 0) {
        logMessage(
          'GalleryRepository 索引：+${result.imported} / -${result.removed}',
        );
      }
    } catch (e) {
      logError('GalleryRepository 索引失败: $e');
      // 失败不锁定，下次进图库再试
      _indexedThisRun = false;
    }
  }

  /// 手动刷新：重扫 + 清理失效行
  Future<GalleryScanResult> rescan() async {
    final result = await _indexer.scan(prune: true);
    _indexedThisRun = true;
    return result;
  }

  // ── 查询 ────────────────────────────────────────────────

  Future<List<GalleryWork>> works({String? query, GalleryKind? kind}) =>
      store.works(query: query, kind: kind);

  Future<List<GalleryChapter>> chapters(GalleryWork work) =>
      store.chapters(kind: work.kind, workTitle: work.workTitle);

  Future<GalleryPage> images({
    GalleryKind? kind,
    String? workTitle,
    String? chapterTitle,
    String? query,
    required int page,
  }) => store.images(
    kind: kind,
    workTitle: workTitle,
    chapterTitle: chapterTitle,
    query: query,
    limit: pageSize,
    offset: page * pageSize,
  );

  Future<GalleryStats> stats() => store.stats();

  Future<String> rootPath() async => (await rootDir()).path;

  // ── 文件操作 ────────────────────────────────────────────

  /// 永久删除一张图（文件 + 索引行）
  Future<bool> deleteImage(GalleryImageRow row) async {
    try {
      final file = File(row.path);
      if (await file.exists()) {
        await file.delete();
      }
      await store.deleteByPath(row.path);
      return true;
    } catch (e) {
      logError('GalleryRepository 删除失败 ${row.path}: $e');
      return false;
    }
  }

  /// 在资源管理器里定位这张图
  Future<void> revealImage(GalleryImageRow row) =>
      ImageSaver.instance.revealDirectory(p.dirname(row.path));

  /// 打开图库根目录
  Future<void> revealRoot() async =>
      ImageSaver.instance.revealDirectory(await rootPath());
}
