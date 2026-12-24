import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movies/state/theme_mode.dart';
import 'package:movies/ui/screens/settings/bangumi_mirror_section.dart';
import 'package:movies/ui/screens/source_sheet/source_rules_dialog.dart';
import 'package:movies/ui/theme/archive_tokens.dart';
import 'package:movies/ui/widgets/archive/archive_ui.dart';
import 'package:movies/ui/widgets/update/update_entry.dart';

/// 设置页（第 5 个导航 tab）：外观（浅 / 深主题）+ 数据源（Bangumi 镜像）+ 规则管理 + 关于。
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tone = ArchiveTone.of(context);
    final mode = ref.watch(themeModeProvider);

    return Scaffold(
      backgroundColor: tone.pageEnd,
      body: Atmosphere(
        child: Stack(
          children: [
            Positioned.fill(
              child: SingleChildScrollView(
                padding: archivePagePadding(context),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const ArchiveSection(
                      title: '外观',
                      code: '01 / APPEARANCE',
                      subtitle: '主题 · 立即生效，重启保留',
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _ThemeOption(
                            label: '浅色',
                            icon: Icons.light_mode_outlined,
                            selected: mode != ThemeMode.dark,
                            onTap: () => ref
                                .read(themeModeProvider.notifier)
                                .setMode(ThemeMode.light),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _ThemeOption(
                            label: '深色',
                            icon: Icons.dark_mode_outlined,
                            selected: mode == ThemeMode.dark,
                            onTap: () => ref
                                .read(themeModeProvider.notifier)
                                .setMode(ThemeMode.dark),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 32),
                    const BangumiMirrorSection(),
                    const SizedBox(height: 32),
                    const ArchiveSection(
                      title: '规则',
                      code: '03 / RULES',
                      subtitle: 'Kazumi 规则 · 视频线路与漫画图源',
                    ),
                    const SizedBox(height: 8),
                    _ActionRow(
                      icon: Icons.travel_explore,
                      title: '规则管理',
                      subtitle: 'GitHub 仓库订阅 · 手动导入 · 删除',
                      onTap: () => showSourceRulesDialog(context),
                    ),
                    const SizedBox(height: 32),
                    const ArchiveSection(title: '关于', code: '04 / ABOUT'),
                    const SizedBox(height: 8),
                    const UpdateSettingsRow(),
                    const SizedBox(height: 8),
                    const _InfoRow(label: '应用', value: 'Tiara'),
                    const _InfoRow(
                      label: '数据',
                      value:
                          '本机 SQLite · library_entry / subject_cache / gallery_image',
                    ),
                  ],
                ),
              ),
            ),
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: FrostedHeader(
                child: ArchiveMasthead(title: '设置', code: 'ARCHIVE / SETTINGS'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 主题选项卡片：选中用墨底 + 奶白字
class _ThemeOption extends StatelessWidget {
  const _ThemeOption({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(ArchiveGeometry.panelRadius),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: selected ? tone.ink : tone.surface,
          borderRadius: BorderRadius.circular(ArchiveGeometry.panelRadius),
          border: Border.all(
            color: selected ? tone.ink : tone.hairline,
            width: ArchiveGeometry.hairlineWidth,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: selected ? tone.milk : tone.ink),
            const SizedBox(width: 10),
            Text(
              label,
              style: ArchiveType.title.copyWith(
                color: selected ? tone.milk : tone.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return InkWell(
      onTap: onTap,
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
            Icon(icon, size: 18, color: tone.ink),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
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
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 56, child: ArchiveCode(label, color: tone.muted)),
          Expanded(
            child: Text(
              value,
              style: ArchiveType.meta.copyWith(color: tone.ink),
            ),
          ),
        ],
      ),
    );
  }
}
