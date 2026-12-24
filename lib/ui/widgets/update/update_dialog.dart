import 'dart:io' show Platform;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:movies/services/update/github_release_client.dart';
import 'package:movies/services/update/update_installer.dart';
import 'package:movies/services/update/update_models.dart';
import 'package:movies/ui/theme/theme.dart';
import 'package:movies/ui/widgets/archive/archive_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:upgrade_kit/upgrade_kit.dart';

/// 打开更新弹窗：自动检查 → 有新版本展示更新说明 → 下载 / 安装。
Future<void> showUpdateDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierColor: ArchivePalette.scrimStrong,
    builder: (_) => const UpdateDialog(),
  );
}

enum _Stage {
  checking,
  upToDate,
  available,
  downloading,
  launching,
  permission,
  done,
  failed,
}

class UpdateDialog extends StatefulWidget {
  const UpdateDialog({super.key});

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  final GithubReleaseClient _client = GithubReleaseClient();

  _Stage _stage = _Stage.checking;
  String _currentVersion = '';
  UpdateInfo? _info;
  String? _latestVersion;
  String _message = '';
  String _error = '';
  double? _progress;
  CancelToken? _cancelToken;
  AndroidUpdateInstaller? _androidInstaller;

  bool get _isAndroid => Platform.isAndroid;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    try {
      final pkg = await PackageInfo.fromPlatform();
      _currentVersion = pkg.version;
    } catch (_) {
      _currentVersion = '';
    }
    if (!mounted) return;
    await _check();
  }

  Future<void> _check() async {
    setState(() {
      _stage = _Stage.checking;
      _error = '';
      _message = '';
      _progress = null;
      _info = null;
    });
    final result = await _client.checkForUpdate(_currentVersion);
    if (!mounted) return;
    setState(() {
      switch (result) {
        case UpdateAvailable(:final info):
          _info = info;
          _latestVersion = info.version;
          _stage = _Stage.available;
        case UpdateUpToDate(:final latestVersion):
          _latestVersion = latestVersion;
          _stage = _Stage.upToDate;
        case UpdateCheckFailed(:final message):
          _error = message;
          _stage = _Stage.failed;
      }
    });
  }

  Future<void> _startInstall() async {
    final info = _info;
    if (info == null) return;
    if (_isAndroid) {
      await _startAndroidInstall(info);
    } else {
      await _startDesktopInstall(info);
    }
  }

  Future<void> _startAndroidInstall(UpdateInfo info) async {
    await _androidInstaller?.dispose();
    final installer = AndroidUpdateInstaller();
    _androidInstaller = installer;
    setState(() {
      _stage = _Stage.downloading;
      _progress = 0;
      _message = '正在从 GitHub 下载…';
      _error = '';
    });
    try {
      final outcome = await installer.downloadAndInstall(
        info,
        onProgress: (p, msg) {
          if (!mounted || _stage != _Stage.downloading) return;
          setState(() {
            _progress = p;
            _message = msg;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _progress = 1;
        _message = outcome.message;
        _stage = outcome.installResult == ApkInstallResult.permissionRequired
            ? _Stage.permission
            : _Stage.done;
      });
    } on UpdateInstallException catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.failed;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.failed;
        _error = '更新失败：$e';
      });
    }
  }

  /// 授权「安装未知应用」返回后继续安装已下载的 APK。
  Future<void> _continueAndroidInstall() async {
    final installer = _androidInstaller;
    if (installer == null) return;
    try {
      final outcome = await installer.installAgain();
      if (!mounted) return;
      setState(() {
        _message = outcome.message;
        _stage = outcome.installResult == ApkInstallResult.permissionRequired
            ? _Stage.permission
            : _Stage.done;
      });
    } on UpdateInstallException catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.failed;
        _error = e.message;
      });
    }
  }

  Future<void> _startDesktopInstall(UpdateInfo info) async {
    _cancelToken?.cancel();
    _cancelToken = CancelToken();
    setState(() {
      _stage = _Stage.downloading;
      _progress = 0;
      _message = '正在从 GitHub 下载…';
      _error = '';
    });
    try {
      final file = await DesktopUpdateDownloader.download(
        info,
        cancelToken: _cancelToken,
        onProgress: (p, msg) {
          if (!mounted || _stage != _Stage.downloading) return;
          setState(() {
            _progress = p;
            _message = msg;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _stage = _Stage.launching;
        _progress = 1;
        _message = '下载完成，正在启动安装程序…';
      });
      final tip = await DesktopUpdateLauncher.launch(file);
      if (!mounted) return;
      setState(() {
        _stage = _Stage.done;
        _message = tip;
      });
    } on UpdateInstallException catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.failed;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.failed;
        _error = '更新失败：$e';
      });
    }
  }

  /// 下载中取消并关闭弹窗。
  Future<void> _cancelDownload() async {
    _cancelToken?.cancel('user_cancel');
    await _androidInstaller?.cancel();
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  void dispose() {
    _cancelToken?.cancel('disposed');
    _androidInstaller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    final size = MediaQuery.sizeOf(context);
    final maxBodyHeight = (size.height * 0.34).clamp(120.0, 280.0);

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: PaperPanel(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
          background: tone.surface,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ArchiveCode('SYSTEM / UPDATE', color: tone.muted),
                  const Spacer(),
                  ArchiveIconButton(
                    icon: Icons.close_rounded,
                    label: '关闭',
                    size: 32,
                    iconSize: 16,
                    onPressed: () {
                      if (_stage == _Stage.downloading) {
                        _cancelDownload();
                      } else {
                        Navigator.of(context).maybePop();
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                _title,
                style: ArchiveType.section.copyWith(color: tone.ink),
              ),
              if (_info != null) ...[
                const SizedBox(height: 10),
                _VersionLine(current: _currentVersion, latest: _info!.version),
                const SizedBox(height: 6),
                Text(
                  '${_info!.asset.name}'
                  '${_info!.asset.sizeBytes > 0 ? ' · ${_formatSize(_info!.asset.sizeBytes)}' : ''}',
                  style: ArchiveType.code.copyWith(color: tone.muted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              const SizedBox(height: 14),
              Divider(
                height: 1,
                thickness: ArchiveGeometry.dividerWidth,
                color: tone.hairline,
              ),
              const SizedBox(height: 14),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxBodyHeight),
                child: SingleChildScrollView(child: _buildBody(tone)),
              ),
              const SizedBox(height: 18),
              _buildActions(tone),
            ],
          ),
        ),
      ),
    );
  }

  String get _title {
    switch (_stage) {
      case _Stage.checking:
        return '检查更新';
      case _Stage.upToDate:
        return '已是最新版本';
      case _Stage.available:
        return '发现新版本';
      case _Stage.downloading:
        return _isAndroid ? '正在下载安装包' : '正在下载更新';
      case _Stage.launching:
        return '正在启动安装程序';
      case _Stage.permission:
        return '需要安装授权';
      case _Stage.done:
        return '安装包已就绪';
      case _Stage.failed:
        return _info == null ? '检查更新失败' : '更新失败';
    }
  }

  Widget _buildBody(ArchiveTone tone) {
    switch (_stage) {
      case _Stage.checking:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: tone.ink,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '正在从 GitHub Releases 检查版本…',
                style: ArchiveType.body.copyWith(color: tone.muted),
              ),
            ],
          ),
        );

      case _Stage.upToDate:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.check_circle_outline_rounded,
              size: 20,
              color: tone.success,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '当前版本 v${_currentVersion.isEmpty ? '?' : _currentVersion}'
                '${_latestVersion != null ? '，GitHub 上最新为 v$_latestVersion' : '，仓库还没有发布记录'}。',
                style: ArchiveType.body.copyWith(color: tone.ink),
              ),
            ),
          ],
        );

      case _Stage.available:
        final notes = cleanReleaseNotes(_info?.notes ?? '');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '更新内容',
              style: ArchiveType.meta.copyWith(
                color: tone.muted,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              notes.isEmpty ? '本次发布未填写更新说明。' : notes,
              style: ArchiveType.meta.copyWith(
                color: tone.ink,
                fontSize: 13,
                height: 1.65,
              ),
            ),
          ],
        );

      case _Stage.downloading:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: _progress,
                minHeight: 4,
                backgroundColor: tone.track,
                valueColor: AlwaysStoppedAnimation<Color>(tone.ink),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              _message.isEmpty ? '正在下载安装包…' : _message,
              style: ArchiveType.meta.copyWith(color: tone.ink),
            ),
            const SizedBox(height: 4),
            Text(
              '${_progress != null ? '${(_progress! * 100).clamp(0, 100).toStringAsFixed(0)}% · ' : ''}'
              '直连 GitHub，失败或过慢自动切换 gh-proxy.com 镜像',
              style: ArchiveType.code.copyWith(color: tone.muted),
            ),
            if (_isAndroid) ...[
              const SizedBox(height: 10),
              Text(
                '下载完成后会校验文件并拉起系统安装器。',
                style: ArchiveType.meta.copyWith(color: tone.muted),
              ),
            ],
          ],
        );

      case _Stage.launching:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.downloading_rounded, size: 20, color: tone.ink),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _message,
                style: ArchiveType.body.copyWith(color: tone.ink),
              ),
            ),
          ],
        );

      case _Stage.permission:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.verified_user_outlined, size: 20, color: tone.warning),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _message,
                style: ArchiveType.body.copyWith(color: tone.ink),
              ),
            ),
          ],
        );

      case _Stage.done:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.check_circle_outline_rounded,
              size: 20,
              color: tone.success,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _message,
                style: ArchiveType.body.copyWith(color: tone.ink),
              ),
            ),
          ],
        );

      case _Stage.failed:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline_rounded, size: 20, color: tone.error),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _error.isEmpty ? '未知错误' : _error,
                style: ArchiveType.meta.copyWith(
                  color: tone.error,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        );
    }
  }

  Widget _buildActions(ArchiveTone tone) {
    switch (_stage) {
      case _Stage.checking:
      case _Stage.launching:
        return const SizedBox(height: 40);

      case _Stage.downloading:
        return Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            ArchiveTextButton(
              onPressed: _cancelDownload,
              child: const Text('取消下载'),
            ),
          ],
        );

      case _Stage.upToDate:
      case _Stage.done:
        return Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            ArchivePillButton(
              label: '知道了',
              height: 40,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ],
        );

      case _Stage.available:
        return Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            ArchiveTextButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Text('稍后再说'),
            ),
            const SizedBox(width: 10),
            ArchivePillButton(
              label: '立即更新',
              icon: Icons.system_update_alt_rounded,
              height: 40,
              onPressed: _startInstall,
            ),
          ],
        );

      case _Stage.permission:
        return Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            ArchiveTextButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Text('稍后'),
            ),
            const SizedBox(width: 10),
            ArchivePillButton(
              label: '继续安装',
              icon: Icons.install_mobile_rounded,
              height: 40,
              onPressed: _continueAndroidInstall,
            ),
          ],
        );

      case _Stage.failed:
        return Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            ArchiveTextButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Text('关闭'),
            ),
            const SizedBox(width: 10),
            ArchivePillButton(
              label: _info == null ? '重新检查' : '重试',
              icon: Icons.refresh_rounded,
              height: 40,
              onPressed: _info == null ? _check : _startInstall,
            ),
          ],
        );
    }
  }
}

class _VersionLine extends StatelessWidget {
  const _VersionLine({required this.current, required this.latest});

  final String current;
  final String latest;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return Row(
      children: [
        Text(
          'v${current.isEmpty ? '?' : current}',
          style: ArchiveType.body.copyWith(color: tone.muted),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Icon(Icons.arrow_forward_rounded, size: 16, color: tone.muted),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: tone.ink,
            borderRadius: BorderRadius.circular(ArchiveGeometry.panelRadius),
          ),
          child: Text(
            'v$latest',
            style: ArchiveType.body.copyWith(
              color: tone.surface,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

/// 把 Release 正文（Markdown）洗成弹窗里能直接读的纯文本：
/// 去掉「## 下载」整节与表格，标题保留为小标题，列表转 `·`。
String cleanReleaseNotes(String raw) {
  if (raw.trim().isEmpty) return '';
  final lines = raw.split(RegExp(r'\r?\n'));
  final out = <String>[];
  var inDownloadSection = false;
  for (final line in lines) {
    final t = line.trim();
    final heading = RegExp(r'^#{1,4}\s+(.*)$').firstMatch(t);
    if (heading != null) {
      final title = heading.group(1)!.replaceAll('**', '').trim();
      final lower = title.toLowerCase();
      inDownloadSection =
          title == '下载' || lower == 'download' || lower == 'downloads';
      if (inDownloadSection) continue;
      if (out.isNotEmpty && out.last.isNotEmpty) out.add('');
      out.add(title);
      continue;
    }
    if (inDownloadSection) continue;
    if (t.startsWith('|') || t.startsWith('---') || t.startsWith('===')) {
      continue;
    }
    if (t.isEmpty) {
      if (out.isNotEmpty && out.last.isNotEmpty) out.add('');
      continue;
    }
    var cleaned = t.replaceAll('**', '').replaceAll('`', '');
    if (cleaned.startsWith('- ')) {
      cleaned = '· ${cleaned.substring(2)}';
    } else if (cleaned.startsWith('* ')) {
      cleaned = '· ${cleaned.substring(2)}';
    }
    out.add(cleaned);
  }
  while (out.isNotEmpty && out.last.isEmpty) {
    out.removeLast();
  }
  return out.join('\n');
}

String _formatSize(int bytes) {
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}
