import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movies/data/api/bangumi_endpoint.dart';
import 'package:movies/data/api/bangumi_mirror_api.dart';
import 'package:movies/state/bangumi_endpoint_controller.dart';
import 'package:movies/state/bangumi_mirror_controller.dart';
import 'package:movies/ui/theme/archive_tokens.dart';
import 'package:movies/ui/widgets/archive/archive_ui.dart';
import 'package:movies/ui/widgets/toast/toast_controller.dart';
import 'package:movies/ui/widgets/toast/toast_scope.dart';

/// 设置页「数据源」区域：Bangumi 端点选择（默认官方）+ 镜像目录状态 + 本地探活。
///
/// 全部沿用 Archive 纸面风格：PaperPanel 列表 + 发丝线分隔 + 墨色选中标。
class BangumiMirrorSection extends ConsumerStatefulWidget {
  const BangumiMirrorSection({super.key});

  @override
  ConsumerState<BangumiMirrorSection> createState() =>
      _BangumiMirrorSectionState();
}

class _BangumiMirrorSectionState extends ConsumerState<BangumiMirrorSection> {
  @override
  void initState() {
    super.initState();
    // 设置页只在切到该 tab 时构建：进入时恢复缓存，并按 TTL 静默刷新目录
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(bangumiMirrorControllerProvider.notifier).ensureLoaded();
    });
  }

  Future<void> _select(
    BangumiEndpointSelection target,
    String toastText,
  ) async {
    final current = ref.read(bangumiEndpointProvider);
    if (current == target) return;
    await ref
        .read(bangumiEndpointProvider.notifier)
        .select(target);
    if (!mounted) return;
    ToastScope.of(context).show(
      toastText,
      kind: ToastKind.success,
      groupKey: 'bangumi_endpoint',
    );
  }

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    final selection = ref.watch(bangumiEndpointProvider);
    final state = ref.watch(bangumiMirrorControllerProvider);
    final controller = ref.read(bangumiMirrorControllerProvider.notifier);
    final now = DateTime.now();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ArchiveSection(
          title: '数据源',
          code: '02 / BANGUMI',
          subtitle: 'Bangumi 接口 · 默认官方直连，可切换社区镜像',
        ),
        const SizedBox(height: 12),
        _DirectoryStatus(state: state),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ArchiveTextButton(
              icon: Icons.refresh_rounded,
              onPressed: state.directoryLoading
                  ? null
                  : () => controller.refreshDirectory(force: true),
              child: const Text('刷新目录'),
            ),
            ArchiveTextButton(
              icon: Icons.network_check_rounded,
              onPressed: state.testingAll ? null : controller.testAll,
              child: Text(state.testingAll ? '测试中…' : '测试全部'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        PaperPanel(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Column(
            children: [
              _EndpointRow(
                title: '官方直连',
                subtitle:
                    'v0 ${_hostOf(bangumiOfficialV0Url)} · Next ${_hostOf(bangumiOfficialNextUrl)}',
                badges: const [_Badge('官方')],
                selected: selection.isOfficial,
                selectable: true,
                onSelect: () => _select(
                  const BangumiEndpointSelection.official(),
                  '已切换到官方直连',
                ),
                onTest: controller.testOfficial,
                testing: state.testing.contains(bangumiOfficialProbeKey),
                result: state.tests[bangumiOfficialProbeKey],
                now: now,
              ),
              for (final mirror in state.mirrors) ...[
                Divider(
                  height: 1,
                  thickness: ArchiveGeometry.dividerWidth,
                  color: tone.hairline,
                ),
                _EndpointRow(
                  title: mirror.name.isEmpty ? mirror.id : mirror.name,
                  subtitle: _mirrorSubtitle(mirror),
                  badges: [
                    if (mirror.recommended) const _Badge('推荐', emphasized: true),
                    if (mirror.region.isNotEmpty) _Badge(mirror.region),
                    _Badge('W ${mirror.weight}'),
                  ],
                  selected: selection.mirrorId == mirror.id,
                  selectable: mirror.usable,
                  onSelect: () => _select(
                    BangumiEndpointSelection.fromMirror(mirror),
                    '已切换到 ${mirror.name.isEmpty ? mirror.id : mirror.name}',
                  ),
                  onTest: () => controller.testMirror(mirror),
                  testing: state.testing.contains(mirror.id),
                  result: state.tests[mirror.id],
                  now: now,
                  disabledHint: mirror.usable ? null : '该镜像不含 API / Next 服务',
                ),
              ],
              if (state.mirrors.isEmpty && !state.directoryLoading) ...[
                Divider(
                  height: 1,
                  thickness: ArchiveGeometry.dividerWidth,
                  color: tone.hairline,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.inbox_outlined, size: 16, color: tone.muted),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '暂无可用镜像，点「刷新目录」重试；官方直连始终可用。',
                          style: ArchiveType.meta.copyWith(color: tone.muted),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '镜像列表来自 bangumi.wiki 公开接口；测试在本机发起，仅反映当前网络，结果缓存 10 分钟。'
          '选中镜像后若连接失败会自动回落到官方域名，封面与条目链接可能指向镜像域名。',
          style: ArchiveType.micro.copyWith(color: tone.muted),
        ),
      ],
    );
  }
}

/// 目录状态行：圆点 + 文案（失败 / 缓存 / 正常 / 加载中）
class _DirectoryStatus extends StatelessWidget {
  const _DirectoryStatus({required this.state});

  final BangumiMirrorState state;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    final loading = state.directoryLoading;
    final error = state.directoryError;

    late final Color color;
    late final String text;

    if (!state.initialized) {
      color = tone.muted;
      text = '准备加载镜像目录…';
    } else if (loading && state.mirrors.isEmpty) {
      color = tone.muted;
      text = '正在获取镜像目录…';
    } else if (error != null) {
      color = tone.error;
      text = state.mirrors.isEmpty
          ? '镜像目录不可达：$error'
          : '镜像目录不可达（$error）· 显示 ${state.mirrors.length} 个缓存镜像';
    } else if (state.mirrors.isEmpty) {
      color = tone.muted;
      text = '镜像目录为空 · 可点「刷新目录」重试';
    } else {
      color = state.directoryFromCache ? tone.warning : tone.success;
      final parts = <String>[
        '镜像目录正常',
        '${state.mirrors.length} 个可用',
        if (state.directoryUpdatedAt != null)
          '目录更新 ${_formatDateTime(state.directoryUpdatedAt!)}',
        if (loading) '刷新中…',
        if (state.directoryFromCache) '本地缓存',
      ];
      text = parts.join(' · ');
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: loading
              ? SizedBox(
                  width: 10,
                  height: 10,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.5,
                    color: tone.muted,
                  ),
                )
              : Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color,
                  ),
                ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: ArchiveType.meta.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

class _Badge {
  const _Badge(this.label, {this.emphasized = false});

  final String label;
  final bool emphasized;
}

class _EndpointRow extends StatelessWidget {
  const _EndpointRow({
    required this.title,
    required this.subtitle,
    required this.badges,
    required this.selected,
    required this.selectable,
    required this.onSelect,
    required this.onTest,
    required this.testing,
    required this.result,
    required this.now,
    this.disabledHint,
  });

  final String title;
  final String subtitle;
  final List<_Badge> badges;
  final bool selected;
  final bool selectable;
  final VoidCallback onSelect;
  final VoidCallback onTest;
  final bool testing;
  final BangumiMirrorTestResult? result;
  final DateTime now;
  final String? disabledHint;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return Material(
      color: selected ? tone.raised : Colors.transparent,
      child: InkWell(
        onTap: selectable ? onSelect : null,
        hoverColor: tone.raisedHigh,
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: _SelectMark(selected: selected, enabled: selectable),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          title,
                          style: ArchiveType.title.copyWith(
                            color: selectable ? tone.ink : tone.muted,
                          ),
                        ),
                        for (final badge in badges) _BadgeChip(badge: badge),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: ArchiveType.meta.copyWith(color: tone.muted),
                    ),
                    const SizedBox(height: 7),
                    _ProbeSummary(
                      testing: testing,
                      result: result,
                      fresh:
                          result != null &&
                          now.difference(result!.testedAt) <=
                              bangumiMirrorProbeFreshness,
                      disabledHint: disabledHint,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ArchiveTextButton(
                onPressed: (!selectable || testing) ? null : onTest,
                child: Text(testing ? '测试中' : '测试'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 选中标：方框 + 墨色实心方块（Archive 风格，不用 Material Radio）
class _SelectMark extends StatelessWidget {
  const _SelectMark({required this.selected, required this.enabled});

  final bool selected;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return AnimatedContainer(
      duration: ArchiveMotion.contact,
      width: 16,
      height: 16,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(2),
        border: Border.all(
          color: selected
              ? tone.ink
              : (enabled ? tone.hairlineStrong : tone.hairline),
          width: ArchiveGeometry.hairlineWidth,
        ),
      ),
      child: selected
          ? Container(width: 8, height: 8, color: tone.ink)
          : null,
    );
  }
}

class _BadgeChip extends StatelessWidget {
  const _BadgeChip({required this.badge});

  final _Badge badge;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: badge.emphasized ? tone.ink : Colors.transparent,
        borderRadius: BorderRadius.circular(2),
        border: Border.all(
          color: badge.emphasized ? tone.ink : tone.hairline,
          width: ArchiveGeometry.hairlineWidth,
        ),
      ),
      child: Text(
        badge.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: ArchiveType.code.copyWith(
          fontSize: 10,
          color: badge.emphasized ? tone.surface : tone.muted,
        ),
      ),
    );
  }
}

class _ProbeSummary extends StatelessWidget {
  const _ProbeSummary({
    required this.testing,
    required this.result,
    required this.fresh,
    this.disabledHint,
  });

  final bool testing;
  final BangumiMirrorTestResult? result;
  final bool fresh;
  final String? disabledHint;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    if (testing) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 10,
            height: 10,
            child: CircularProgressIndicator(strokeWidth: 1.5, color: tone.muted),
          ),
          const SizedBox(width: 6),
          Text('测试中…', style: ArchiveType.micro.copyWith(color: tone.muted)),
        ],
      );
    }
    final value = result;
    if (value == null) {
      return Text(
        disabledHint ?? '未测试',
        style: ArchiveType.micro.copyWith(color: tone.muted),
      );
    }
    return Wrap(
      spacing: 10,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (value.v0 != null)
          _ProbeChip(label: 'v0', probe: value.v0!, fresh: fresh)
        else
          Text('v0 未提供', style: ArchiveType.micro.copyWith(color: tone.muted)),
        if (value.next != null)
          _ProbeChip(label: 'Next', probe: value.next!, fresh: fresh)
        else
          Text('Next 未提供', style: ArchiveType.micro.copyWith(color: tone.muted)),
        Text(
          '${_formatTime(value.testedAt)}${fresh ? '' : ' · 已过期'}',
          style: ArchiveType.micro.copyWith(
            color: fresh ? tone.muted : tone.warning,
          ),
        ),
      ],
    );
  }
}

class _ProbeChip extends StatelessWidget {
  const _ProbeChip({
    required this.label,
    required this.probe,
    required this.fresh,
  });

  final String label;
  final BangumiEndpointProbe probe;
  final bool fresh;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    final color = probe.ok
        ? (fresh ? tone.success : tone.warning)
        : tone.error;
    final text = probe.ok
        ? '$label ${probe.latencyMs ?? 0} ms'
        : '$label ${probe.message ?? '失败'}';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        ),
        const SizedBox(width: 5),
        Text(
          text,
          style: ArchiveType.micro.copyWith(
            color: color,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

String _mirrorSubtitle(BangumiMirrorInfo mirror) {
  final v0 = mirror.v0Url;
  final next = mirror.nextUrl;
  return [
    v0 == null ? 'v0 未提供' : 'v0 ${_hostOf(v0)}',
    next == null ? 'Next 未提供' : 'Next ${_hostOf(next)}',
  ].join(' · ');
}

String _hostOf(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host.isEmpty) return url;
  return uri.host;
}

String _two(int n) => n.toString().padLeft(2, '0');

String _formatTime(DateTime dt) {
  final local = dt.toLocal();
  return '${_two(local.hour)}:${_two(local.minute)}';
}

String _formatDateTime(DateTime dt) {
  final local = dt.toLocal();
  return '${local.year}-${_two(local.month)}-${_two(local.day)} '
      '${_two(local.hour)}:${_two(local.minute)}';
}
