import 'dart:io';
import 'dart:typed_data';

import 'package:lumberdash/lumberdash.dart';
import 'package:movies/data/database/models/gallery_models.dart';
import 'package:movies/utils/dual_path_fetch.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 保存失败的分类（决定 toast 文案，不把原始异常抛给 UI）
enum SaveFailure {
  /// 源文件不存在（漫画页缓存被清、磁盘被移走）
  sourceMissing,

  /// 下载失败（超时 / 403 / 404）
  network,

  /// 磁盘写入失败（权限、空间）
  disk,
  unknown,
}

/// 保存结果：成功带落盘 file，失败带分类与可读原因。
class SaveResult {
  const SaveResult.ok(
    this.file, {
    this.deduped = false,
    this.fileName = '',
  }) : failure = null,
       detail = null;

  const SaveResult.failed(this.failure, this.detail)
    : file = null,
      deduped = false,
      fileName = '';

  final File? file;

  /// 图库里已有一模一样的文件（内容长度相同），本次没有重写
  final bool deduped;

  /// 落盘文件名（不含目录），用于 toast
  final String fileName;

  final SaveFailure? failure;
  final String? detail;

  bool get ok => failure == null;
}

/// 把阅读器里的图片存到「本地图库」。
///
/// 桌面没有系统相册，图库就是图片目录下的普通文件夹：
/// `<Pictures>/Tiara/<分组>/<收藏夹>/<文件名>.<ext>`
/// 例如 `Pictures/Tiara/comic/败犬女主太多了_第7.3话/p007.jpg`。
///
/// - 漫画页本来就在 `comic_cache/` 里 → [saveFile] 直接复制（零网络）
/// - 小说插图是网络图 → [saveUrl] 走双路下载（代理/直连互补）
class ImageSaver {
  ImageSaver._();

  static final ImageSaver instance = ImageSaver._();

  /// 同一目标路径的在途去重：连点「保存」只写一次
  final Map<String, Future<SaveResult>> _inflight = {};

  /// 图库根目录（探测一次后缓存）
  Directory? _root;

  /// 图库索引（由 providers 注入；未注入时只落盘不建索引）
  GalleryStore? _store;

  static const int _maxNameLength = 80;
  static const int _maxAltSuffix = 99;

  /// 注入图库索引（应用启动时调用一次）。
  ///
  /// 保存成功后直接写一行索引，图库页就不用再去扫盘/解析文件名。
  void attachStore(GalleryStore store) {
    _store = store;
  }

  /// 保存一个本地文件（漫画页）。
  Future<SaveResult> saveFile(
    File source, {
    required String saveName,
    required List<String> folders,
    GalleryIndexInput? index,
  }) async {
    if (!await source.exists()) {
      return const SaveResult.failed(SaveFailure.sourceMissing, '源文件不存在');
    }
    late final Uint8List bytes;
    try {
      bytes = await source.readAsBytes();
    } on FileSystemException catch (e) {
      logError('ImageSaver 读源文件失败 ${source.path}: $e');
      return const SaveResult.failed(SaveFailure.sourceMissing, '源文件不可读');
    }
    final target = await _targetFile(saveName, folders, _extOf(source.path));
    final result = await _write(target, bytes);
    await _record(result, index);
    return result;
  }

  /// 下载并保存一个网络图片（小说插图）。
  Future<SaveResult> saveUrl(
    String url, {
    Map<String, String>? headers,
    required String saveName,
    required List<String> folders,
    GalleryIndexInput? index,
  }) async {
    late final Uint8List bytes;
    try {
      bytes = await fetchBytesDualPath(url, headers: headers, logErrors: true);
    } catch (e) {
      logError('ImageSaver 下载失败 $url: $e');
      return SaveResult.failed(SaveFailure.network, _networkMessage(e));
    }
    final target = await _targetFile(
      saveName,
      folders,
      _extOf(Uri.tryParse(url)?.path ?? url),
    );
    final result = await _write(target, bytes);
    await _record(result, index);
    return result;
  }

  /// 落盘成功后写图库索引（失败只记日志，不影响保存结果）
  Future<void> _record(SaveResult result, GalleryIndexInput? input) async {
    final store = _store;
    final file = result.file;
    if (store == null || input == null || !result.ok || file == null) return;
    try {
      final stat = await file.stat();
      await store.upsert(
        GalleryImageRow(
          path: file.path,
          kind: input.kind,
          workTitle: input.workTitle,
          chapterTitle: input.chapterTitle,
          pageIndex: input.pageIndex,
          bangumiId: input.bangumiId,
          fileName: p.basename(file.path),
          bytes: stat.size,
          savedAt: DateTime.now(),
        ),
      );
    } catch (e) {
      logError('ImageSaver 写图库索引失败 ${file.path}: $e');
    }
  }

  /// 在系统文件管理器里定位目录（toast 的「打开目录」用）。
  Future<void> revealDirectory(String path) async {
    try {
      if (Platform.isWindows) {
        await Process.run('explorer', [path]);
      } else if (Platform.isMacOS) {
        await Process.run('open', [path]);
      } else {
        await Process.run('xdg-open', [path]);
      }
    } catch (e) {
      logError('ImageSaver 打开目录失败 $path: $e');
    }
  }

  // ── 路径 ────────────────────────────────────────────────

  /// 图库根目录：Pictures/Tiara → Downloads/Tiara → appSupport/Tiara
  Future<Directory> galleryRoot() async {
    final cached = _root;
    if (cached != null) return cached;

    final candidates = <Directory>[];
    final home =
        Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    if (home != null && home.isNotEmpty) {
      candidates.add(Directory(p.join(home, 'Pictures', 'Tiara')));
    }
    try {
      final downloads = await getDownloadsDirectory();
      if (downloads != null) {
        candidates.add(Directory(p.join(downloads.path, 'Tiara')));
      }
    } catch (_) {
      // 平台不支持就算了，继续下一个候选
    }
    try {
      final support = await getApplicationSupportDirectory();
      candidates.add(Directory(p.join(support.path, 'Tiara')));
    } catch (_) {
      // 同上
    }

    for (final candidate in candidates) {
      try {
        if (!await candidate.exists()) {
          await candidate.create(recursive: true);
        }
        return _root = candidate;
      } catch (e) {
        logError('ImageSaver 目录不可写 ${candidate.path}: $e');
      }
    }
    return _root = Directory.systemTemp;
  }

  Future<File> _targetFile(
    String saveName,
    List<String> folders,
    String ext,
  ) async {
    final root = await galleryRoot();
    var dir = root;
    for (final folder in folders) {
      final safe = _safeName(folder);
      if (safe.isEmpty) continue;
      dir = Directory(p.join(dir.path, safe));
    }
    final name = _safeName(saveName.isEmpty ? 'image' : saveName);
    return File(p.join(dir.path, '$name.$ext'));
  }

  /// 同名但内容长度不同时另起 `-1`/`-2`，绝不覆盖已有图片。
  Future<File> _uniqueTarget(File target) async {
    final dir = target.parent.path;
    final base = p.basenameWithoutExtension(target.path);
    final ext = p.extension(target.path);
    for (var i = 1; i <= _maxAltSuffix; i++) {
      final candidate = File(p.join(dir, '$base-$i$ext'));
      if (!await candidate.exists()) return candidate;
    }
    return target;
  }

  // ── 落盘 ────────────────────────────────────────────────

  Future<SaveResult> _write(File target, Uint8List bytes) {
    final key = target.path;
    final running = _inflight[key];
    if (running != null) return running;
    final future = _writeNow(target, bytes).whenComplete(() {
      // 必须 block 体：箭头体会把 remove 的返回值（上一个 Future）带进链里
      _inflight.remove(key);
    });
    _inflight[key] = future;
    return future;
  }

  Future<SaveResult> _writeNow(File target, Uint8List bytes) async {
    try {
      await target.parent.create(recursive: true);
      if (await target.exists()) {
        final size = await target.length();
        if (size == bytes.length) {
          return SaveResult.ok(
            target,
            deduped: true,
            fileName: p.basename(target.path),
          );
        }
        final alt = await _uniqueTarget(target);
        await alt.writeAsBytes(bytes, flush: true);
        return SaveResult.ok(alt, fileName: p.basename(alt.path));
      }
      await target.writeAsBytes(bytes, flush: true);
      return SaveResult.ok(target, fileName: p.basename(target.path));
    } on FileSystemException catch (e) {
      logError('ImageSaver 写盘失败 ${target.path}: $e');
      return const SaveResult.failed(SaveFailure.disk, '磁盘写入失败');
    } catch (e) {
      logError('ImageSaver 保存失败 ${target.path}: $e');
      return const SaveResult.failed(SaveFailure.unknown, '未知错误');
    }
  }

  // ── 文件名 ──────────────────────────────────────────────

  /// Windows 非法字符 + 控制字符 → `_`；去掉首尾点与空格，限长。
  String _safeName(String raw) {
    var s = raw
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    while (s.startsWith('.') || s.startsWith(' ')) {
      s = s.substring(1);
    }
    while (s.endsWith('.') || s.endsWith(' ')) {
      s = s.substring(0, s.length - 1);
    }
    if (s.length > _maxNameLength) {
      s = s.substring(0, _maxNameLength);
    }
    return s;
  }

  /// 扩展名：取路径后缀，不认识就按 jpg（图源基本都是 jpg）。
  String _extOf(String path) {
    final ext = p.extension(path).toLowerCase();
    const known = {'.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp', '.avif'};
    if (known.contains(ext)) return ext.substring(1);
    return 'jpg';
  }

  String _networkMessage(Object error) {
    final text = error.toString();
    if (text.contains('HTTP 403')) return '图源拒绝访问（403）';
    if (text.contains('HTTP 404')) return '图片已不存在（404）';
    if (text.contains('Timeout') || text.contains('timeout')) {
      return '连接超时';
    }
    if (text.contains('SocketException')) return '网络不可用';
    return '网络错误';
  }
}
