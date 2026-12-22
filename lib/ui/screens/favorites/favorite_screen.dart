import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movies/data/database/models/library_models.dart';
import 'package:movies/providers.dart';
import 'package:movies/router/resume_navigator.dart';
import 'package:movies/services/follow/follow_providers.dart';
import 'package:movies/ui/theme/archive_tokens.dart';
import 'package:movies/ui/widgets/archive/archive_focus_pager.dart';
import 'package:movies/ui/widgets/archive/archive_ui.dart';
import 'package:movies/ui/widgets/not_ready.dart';

/// 收藏夹 = 继续观看 + 「收藏与追更」合并列表。
///
/// 顺序规则：有更新的排最前（后端 `followFeed` 已排好），其余按最近阅读。
/// 不再区分「收藏」和「追更」两个 tab —— 收藏即追更，取消收藏就退出列表。
@RoutePage(name: 'FavoriteRoute')
class FavoriteScreen extends ConsumerStatefulWidget {
  const FavoriteScreen({super.key});

  @override
  ConsumerState<FavoriteScreen> createState() => _FavoriteScreenState();
}

class _FavoriteScreenState extends ConsumerState<FavoriteScreen> {
  /// 每页条数（底部 archive_pager 翻页）
  static const int _pageSize = 12;

  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final dataReadyAsync = ref.watch(dataReadyProvider);
    return dataReadyAsync.when(
      error: (e, st) => ArchiveLoadError(message: e.toString()),
      loading: () => const NotReady(),
      data: (_) => buildScreen(),
    );
  }

  Widget buildScreen() {
    final tone = ArchiveTone.of(context);
    final recentAsync = ref.watch(recentPlaysProvider);
    final feedAsync = ref.watch(followFeedProvider);

    return Scaffold(
      backgroundColor: tone.pageEnd,
      body: Atmosphere(
        child: Stack(
          children: [
            Positioned.fill(
              child: feedAsync.when(
                loading: () => const NotReady(),
                error: (e, st) => ArchiveLoadError(message: e.toString()),
                data: (entries) {
                  final recent = recentAsync.value ?? const <LibraryResume>[];
                  final totalPages = entries.isEmpty
                      ? 1
                      : ((entries.length + _pageSize - 1) ~/ _pageSize);
                  final safePage = _page.clamp(0, totalPages - 1);
                  if (safePage != _page) {
                    // 列表变短（取消收藏/刷新）时把页码拉回合法范围
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) setState(() => _page = safePage);
                    });
                  }
                  final start = safePage * _pageSize;
                  final pageItems = entries
                      .skip(start)
                      .take(_pageSize)
                      .toList();

                  return Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1180),
                      child: SingleChildScrollView(
                        padding: archivePagePadding(context),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (recent.isNotEmpty) ...[
                              ArchiveSection(
                                title: '继续观看',
                                code: '01 / RESUME',
                                subtitle: '上次看到的位置 · 点一下直接进入',
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 12,
                                runSpacing: 12,
                                children: [
                                  for (final resume in recent)
                                    _ResumeCard(
                                      resume: resume,
                                      onTap: () =>
                                          context.openLibraryResume(resume),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 28),
                            ],
                            ArchiveSection(
                              title: '收藏与追更',
                              code: '02 / ARCHIVE',
                              subtitle: entries.isEmpty
                                  ? '还没有收藏 · 在详情页点收藏就会出现在这里'
                                  : '${entries.length} 条记录 · 有更新的排在最前',
                            ),
                            const SizedBox(height: 6),
                            if (entries.isEmpty)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 48),
                                child: Center(
                                  child: ArchiveCode('EMPTY / NO RECORDS'),
                                ),
                              )
                            else
                              for (final entry in pageItems)
                                _ArchiveRow(
                                  entry: entry,
                                  onOpen: () =>
                                      _open(entry, latest: entry.hasUpdate),
                                  onRemove: entry.favorite
                                      ? () => _removeFavorite(entry)
                                      : null,
                                ),
                            if (totalPages > 1) ...[
                              const SizedBox(height: 18),
                              _buildPager(
                                tone: tone,
                                page: safePage,
                                totalPages: totalPages,
                                total: entries.length,
                                start: start,
                                shown: pageItems.length,
                              ),
                            ],
                            const SizedBox(height: 48),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: FrostedHeader(
                child: ArchiveMasthead(
                  title: '收藏夹',
                  code: 'ARCHIVE / FAVORITES',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 点开：有更新就直奔最新一话/一集，否则回上次位置
  void _open(LibraryResume entry, {bool latest = false}) {
    if (!latest) {
      context.openLibraryResume(entry);
      return;
    }
    context.openLibraryResume(
      entry,
      unitId: entry.latestUnitId,
      episode: entry.latestUnitCount,
    );
  }

  Future<void> _removeFavorite(LibraryResume entry) async {
    final ok = await ref
        .read(favoriteRepositoryProvider)
        .removeFavorite(entry.id);
    if (!mounted) return;
    if (ok) {
      ref.invalidate(followFeedProvider);
      ref.invalidate(recentPlaysProvider);
    }
  }

  Widget _buildPager({
    required ArchiveTone tone,
    required int page,
    required int totalPages,
    required int total,
    required int start,
    required int shown,
  }) {
    return Column(
      children: [
        Divider(
          height: ArchiveGeometry.hairlineWidth,
          thickness: ArchiveGeometry.hairlineWidth,
          color: tone.hairline,
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 40,
          child: LayoutBuilder(
            builder: (context, constraints) {
              // 手机竖屏：左右两侧的页码/范围文案让位给翻页器
              final compact = constraints.maxWidth < 480;
              return Row(
                children: [
                  if (!compact) ...[
                    ArchiveCode(
                      'PAGE ${(page + 1).toString().padLeft(2, '0')} / '
                      '${totalPages.toString().padLeft(2, '0')}',
                      color: tone.muted,
                    ),
                    const SizedBox(width: 18),
                  ],
                  // ArchiveFocusPager 内部用 LayoutBuilder → 必须给有界宽度
                  Expanded(
                    child: ArchiveFocusPager(
                      page: page,
                      totalPages: totalPages,
                      onPageChanged: (next) => setState(() => _page = next),
                    ),
                  ),
                  if (!compact) ...[
                    const SizedBox(width: 18),
                    ArchiveCode(
                      '${start + 1}–${start + shown} / $total',
                      color: tone.muted,
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// 收藏/追更一行：封面 + 标题 + 编号/类型 + 更新说明 + 时间 + 动作。
class _ArchiveRow extends StatelessWidget {
  const _ArchiveRow({required this.entry, required this.onOpen, this.onRemove});

  final LibraryResume entry;
  final VoidCallback onOpen;

  /// 收藏中才给「取消收藏」；读过但没收藏的显示「未收藏」
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    final updating = entry.hasUpdate;

    return InkWell(
      onTap: onOpen,
      hoverColor: tone.raised,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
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
            _Cover(url: entry.posterUrl),
            const SizedBox(width: 14),
            Expanded(
              flex: 4,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ArchiveType.title.copyWith(color: tone.ink),
                  ),
                  const SizedBox(height: 4),
                  ArchiveCode(_codeLine(entry), color: tone.muted),
                ],
              ),
            ),
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.followLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ArchiveType.meta.copyWith(
                      color: updating ? tone.success : tone.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  ArchiveCode(_relative(entry.updatedAt), color: tone.muted),
                ],
              ),
            ),
            const SizedBox(width: 12),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }

  String _codeLine(LibraryResume entry) {
    final kind = entry.isComic
        ? '漫画'
        : entry.isNovel
        ? '小说'
        : (entry.type ?? 'TV');
    final id = entry.bangumiId;
    return id == null ? 'LOCAL · $kind' : 'WK-$id · $kind';
  }

  static String _relative(DateTime at) {
    final diff = DateTime.now().difference(at);
    if (diff.inMinutes < 1) return '刚刚';
    if (diff.inHours < 1) return '${diff.inMinutes} 分钟前';
    if (diff.inHours < 24) return '${diff.inHours} 小时前';
    if (diff.inDays == 1) return '昨天';
    if (diff.inDays < 30) return '${diff.inDays} 天前';
    return '${at.year}-${at.month.toString().padLeft(2, '0')}-'
        '${at.day.toString().padLeft(2, '0')}';
  }
}

class _Cover extends StatelessWidget {
  const _Cover({required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    final src = url ?? '';
    return Container(
      width: 40,
      height: 54,
      decoration: BoxDecoration(
        color: tone.raised,
        borderRadius: BorderRadius.circular(ArchiveGeometry.coverRadius),
        border: Border.all(
          color: tone.hairline,
          width: ArchiveGeometry.hairlineWidth,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: src.isEmpty
          ? Icon(Icons.menu_book_outlined, size: 16, color: tone.muted)
          : Image.network(
              src,
              cacheWidth: 80,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Icon(
                Icons.broken_image_outlined,
                size: 16,
                color: tone.muted,
              ),
            ),
    );
  }
}

/// 继续观看卡片：海报 + 标题 + 「第 N 集 / 话名」
class _ResumeCard extends StatelessWidget {
  const _ResumeCard({required this.resume, required this.onTap});

  final LibraryResume resume;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return SizedBox(
      width: 104,
      child: PressableScale(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 104,
              height: 118,
              decoration: BoxDecoration(
                color: tone.raised,
                borderRadius: BorderRadius.circular(
                  ArchiveGeometry.coverRadius,
                ),
                border: Border.all(
                  color: tone.hairline,
                  width: ArchiveGeometry.hairlineWidth,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: (resume.posterUrl ?? '').isEmpty
                  ? Icon(
                      Icons.movie_filter_outlined,
                      color: tone.muted,
                      size: 22,
                    )
                  : Image.network(
                      resume.posterUrl!,
                      cacheWidth: 240,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Icon(
                        Icons.broken_image_outlined,
                        color: tone.muted,
                        size: 22,
                      ),
                    ),
            ),
            const SizedBox(height: 6),
            Text(
              resume.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ArchiveType.micro.copyWith(
                color: tone.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              resume.progressLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ArchiveType.code.copyWith(color: tone.muted),
            ),
          ],
        ),
      ),
    );
  }
}
