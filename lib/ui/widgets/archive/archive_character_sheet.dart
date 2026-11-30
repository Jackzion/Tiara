import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movies/data/models/anime_character.dart';
import 'package:movies/data/models/character_detail.dart';
import 'package:movies/state/character_detail_controller.dart';
import 'package:movies/ui/theme/archive_tokens.dart';
import 'package:movies/ui/widgets/archive/archive_synopsis_block.dart';
import 'package:movies/ui/widgets/archive/archive_ui.dart';

/// 从底部弹出的角色详情弹层。
/// 点击「演职员」区任一角色卡触发：骨架占位 → 懒加载 `/v0/characters/{id}`
/// 详情（infobox 资料表 + 折叠简介）；失败就地重试，不影响页面。
Future<void> showArchiveCharacterSheet(
  BuildContext context, {
  required AnimeCharacter character,
}) {
  final tone = ArchiveTone.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: tone.scrim,
    builder: (_) => ArchiveCharacterSheet(character: character),
  );
}

/// 角色详情弹层内容（由 [showArchiveCharacterSheet] 打开）。
class ArchiveCharacterSheet extends ConsumerWidget {
  const ArchiveCharacterSheet({required this.character, super.key});

  /// 列表页已知的角色摘要（id / 名字 / 头像 / 定位 / CV）
  final AnimeCharacter character;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tone = ArchiveTone.of(context);
    final info = character.character;
    final characterId = info?.bangumiId;
    final maxHeight = MediaQuery.of(context).size.height * 0.86;

    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: ArchiveGeometry.contentMaxWidth,
          maxHeight: maxHeight,
        ),
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(ArchiveGeometry.panelRadius * 2),
          ),
          child: Material(
            color: tone.surface,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                // 抓手：桌面端也保留「可拖拽关闭」的视觉暗示
                SizedBox(
                  width: 36,
                  height: 4,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: tone.hairline,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: ArchiveCode(
                          'CHARACTER / '
                          'WK-${(characterId ?? 0).toString().padLeft(5, '0')}',
                        ),
                      ),
                      ArchiveIconButton(
                        icon: Icons.close_rounded,
                        label: '关闭',
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: characterId == null
                      ? _SummaryBody(character: character)
                      : _DetailBody(characterId: characterId, seed: character),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 详情主体：watch 角色详情控制器，按 loading / error / data 三态渲染。
class _DetailBody extends ConsumerWidget {
  const _DetailBody({required this.characterId, required this.seed});

  final int characterId;
  final AnimeCharacter seed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detailAsync = ref.watch(characterDetailControllerProvider(characterId));
    // Riverpod 3 自动重试期间是 AsyncLoading(error:, retrying:)，
    // `when(error:)` 不触发——显式分支：数据 / 错误 / 骨架。
    final detail = detailAsync.value;
    if (detail != null) {
      return _SummaryBody(character: seed, detail: detail);
    }
    if (detailAsync.hasError) {
      return _SheetError(
        onRetry: () =>
            ref.invalidate(characterDetailControllerProvider(characterId)),
      );
    }
    return const _SheetSkeleton();
  }
}

/// 弹层正文：身份行 + 资料表 + 折叠简介。
/// 拿不到详情（或加载中骨架以外的降级）时只渲染列表页已知摘要。
class _SummaryBody extends StatelessWidget {
  const _SummaryBody({required this.character, this.detail});

  final AnimeCharacter character;
  final CharacterDetail? detail;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    final info = character.character;
    final detail = this.detail;
    final name = detail?.name.isNotEmpty == true ? detail!.name : (info?.name ?? '');
    final nameCn = detail?.nameCn ?? '';
    final imageUrl = (detail?.imageUrl.isNotEmpty == true)
        ? detail!.imageUrl
        : info?.imageUrl ?? '';

    final profile = detail?.profile ?? const <CharacterInfoField>[];
    final summary = detail?.summary ?? '';

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── 身份行：头像 + 名字/别名/定位/CV ──────────────
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Portrait(imageUrl: imageUrl),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: ArchiveType.section.copyWith(color: tone.ink),
                    ),
                    if (nameCn.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        nameCn,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ArchiveType.meta.copyWith(color: tone.muted),
                      ),
                    ],
                    const SizedBox(height: 10),
                    if ((character.role ?? '').isNotEmpty)
                      ArchiveCode(
                        character.role!.toUpperCase(),
                        color: tone.ink.withValues(alpha: 0.82),
                      ),
                    if (character.voiceActors?.isNotEmpty == true) ...[
                      const SizedBox(height: 6),
                      Text(
                        'CV  ${character.voiceActors!.map((v) => v.name ?? '').where((n) => n.isNotEmpty).join(' / ')}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: ArchiveType.meta.copyWith(color: tone.muted),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),

          // ── 资料表 ────────────────────────────────────────
          if (profile.isNotEmpty) ...[
            const SizedBox(height: 22),
            const ArchiveCode('PROFILE'),
            const SizedBox(height: 10),
            for (final (index, field) in profile.indexed) ...[
              if (index > 0) ...[
                const SizedBox(height: 8),
                ArchiveDivider(),
                const SizedBox(height: 8),
              ],
              ArchiveMetaLine(
                label: field.key,
                value: field.value,
                labelWidth: 96,
              ),
            ],
          ],

          // ── 简介（复用折叠区块；内容不超出折叠高时自动退化） ──
          if (summary.isNotEmpty) ...[
            const SizedBox(height: 24),
            ArchiveSynopsisBlock(
              code: 'BIOGRAPHY',
              title: '简介',
              fadeColor: tone.surface,
              child: Text(
                summary,
                style: ArchiveType.bodyRegular.copyWith(
                  color: tone.ink.withValues(alpha: 0.82),
                ),
              ),
            ),
          ],

          if (profile.isEmpty && summary.isEmpty) ...[
            const SizedBox(height: 24),
            Text(
              '暂无更多资料',
              style: ArchiveType.meta.copyWith(
                color: tone.muted.withValues(alpha: 0.65),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 角色立绘：3:4 小图，无图占位。
class _Portrait extends StatelessWidget {
  const _Portrait({required this.imageUrl});

  final String imageUrl;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return Container(
      width: 110,
      height: 147,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: tone.raised,
        borderRadius: BorderRadius.circular(ArchiveGeometry.coverRadius),
        border: Border.all(
          color: tone.hairline,
          width: ArchiveGeometry.hairlineWidth,
        ),
      ),
      child: imageUrl.isEmpty
          ? Icon(Icons.person_outline_rounded, color: tone.muted, size: 32)
          : CachedNetworkImage(
              imageUrl: imageUrl,
              memCacheWidth: 320,
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
              placeholder: (context, url) => ColoredBox(color: tone.raised),
              errorWidget: (context, url, error) => ColoredBox(
                color: tone.raised,
                child: Icon(
                  Icons.broken_image_outlined,
                  color: tone.muted,
                  size: 22,
                ),
              ),
            ),
    );
  }
}

/// 加载骨架：头像 + 两行文本（纸色占位，不用第三方骨架库）。
class _SheetSkeleton extends StatelessWidget {
  const _SheetSkeleton();

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    Widget block(double w, double h) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: tone.raised,
        borderRadius: BorderRadius.circular(ArchiveGeometry.coverRadius),
      ),
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              block(110, 147),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    block(180, 22),
                    const SizedBox(height: 10),
                    block(120, 14),
                    const SizedBox(height: 16),
                    block(80, 12),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          block(double.infinity, 14),
          const SizedBox(height: 10),
          block(double.infinity, 14),
          const SizedBox(height: 10),
          block(200, 14),
        ],
      ),
    );
  }
}

/// 加载失败：就地重试，不打断弹层。
class _SheetError extends StatelessWidget {
  const _SheetError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.wifi_off_rounded, color: tone.muted, size: 28),
          const SizedBox(height: 12),
          Text(
            '角色资料加载失败',
            style: ArchiveType.title.copyWith(color: tone.ink),
          ),
          const SizedBox(height: 6),
          Text(
            '请检查网络连接后重试',
            style: ArchiveType.meta.copyWith(color: tone.muted),
          ),
          const SizedBox(height: 16),
          ArchiveTextButton(
            onPressed: onRetry,
            icon: Icons.refresh_rounded,
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }
}
