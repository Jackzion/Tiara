import 'package:flutter/material.dart';
import 'package:movies/ui/theme/theme.dart';
import 'package:movies/ui/widgets/update/update_dialog.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// 设置页「检查更新」入口：显示当前版本，点击打开 Tiara 风格更新弹窗。
class UpdateSettingsRow extends StatelessWidget {
  const UpdateSettingsRow({super.key});

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return FutureBuilder<PackageInfo>(
      future: PackageInfo.fromPlatform(),
      builder: (context, snapshot) {
        final version = snapshot.data?.version;
        final subtitle = version == null
            ? '从 GitHub Releases 获取最新安装包'
            : '当前 v$version · 从 GitHub Releases 获取';
        return InkWell(
          onTap: () => showUpdateDialog(context),
          hoverColor: tone.raised,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: tone.hairline,
                  width: ArchiveGeometry.hairlineWidth,
                ),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.system_update_alt_rounded,
                  size: 18,
                  color: tone.ink,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '检查更新',
                        style: ArchiveType.title.copyWith(color: tone.ink),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: ArchiveType.meta.copyWith(color: tone.muted),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, size: 18, color: tone.muted),
              ],
            ),
          ),
        );
      },
    );
  }
}
