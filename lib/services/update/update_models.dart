/// 一次可安装的更新。
class UpdateAsset {
  const UpdateAsset({
    required this.name,
    required this.url,
    required this.sizeBytes,
    this.sha256Hex,
  });

  /// Release 上的资产文件名，例如 `Tiara-1.2.0-android.apk`
  final String name;

  /// GitHub 原始下载地址（`browser_download_url`）
  final Uri url;

  /// 文件字节数，0 表示 Release API 未提供
  final int sizeBytes;

  /// Release API 返回的 SHA-256（`digest: "sha256:..."`），没有则为 null
  final String? sha256Hex;
}

class UpdateInfo {
  const UpdateInfo({
    required this.version,
    required this.tagName,
    required this.notes,
    required this.asset,
    required this.releasePage,
  });

  /// 规范化后的版本号（去掉前缀 `v`），例如 `1.2.0`
  final String version;

  /// Release 的 tag，例如 `v1.2.0`
  final String tagName;

  /// Release 说明（Markdown 原文，展示前会清洗）
  final String notes;

  /// 当前平台对应的安装包
  final UpdateAsset asset;

  /// Release 页面地址，便于「手动下载」
  final Uri releasePage;
}

/// 检查更新的结果。
sealed class UpdateCheckResult {
  const UpdateCheckResult();
}

class UpdateAvailable extends UpdateCheckResult {
  const UpdateAvailable(this.info);

  final UpdateInfo info;
}

class UpdateUpToDate extends UpdateCheckResult {
  const UpdateUpToDate({required this.currentVersion, this.latestVersion});

  final String currentVersion;

  /// GitHub 上最新 release 的版本；仓库还没有 release 时为 null
  final String? latestVersion;
}

class UpdateCheckFailed extends UpdateCheckResult {
  const UpdateCheckFailed(this.message);

  final String message;
}

/// 下载/安装阶段的失败。
class UpdateInstallException implements Exception {
  const UpdateInstallException(this.message);

  final String message;

  @override
  String toString() => message;
}
