import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:movies/services/update/github_release_client.dart';
import 'package:movies/services/update/update_models.dart';
import 'package:path_provider/path_provider.dart';
import 'package:upgrade_kit/upgrade_kit.dart';

typedef UpdateProgressCallback =
    void Function(double? progress, String message);

/// Android 更新结果。
class AndroidUpdateOutcome {
  const AndroidUpdateOutcome.launched(this.message)
    : installResult = ApkInstallResult.launched;

  const AndroidUpdateOutcome.permissionRequired(this.message)
    : installResult = ApkInstallResult.permissionRequired;

  const AndroidUpdateOutcome.cancelled()
    : installResult = ApkInstallResult.failed,
      message = '已取消更新';

  final ApkInstallResult installResult;
  final String message;
}

/// Android：用 upgrade_kit 完成 APK 下载（带进度 / 取消）、SHA-256 校验与安装。
///
/// - 直连 GitHub 失败、卡住或过慢时自动切换 gh-proxy.com 镜像重下
/// - 下载完成后不会自动安装：这里显式调用 `installApk`，弹窗负责展示结果
///   （`launched` / `permissionRequired` 需授权后再次调用）
class AndroidUpdateInstaller {
  AndroidUpdateInstaller();

  /// 15 秒没有新字节视为卡住
  static const Duration _stallTimeout = Duration(seconds: 15);

  /// 持续低于该速度视为过慢，超过 [_slowGrace] 后切换镜像
  static const int _slowBytesPerSecond = 40 * 1024;
  static const Duration _slowGrace = Duration(seconds: 20);

  ApkDownloadTask? _task;
  StreamSubscription<ApkDownloadProgress>? _progressSub;
  Timer? _watchdog;
  bool _userCancelled = false;
  bool _switchingSource = false;
  String? _downloadedPath;

  /// 下载并安装；失败抛 [UpdateInstallException]，用户取消返回 cancelled。
  Future<AndroidUpdateOutcome> downloadAndInstall(
    UpdateInfo info, {
    required UpdateProgressCallback onProgress,
  }) async {
    _userCancelled = false;
    _downloadedPath = null;

    final tempDir = await getTemporaryDirectory();
    final dir = Directory('${tempDir.path}${Platform.pathSeparator}updates');
    await dir.create(recursive: true);
    final fileName = info.asset.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final filePath = '${dir.path}${Platform.pathSeparator}$fileName';

    final candidates = downloadCandidates(info.asset.url);
    final errors = <String>[];
    for (var i = 0; i < candidates.length; i++) {
      if (_userCancelled) return const AndroidUpdateOutcome.cancelled();
      final mirror = i > 0;
      final url = candidates[i];
      try {
        final existing = File(filePath);
        if (await existing.exists()) {
          await existing.delete();
        }
        onProgress(0, mirror ? '直连失败或过慢，切换镜像下载…' : '正在从 GitHub 下载…');
        final result = await _downloadOnce(
          url,
          filePath,
          mirror: mirror,
          onProgress: onProgress,
        );
        if (_userCancelled) return const AndroidUpdateOutcome.cancelled();
        if (result.status == ApkDownloadState.completed &&
            result.filePath != null) {
          final file = File(result.filePath!);
          await _verifySha256(file, info.asset.sha256Hex);
          _downloadedPath = file.path;
          return await _install(file.path);
        }
        errors.add(
          '${mirror ? '镜像' : 'GitHub'}：${result.errorCode ?? result.status.name}',
        );
        debugPrint(
          '[Update] APK 下载未完成(${url.host}): ${result.status.name} ${result.errorCode}',
        );
      } on UpdateInstallException {
        rethrow;
      } catch (e) {
        errors.add('${mirror ? '镜像' : 'GitHub'}：$e');
        debugPrint('[Update] APK 下载异常(${url.host}): $e');
      }
    }
    if (_userCancelled) return const AndroidUpdateOutcome.cancelled();
    throw UpdateInstallException('下载失败：${errors.join('；')}');
  }

  /// 授权「安装未知应用」返回后再次调用安装（无需重新下载）。
  Future<AndroidUpdateOutcome> installAgain() async {
    final path = _downloadedPath;
    if (path == null || !await File(path).exists()) {
      throw const UpdateInstallException('安装包不存在，请重新下载');
    }
    return _install(path);
  }

  Future<AndroidUpdateOutcome> _install(String path) async {
    // 调用 upgrade_kit 的 installApk 进行安装
    final result = await const UpgradeKit().installApk(path);
    switch (result) {
      case ApkInstallResult.launched:
        return const AndroidUpdateOutcome.launched('已打开系统安装器，请按提示完成安装');
      case ApkInstallResult.permissionRequired:
        return const AndroidUpdateOutcome.permissionRequired(
          '需要允许「安装未知应用」，授权后返回点击「继续安装」',
        );
      case ApkInstallResult.fileNotFound:
        throw const UpdateInstallException('安装包文件不存在或为空，请重新下载');
      case ApkInstallResult.failed:
        throw const UpdateInstallException('无法启动系统安装器');
    }
  }

  Future<ApkDownloadResult> _downloadOnce(
    Uri url,
    String filePath, {
    required bool mirror,
    required UpdateProgressCallback onProgress,
  }) async {
    _switchingSource = false;
    final task = const UpgradeKit().createApkDownload(
      ApkDownloadRequest(
        url: url,
        filePath: filePath,
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 20),
        headers: const {'User-Agent': 'Tiara-Updater'},
      ),
    );
    _task = task;

    final startedAt = DateTime.now();
    var lastProgressAt = startedAt;
    var received = 0;

    _progressSub?.cancel();
    _progressSub = task.progress.listen((p) {
      lastProgressAt = DateTime.now();
      received = p.receivedBytes;
      final prefix = mirror ? '正在从镜像下载' : '正在从 GitHub 下载';
      final total = p.totalBytes;
      onProgress(
        p.fraction?.clamp(0.0, 1.0),
        '$prefix ${_formatBytes(p.receivedBytes)} / ${total != null && total > 0 ? _formatBytes(total) : '未知'}',
      );
    });

    _watchdog?.cancel();
    _watchdog = Timer.periodic(const Duration(seconds: 3), (_) {
      if (_userCancelled || _switchingSource) return;
      final now = DateTime.now();
      final idle = now.difference(lastProgressAt);
      final elapsedMs = now.difference(startedAt).inMilliseconds;
      final tooSlow =
          elapsedMs > _slowGrace.inMilliseconds &&
          received > 0 &&
          received / (elapsedMs / 1000) < _slowBytesPerSecond;
      if (idle > _stallTimeout || tooSlow) {
        debugPrint(
          '[Update] APK 下载${idle > _stallTimeout ? '卡住' : '过慢'}，切换源：$url',
        );
        _switchingSource = true;
        unawaited(task.cancel());
      }
    });

    try {
      return await task.start();
    } finally {
      _watchdog?.cancel();
      _watchdog = null;
      await _progressSub?.cancel();
      _progressSub = null;
      await task.dispose();
      _task = null;
    }
  }

  /// 取消当前下载（关闭弹窗时调用）。
  Future<void> cancel() async {
    _userCancelled = true;
    final task = _task;
    if (task != null) {
      try {
        await task.cancel();
      } catch (_) {}
    }
  }

  Future<void> dispose() async {
    await cancel();
    _watchdog?.cancel();
    await _progressSub?.cancel();
    _progressSub = null;
  }

  static Future<void> _verifySha256(File file, String? expectedHex) async {
    if (expectedHex == null || expectedHex.isEmpty) return;
    final digest = await sha256.bind(file.openRead()).first;
    final actual = digest.toString();
    if (actual.toLowerCase() != expectedHex.toLowerCase()) {
      try {
        await file.delete();
      } catch (_) {}
      throw const UpdateInstallException('安装包校验失败（SHA-256 不一致），已丢弃');
    }
  }
}

/// 桌面端（Windows / macOS / Linux）：Dart 自己下载安装包，
/// 直连失败或速度过慢自动切换 gh-proxy.com 镜像，下载完成后拉起安装包。
class DesktopUpdateDownloader {
  DesktopUpdateDownloader._();

  /// 15 秒没有新字节视为卡死，切换下一个源
  static const Duration _stallTimeout = Duration(seconds: 15);

  /// 持续低于该速度视为「太慢」，超过 [_slowGrace] 后切换源
  static const int _slowBytesPerSecond = 40 * 1024;
  static const Duration _slowGrace = Duration(seconds: 20);

  static Future<File> download(
    UpdateInfo info, {
    required UpdateProgressCallback onProgress,
    CancelToken? cancelToken,
  }) async {
    final tempDir = await getTemporaryDirectory();
    final target = File(
      '${tempDir.path}${Platform.pathSeparator}${info.asset.name}',
    );
    final candidates = downloadCandidates(info.asset.url);
    Object? lastError;

    for (var i = 0; i < candidates.length; i++) {
      final mirror = i > 0;
      try {
        onProgress(0, mirror ? '直连较慢，切换镜像下载…' : '正在从 GitHub 下载…');
        await _downloadOnce(
          candidates[i],
          target,
          mirror: mirror,
          onProgress: onProgress,
          cancelToken: cancelToken,
        );
        await _verifySha256(target, info.asset.sha256Hex);
        return target;
      } on UpdateInstallException {
        rethrow;
      } on _SwitchSourceException catch (e) {
        lastError = e;
        debugPrint('[Update] ${e.message}');
        if (await target.exists()) {
          try {
            await target.delete();
          } catch (_) {}
        }
      } on DioException catch (e) {
        lastError = e;
        debugPrint('[Update] 下载失败(${candidates[i].host}): ${e.message}');
        if (await target.exists()) {
          try {
            await target.delete();
          } catch (_) {}
        }
      }
    }
    throw UpdateInstallException('下载失败：${_friendlyError(lastError)}');
  }

  static Future<void> _downloadOnce(
    Uri url,
    File target, {
    required bool mirror,
    required UpdateProgressCallback onProgress,
    CancelToken? cancelToken,
  }) async {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 30),
        headers: const {'User-Agent': 'Tiara-Updater'},
      ),
    );
    final token = cancelToken ?? CancelToken();
    final startedAt = DateTime.now();
    var lastProgressAt = startedAt;
    var received = 0;

    // 卡死 / 过慢看门狗
    final watchdog = Timer.periodic(const Duration(seconds: 3), (_) {
      if (token.isCancelled) return;
      final now = DateTime.now();
      final idle = now.difference(lastProgressAt);
      final elapsed = now.difference(startedAt).inMilliseconds;
      final tooSlow =
          elapsed > _slowGrace.inMilliseconds &&
          received > 0 &&
          received / (elapsed / 1000) < _slowBytesPerSecond;
      if (idle > _stallTimeout || tooSlow) {
        debugPrint('[Update] 下载${idle > _stallTimeout ? '卡住' : '过慢'}，切换源：$url');
        token.cancel('switch_source');
      }
    });

    try {
      await dio.downloadUri(
        url,
        target.path,
        cancelToken: token,
        deleteOnError: true,
        options: Options(followRedirects: true, maxRedirects: 5),
        onReceiveProgress: (r, t) {
          received = r;
          lastProgressAt = DateTime.now();
          final p = t > 0 ? (r / t).clamp(0.0, 1.0) : null;
          final prefix = mirror ? '正在从镜像下载' : '正在从 GitHub 下载';
          onProgress(
            p,
            '$prefix ${_formatBytes(r)} / ${t > 0 ? _formatBytes(t) : '未知'}',
          );
        },
      );
    } on DioException catch (e) {
      if (CancelToken.isCancel(e) &&
          token.cancelError?.error == 'switch_source') {
        throw const _SwitchSourceException('下载超时或过慢');
      }
      rethrow;
    } finally {
      watchdog.cancel();
      dio.close();
    }
  }

  static Future<void> _verifySha256(File file, String? expectedHex) async {
    if (expectedHex == null || expectedHex.isEmpty) return;
    final digest = await sha256.bind(file.openRead()).first;
    final actual = digest.toString();
    if (actual.toLowerCase() != expectedHex.toLowerCase()) {
      try {
        await file.delete();
      } catch (_) {}
      throw const UpdateInstallException('安装包校验失败（SHA-256 不一致），已删除');
    }
  }

  static String _friendlyError(Object? error) {
    if (error == null) return '网络不可用';
    if (error is DioException) {
      final code = error.response?.statusCode;
      if (code != null) return 'HTTP $code';
      return error.message ?? error.type.name;
    }
    return error.toString();
  }
}

class _SwitchSourceException implements Exception {
  const _SwitchSourceException(this.message);

  final String message;
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}

/// 桌面端：安装包下载完成后拉起它。
class DesktopUpdateLauncher {
  DesktopUpdateLauncher._();

  /// 返回给用户看的下一步提示。
  static Future<String> launch(File file) async {
    final path = file.path;
    final lower = path.toLowerCase();
    if (Platform.isWindows) {
      if (lower.endsWith('.exe')) {
        await Process.start(path, const [], mode: ProcessStartMode.detached);
        return '已启动安装程序，请按提示完成安装';
      }
      await Process.start('explorer.exe', ['/select,$path']);
      return '已打开安装包所在文件夹，解压后覆盖原目录即可';
    }
    if (Platform.isMacOS) {
      if (lower.endsWith('.dmg')) {
        await Process.start('open', [path]);
        return '已挂载安装镜像，请把 Tiara 拖入 Applications';
      }
      await Process.start('open', ['-R', path]);
      return '已打开安装包所在位置';
    }
    // Linux：AppImage 直接赋权运行，其余打开所在目录
    if (lower.endsWith('.appimage')) {
      await Process.run('chmod', ['+x', path]);
      await Process.start(path, const [], mode: ProcessStartMode.detached);
      return '已启动新版本，请按提示替换旧文件';
    }
    await Process.start('xdg-open', [file.parent.path]);
    return '已打开安装包所在文件夹';
  }
}
