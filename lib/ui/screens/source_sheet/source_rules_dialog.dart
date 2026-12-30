import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movies/data/models/source_rule.dart';
import 'package:movies/data/repositories/rules_repository.dart';
import 'package:movies/providers.dart';
import 'package:movies/services/rules/rule_subscription_service.dart';
import 'package:movies/state/rule_subscription.dart';
import 'package:movies/ui/screens/source_sheet/source_import_dialog.dart';
import 'package:movies/ui/theme/theme.dart';
import 'package:movies/ui/widgets/archive/archive_ui.dart';
import 'package:movies/utils/utils.dart';

/// 规则管理弹窗：顶部 GitHub 规则订阅（首次订阅 / 手动刷新才扫描仓库），
/// 下方是全部规则列表（订阅 + 手动导入），保留手动 Import 入口。
class SourceRulesDialog extends ConsumerStatefulWidget {
  const SourceRulesDialog({super.key});

  @override
  ConsumerState<SourceRulesDialog> createState() => _SourceRulesDialogState();
}

class _SourceRulesDialogState extends ConsumerState<SourceRulesDialog> {
  late final TextEditingController _urlCtrl;

  @override
  void initState() {
    super.initState();
    _urlCtrl = TextEditingController(
      text: ref.read(ruleSubscriptionProvider).url ?? '',
    );
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sub = ref.watch(ruleSubscriptionProvider);
    return FutureBuilder<RulesRepository>(
      future: ref.read(rulesRepositoryProvider.future),
      builder: (context, snapshot) {
        final repo = snapshot.data;
        final rules = repo?.getAll() ?? const <SourceRule>[];
        final enabledKeys = repo?.getEnabledKeys() ?? const <String>{};
        final tone = ArchiveTone.of(context);
        final size = MediaQuery.sizeOf(context);
        // 手机窄屏 / 横屏矮屏：按可用空间收缩，避免内容溢出
        final contentWidth = (size.width - 96).clamp(260.0, 520.0);
        final contentHeight = (size.height * 0.64).clamp(200.0, 460.0);

        return AlertDialog(
          backgroundColor: tone.surface,
          scrollable: true,
          titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
          contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          title: Text(
            'Source Rules (${rules.length})',
            style: heading1.copyWith(color: tone.ink),
          ),
          content: SizedBox(
            width: contentWidth,
            height: contentHeight,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildSubscriptionPanel(sub, tone),
                const SizedBox(height: 12),
                Expanded(
                  child: !snapshot.hasData
                      ? const Center(child: CircularProgressIndicator())
                      : rules.isEmpty
                      ? _buildEmpty(tone)
                      : ListView.separated(
                          itemCount: rules.length,
                          separatorBuilder: (_, _) =>
                              Divider(height: 1, color: tone.hairline),
                          itemBuilder: (context, index) {
                            final rule = rules[index];
                            final fromSub = sub.ownedNames.contains(
                              rule.nameKey,
                            );
                            final enabled = enabledKeys.contains(rule.nameKey);
                            return ListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 2,
                              ),
                              title: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      rule.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: body2Bold.copyWith(
                                        color: enabled ? tone.ink : tone.muted,
                                      ),
                                    ),
                                  ),
                                  if (fromSub) ...[
                                    const SizedBox(width: 6),
                                    ArchiveCode('SUB', color: tone.muted),
                                  ],
                                ],
                              ),
                              subtitle: Text(
                                rule.baseUrl,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: body3Regular.copyWith(color: tone.muted),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _RuleToggle(
                                    value: enabled,
                                    onChanged: (v) => _toggleRule(rule, v),
                                  ),
                                  IconButton(
                                    icon: Icon(
                                      Icons.delete_outline,
                                      color: tone.muted,
                                    ),
                                    onPressed: () => _confirmDelete(rule),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                'Close',
                style: body2Regular.copyWith(color: tone.ink),
              ),
            ),
            addHorizontalSpace(4),
            TextButton.icon(
              onPressed: () async {
                Navigator.of(context).pop();
                await showSourceImportDialog(context);
                // 再打开 Sources 可见新数据
              },
              icon: const Icon(Icons.add, size: 18),
              label: Text('Import', style: body2Bold),
            ),
          ],
        );
      },
    );
  }

  Widget _buildEmpty(ArchiveTone tone) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('还没有规则', style: body2Regular.copyWith(color: tone.ink)),
          const SizedBox(height: 12),
          Text(
            '在上方订阅 GitHub 规则仓库，或点 Import 粘贴 Kazumi 规则 JSON',
            textAlign: TextAlign.center,
            style: body3Regular.copyWith(color: tone.muted),
          ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────
  // 订阅面板
  // ─────────────────────────────────────────────────────────

  Widget _buildSubscriptionPanel(RuleSubscriptionState sub, ArchiveTone tone) {
    final parsedInput = parseGithubRepoUrl(_urlCtrl.text);
    final currentRef = sub.subscribed ? parseGithubRepoUrl(sub.url!) : null;
    final isRefresh =
        sub.subscribed && parsedInput != null && parsedInput == currentRef;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: tone.milk,
        borderRadius: BorderRadius.circular(ArchiveGeometry.panelRadius),
        border: Border.all(
          color: tone.hairline,
          width: ArchiveGeometry.hairlineWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: ArchiveCode(
                  'RULE SUBSCRIPTION',
                  color: tone.ink,
                  fontSize: 10,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: ArchiveCode(
                  sub.subscribed ? 'SUBSCRIBED' : 'NOT SUBSCRIBED',
                  inverse: sub.subscribed,
                  color: sub.subscribed ? null : tone.muted,
                  fontSize: 9,
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _urlCtrl,
                  enabled: !sub.syncing,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _onSubscribeAction(),
                  style: body3Regular.copyWith(color: tone.ink, fontSize: 13),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: tone.surface,
                    hintText: 'https://github.com/Predidit/KazumiRules',
                    hintStyle: body3Regular.copyWith(color: tone.muted),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 11,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(
                        ArchiveGeometry.panelRadius,
                      ),
                      borderSide: BorderSide(
                        color: tone.hairline,
                        width: ArchiveGeometry.hairlineWidth,
                      ),
                    ),
                    disabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(
                        ArchiveGeometry.panelRadius,
                      ),
                      borderSide: BorderSide(
                        color: tone.hairline,
                        width: ArchiveGeometry.hairlineWidth,
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(
                        ArchiveGeometry.panelRadius,
                      ),
                      borderSide: BorderSide(
                        color: tone.ink,
                        width: ArchiveGeometry.hairlineWidth,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ArchiveTextButton(
                onPressed: sub.syncing ? null : _onSubscribeAction,
                icon: sub.syncing
                    ? null
                    : (isRefresh
                          ? Icons.refresh_rounded
                          : Icons.cloud_download_outlined),
                child: sub.syncing
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(isRefresh ? '刷新' : '订阅'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _buildSubscriptionStatus(sub, tone),
        ],
      ),
    );
  }

  Widget _buildSubscriptionStatus(RuleSubscriptionState sub, ArchiveTone tone) {
    if (sub.syncing) {
      final stage = sub.progressLabel ?? '读取仓库目录';
      final label = sub.progressTotal > 0
          ? '$stage ${sub.progressDone}/${sub.progressTotal}'
          : '$stage…';
      return Row(
        children: [
          Expanded(
            child: Text(label, style: body3Regular.copyWith(color: tone.muted)),
          ),
          if (sub.progress != null) ...[
            const SizedBox(width: 10),
            SizedBox(
              width: 84,
              child: LinearProgressIndicator(
                value: sub.progress,
                minHeight: 2,
                backgroundColor: tone.hairline,
                color: tone.ink,
              ),
            ),
          ],
        ],
      );
    }
    if (sub.error != null) {
      return Text(sub.error!, style: body3Regular.copyWith(color: tone.error));
    }
    if (sub.subscribed) {
      return Row(
        children: [
          Expanded(
            child: Text(
              '${sub.url} · ${sub.ruleCount} 条规则'
              '${sub.discardedCount > 0 ? ' · 舍弃 ${sub.discardedCount} 条' : ''}'
              ' · 同步于 ${_formatSyncedAt(sub.lastSyncedAt)}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: body3Regular.copyWith(color: tone.muted),
            ),
          ),
          const SizedBox(width: 6),
          InkWell(
            onTap: _onUnsubscribe,
            borderRadius: BorderRadius.circular(ArchiveGeometry.coverRadius),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Text(
                '取消订阅',
                style: body3Regular.copyWith(color: tone.error),
              ),
            ),
          ),
        ],
      );
    }
    return Text(
      '输入 GitHub 仓库链接作为规则源，扫描仓库内每个 JSON 作为规则，不合格式的自动舍弃',
      style: body3Regular.copyWith(color: tone.muted),
    );
  }

  static String _formatSyncedAt(DateTime? time) {
    if (time == null) return '—';
    final local = time.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  /// 订阅 / 刷新：只有这里会触发仓库扫描
  Future<void> _onSubscribeAction() async {
    final before = ref.read(ruleSubscriptionProvider);
    if (before.syncing) return;
    final parsed = parseGithubRepoUrl(_urlCtrl.text);
    final currentRef = before.subscribed
        ? parseGithubRepoUrl(before.url!)
        : null;
    final isRefresh =
        before.subscribed && parsed != null && parsed == currentRef;
    final messenger = ScaffoldMessenger.of(context);
    final ok = await ref
        .read(ruleSubscriptionProvider.notifier)
        .subscribe(_urlCtrl.text);
    if (!mounted) return;
    final after = ref.read(ruleSubscriptionProvider);
    if (!ok) {
      setState(() {});
      return;
    }
    if (after.url != null && after.url != _urlCtrl.text) {
      _urlCtrl.text = after.url!;
    }
    setState(() {});
    final buf = StringBuffer(isRefresh ? '已刷新订阅' : '已订阅');
    buf.write('：${after.ruleCount} 条规则');
    if (after.discardedCount > 0) {
      buf.write('，舍弃 ${after.discardedCount} 条');
    }
    messenger.showSnackBar(SnackBar(content: Text(buf.toString())));
  }

  Future<void> _onUnsubscribe() async {
    final sub = ref.read(ruleSubscriptionProvider);
    if (sub.syncing) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final tone = ArchiveTone.of(ctx);
        return AlertDialog(
          backgroundColor: tone.surface,
          title: Text('取消订阅？', style: heading2.copyWith(color: tone.ink)),
          content: Text(
            '将移除 ${sub.ruleCount} 条来自订阅的规则；手动导入的规则保留。',
            style: body2Regular.copyWith(color: tone.ink),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(
                'Cancel',
                style: body2Regular.copyWith(color: tone.ink),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text('Unsubscribe', style: body2Bold),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    await ref.read(ruleSubscriptionProvider.notifier).unsubscribe();
    if (!mounted) return;
    _urlCtrl.clear();
    setState(() {});
    messenger.showSnackBar(const SnackBar(content: Text('已取消订阅，订阅规则已移除')));
  }

  /// 逐条开启 / 关闭规则（默认关闭；落盘后刷新列表状态）
  Future<void> _toggleRule(SourceRule rule, bool enabled) async {
    final repo = await ref.read(rulesRepositoryProvider.future);
    await repo.setEnabled(rule.name, enabled);
    if (mounted) setState(() {});
  }

  Future<void> _confirmDelete(SourceRule rule) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final tone = ArchiveTone.of(ctx);
        return AlertDialog(
          backgroundColor: tone.surface,
          title: Text(
            '删除 ${rule.name}?',
            style: heading2.copyWith(color: tone.ink),
          ),
          content: Text(
            '删除后需重新导入或刷新订阅。',
            style: body2Regular.copyWith(color: tone.ink),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(
                'Cancel',
                style: body2Regular.copyWith(color: tone.ink),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text('Delete', style: body2Bold),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;
    final repo = await ref.read(rulesRepositoryProvider.future);
    await repo.removeByName(rule.name);
    if (mounted) setState(() {});
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('已删除 ${rule.name}')));
    }
  }
}

/// 规则开关：紧凑尺寸，墨色轨道 + 纸色圆钮，和档案控件同一套语言
class _RuleToggle extends StatelessWidget {
  const _RuleToggle({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return Transform.scale(
      scale: 0.78,
      child: Switch(
        value: value,
        onChanged: onChanged,
        activeThumbColor: tone.surface,
        activeTrackColor: tone.ink,
        inactiveThumbColor: tone.milk,
        inactiveTrackColor: tone.track,
        trackOutlineColor: WidgetStatePropertyAll(tone.hairline),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }
}

Future<void> showSourceRulesDialog(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const SourceRulesDialog(),
  );
}
