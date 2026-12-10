import 'dart:io';

import 'package:lumberdash/lumberdash.dart';
import 'package:movies/data/database/models/gallery_models.dart';
import 'package:path/path.dart' as p;

/// 扫描结果
class GalleryScanResult {
  const GalleryScanResult({this.imported = 0, this.removed = 0});

  final int imported;
  final int removed;
}

/// 把 `Pictures/Tiara` 里的图片补建进索引表。
///
/// 只用于「历史文件」与「外部放进来的文件」：新保存的图片由 `ImageSaver`
/// 落盘时直接写行，不经过这里。
///
/// 文件名解析（与 `ImageSaver` 的命名规则对应）：
///   `<作品>_<话名>_p005.jpg` → chapter=话名, page=5
///   `<书名>_<章名>_img4.jpg` → chapter=章名, page=4
/// 老布局（目录名里带话名，如 `comic/作品_第28.1话/作品_第28.1话_p005.jpg`）
/// 会被归一化：作品 = `作品`、话名 = `第28.1话`，与新布局合并成一棵树。
class GalleryIndexer {
  GalleryIndexer({required this.store, required this.rootDir});

  final GalleryStore store;
  final Future<Directory> Function() rootDir;

  static const Set<String> _imageExts = {
    '.jpg',
    '.jpeg',
    '.png',
    '.webp',
    '.gif',
    '.bmp',
    '.avif',
  };

  Future<GalleryScanResult> scan({bool prune = true}) async {
    final root = await rootDir();
    final indexed = await store.indexedPaths();
    final titleToId = await store.libraryTitleToBangumiId();
    final seen = <String>{};
    var imported = 0;

    for (final kind in GalleryKind.values) {
      final kindDir = Directory(p.join(root.path, kind.dir));
      if (!await kindDir.exists()) continue;

      await for (final workEntity in kindDir.list(followLinks: false)) {
        if (workEntity is! Directory) continue;
        final folderName = p.basename(workEntity.path);

        await for (final fileEntity in workEntity.list(followLinks: false)) {
          if (fileEntity is! File) continue;
          final path = fileEntity.path;
          if (!_imageExts.contains(p.extension(path).toLowerCase())) continue;
          seen.add(path);
          if (indexed.contains(path)) continue;

          final parsed = _parseName(folderName, p.basename(path));
          final stat = await fileEntity.stat();
          await store.upsert(
            GalleryImageRow(
              path: path,
              kind: kind,
              workTitle: parsed.workTitle,
              chapterTitle: parsed.chapterTitle,
              pageIndex: parsed.pageIndex,
              bangumiId: titleToId[parsed.workTitle] ?? titleToId[folderName],
              fileName: p.basename(path),
              bytes: stat.size,
              savedAt: stat.modified,
            ),
          );
          imported++;
        }
      }
    }

    var removed = 0;
    if (prune) {
      final stale = indexed.difference(seen);
      if (stale.isNotEmpty) {
        await store.deleteByPaths(stale);
        removed = stale.length;
        logMessage('GalleryIndexer: 清理 ${stale.length} 条已失效索引');
      }
    }
    return GalleryScanResult(imported: imported, removed: removed);
  }

  /// 从目录名 + 文件名还原 (作品, 话名, 页号)
  ({String workTitle, String? chapterTitle, int pageIndex}) _parseName(
    String folderName,
    String fileName,
  ) {
    final stem = p.basenameWithoutExtension(fileName);

    // 1) 去掉目录名前缀（新布局：文件名带作品名）
    var rest = stem;
    final prefix = '${folderName}_';
    if (rest.startsWith(prefix)) {
      rest = rest.substring(prefix.length);
    }

    // 2) 尾部的 `_p005` / `_img4`（老布局里可能就在开头，如 `img4`）
    var page = 0;
    final pageMatch = RegExp(r'(?:^|[_-])(?:p|img)(\d+)$').firstMatch(rest);
    if (pageMatch != null) {
      page = int.tryParse(pageMatch.group(1)!) ?? 0;
      rest = rest.substring(0, pageMatch.start);
    }

    var workTitle = folderName;
    String? chapter = rest.isEmpty ? null : rest;

    // 3) 老布局：目录名里带话名（`作品_第28.1话`），文件名只剩 `p005`
    if (chapter == null) {
      final underscore = folderName.lastIndexOf('_');
      if (underscore > 0 && underscore < folderName.length - 1) {
        workTitle = folderName.substring(0, underscore);
        chapter = folderName.substring(underscore + 1);
      }
    }

    return (workTitle: workTitle, chapterTitle: chapter, pageIndex: page);
  }
}
