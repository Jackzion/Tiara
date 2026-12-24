import 'dart:async';
import 'dart:io' show Platform;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:movies/services/update/update_models.dart';

/// 发布仓库（GitHub Release 是唯一的版本信息来源，不维护版本 XML）
const String tiaraReleaseOwner = 'Jackzion';
const String tiaraReleaseRepo = 'Tiara';

/// GitHub 加速镜像。直连失败时自动切换，规则：`https://gh-proxy.com/<原始 URL>`
const String ghProxyPrefix = 'https://gh-proxy.com/';

enum UpdatePlatformKind { android, windows, macos, linux }

UpdatePlatformKind currentUpdatePlatform() {
  if (Platform.isAndroid) return UpdatePlatformKind.android;
  if (Platform.isWindows) return UpdatePlatformKind.windows;
  if (Platform.isMacOS) return UpdatePlatformKind.macos;
  return UpdatePlatformKind.linux;
}

/// 把 GitHub 原始地址包装成镜像地址。
Uri ghProxyUri(Uri original) =>
    Uri.parse('$ghProxyPrefix${original.toString()}');

/// 下载候选地址：先原生 GitHub，失败再走 gh-proxy.com 镜像。
List<Uri> downloadCandidates(Uri original) => [original, ghProxyUri(original)];

/// 查询 GitHub Release 最新版本、挑出当前平台的安装包。
///
/// 只依赖「在 GitHub Release 上传安装包」这一步：
/// - Release tag 写 `v1.2.0`（或 `1.2.0`）
/// - 资产名带平台关键字，例如 `Tiara-1.2.0-android.apk`、
///   `Tiara-1.2.0-windows-x64-setup.exe`、`Tiara-1.2.0-windows-x64.zip`
/// - 更新说明直接写 Release 正文（支持 Markdown）
class GithubReleaseClient {
  GithubReleaseClient({
    Dio? dio,
    UpdatePlatformKind? platform,
    this.connectTimeout = const Duration(seconds: 8),
    this.receiveTimeout = const Duration(seconds: 12),
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: connectTimeout,
               receiveTimeout: receiveTimeout,
               headers: const {
                 'Accept': 'application/vnd.github+json',
                 'User-Agent': 'Tiara-Updater',
               },
               responseType: ResponseType.json,
             ),
           ),
       _platform = platform ?? currentUpdatePlatform();

  final Dio _dio;
  final UpdatePlatformKind _platform;
  final Duration connectTimeout;
  final Duration receiveTimeout;

  /// GitHub API 地址（直连 / 镜像两条备选）
  List<Uri> apiCandidates() {
    final direct = Uri.parse(
      'https://api.github.com/repos/$tiaraReleaseOwner/$tiaraReleaseRepo/releases/latest',
    );
    return [direct, ghProxyUri(direct)];
  }

  /// 拉取最新 release；仓库还没有发布过 release 时返回 null。
  Future<UpdateInfo?> fetchLatest() async {
    final errors = <String>[];
    for (final uri in apiCandidates()) {
      try {
        final resp = await _dio.getUri<Map<String, dynamic>>(
          uri,
          options: Options(
            headers: const {'Accept': 'application/vnd.github+json'},
          ),
        );
        final data = resp.data;
        if (data == null) {
          throw const FormatException('空的响应体');
        }
        return _parseRelease(data);
      } on DioException catch (e) {
        if (e.response?.statusCode == 404) {
          // 仓库存在但还没有任何 release
          return null;
        }
        errors.add('${uri.host}: ${_describeDioError(e)}');
        debugPrint(
          '[Update] release 请求失败 ${uri.host}: ${_describeDioError(e)}',
        );
      } catch (e) {
        errors.add('${uri.host}: $e');
        debugPrint('[Update] release 解析失败 ${uri.host}: $e');
      }
    }
    throw UpdateInstallException(
      errors.isEmpty ? '无法连接 GitHub Releases' : errors.join('；'),
    );
  }

  /// 对比当前版本，返回可展示的检查结果。
  Future<UpdateCheckResult> checkForUpdate(String currentVersion) async {
    try {
      final latest = await fetchLatest();
      if (latest == null) {
        return UpdateUpToDate(currentVersion: currentVersion);
      }
      if (compareVersions(latest.version, currentVersion) > 0) {
        return UpdateAvailable(latest);
      }
      return UpdateUpToDate(
        currentVersion: currentVersion,
        latestVersion: latest.version,
      );
    } on UpdateInstallException catch (e) {
      return UpdateCheckFailed(e.message);
    } catch (e) {
      return UpdateCheckFailed('检查更新失败：$e');
    }
  }

  UpdateInfo _parseRelease(Map<String, dynamic> json) {
    if (json['draft'] == true) {
      throw const FormatException('最新 release 是草稿');
    }
    final tag = (json['tag_name'] as String? ?? '').trim();
    final version = normalizeVersion(tag);
    if (version.isEmpty) {
      throw const FormatException('release 缺少合法的 tag_name');
    }
    final assetsRaw = (json['assets'] as List?) ?? const [];
    final assets = <UpdateAsset>[];
    for (final raw in assetsRaw) {
      if (raw is! Map) continue;
      final name = raw['name'] as String? ?? '';
      final url = raw['browser_download_url'] as String? ?? '';
      if (name.isEmpty || url.isEmpty) continue;
      assets.add(
        UpdateAsset(
          name: name,
          url: Uri.parse(url),
          sizeBytes: (raw['size'] as num?)?.toInt() ?? 0,
          sha256Hex: _parseSha256(raw['digest'] as String?),
        ),
      );
    }
    final asset = selectAsset(assets, _platform);
    if (asset == null) {
      throw const FormatException('该版本没有适用于当前平台的安装包');
    }
    return UpdateInfo(
      version: version,
      tagName: tag,
      notes: (json['body'] as String? ?? '').trim(),
      asset: asset,
      releasePage: Uri.parse(
        json['html_url'] as String? ??
            'https://github.com/$tiaraReleaseOwner/$tiaraReleaseRepo/releases',
      ),
    );
  }

  /// `digest` 形如 `sha256:<64 位 hex>`；其它算法或空值忽略。
  static String? _parseSha256(String? digest) {
    if (digest == null) return null;
    final s = digest.trim();
    if (!s.toLowerCase().startsWith('sha256:')) return null;
    final hex = s.substring('sha256:'.length).trim().toLowerCase();
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(hex)) return null;
    return hex;
  }

  static String _describeDioError(DioException e) {
    final status = e.response?.statusCode;
    if (status != null) return 'HTTP $status';
    return e.message ?? e.type.name;
  }
}

/// 去掉 tag 前缀 `v`/`V`，只保留主版本号部分（`v1.2.0-beta.1` → `1.2.0`）。
String normalizeVersion(String raw) {
  var s = raw.trim();
  if (s.startsWith('v') || s.startsWith('V')) s = s.substring(1);
  final plus = s.indexOf('+');
  if (plus >= 0) s = s.substring(0, plus);
  final dash = s.indexOf('-');
  if (dash >= 0) s = s.substring(0, dash);
  return s;
}

/// 语义化版本比较：a > b 返回正数，相等返回 0，小于返回负数。
/// 非数字段按 0 处理；缺失段按 0 补齐（`1.2` == `1.2.0`）。
int compareVersions(String a, String b) {
  final pa = _versionParts(a);
  final pb = _versionParts(b);
  final len = pa.length > pb.length ? pa.length : pb.length;
  for (var i = 0; i < len; i++) {
    final va = i < pa.length ? pa[i] : 0;
    final vb = i < pb.length ? pb[i] : 0;
    if (va != vb) return va > vb ? 1 : -1;
  }
  return 0;
}

List<int> _versionParts(String raw) {
  final normalized = normalizeVersion(raw);
  if (normalized.isEmpty) return const [0];
  return normalized
      .split('.')
      .map((seg) {
        final digits = RegExp(r'^\d+').stringMatch(seg.trim());
        return digits == null ? 0 : (int.tryParse(digits) ?? 0);
      })
      .toList(growable: false);
}

/// 按平台从 Release 资产里挑安装包：
/// - Android：`*android*.apk`，退而求其次任意 `.apk`
/// - Windows：优先 `*setup*.exe` / 任意 `.exe`，其次 `*windows*.zip`
/// - macOS：`.dmg`，其次 `*mac*.zip`
/// - Linux：`.AppImage` / `.tar.gz`，其次 `*linux*.zip`
UpdateAsset? selectAsset(
  List<UpdateAsset> assets,
  UpdatePlatformKind platform,
) {
  if (assets.isEmpty) return null;
  String lower(UpdateAsset a) => a.name.toLowerCase();

  bool ends(UpdateAsset a, String ext) => lower(a).endsWith(ext);
  bool has(UpdateAsset a, List<String> keys) =>
      keys.any((k) => lower(a).contains(k));

  UpdateAsset? firstWhere(bool Function(UpdateAsset) test) {
    for (final a in assets) {
      if (test(a)) return a;
    }
    return null;
  }

  switch (platform) {
    case UpdatePlatformKind.android:
      return firstWhere(
            (a) =>
                ends(a, '.apk') &&
                has(a, const ['android', 'arm', 'universal']),
          ) ??
          firstWhere((a) => ends(a, '.apk'));
    case UpdatePlatformKind.windows:
      return firstWhere(
            (a) =>
                ends(a, '.exe') &&
                has(a, const ['setup', 'installer', 'windows']),
          ) ??
          firstWhere((a) => ends(a, '.exe')) ??
          firstWhere(
            (a) => ends(a, '.zip') && has(a, const ['windows', 'win']),
          );
    case UpdatePlatformKind.macos:
      return firstWhere(
            (a) => ends(a, '.dmg') && has(a, const ['mac', 'darwin']),
          ) ??
          firstWhere((a) => ends(a, '.dmg')) ??
          firstWhere((a) => ends(a, '.zip') && has(a, const ['mac', 'darwin']));
    case UpdatePlatformKind.linux:
      return firstWhere((a) => ends(a, '.appimage')) ??
          firstWhere((a) => ends(a, '.tar.gz') && has(a, const ['linux'])) ??
          firstWhere((a) => ends(a, '.zip') && has(a, const ['linux']));
  }
}
