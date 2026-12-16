import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movies/data/database/models/library_models.dart';
import 'package:movies/data/models/anime.dart';
import 'package:movies/data/models/calendar_day.dart';
import 'package:movies/providers.dart';
import 'package:movies/router/app_routes.dart';
import 'package:movies/router/resume_navigator.dart';
import 'package:movies/services/follow/follow_providers.dart';
import 'package:movies/state/home_controller.dart';
import 'package:movies/state/main_nav_index.dart';
import 'package:movies/ui/theme/archive_tokens.dart';
import 'package:movies/ui/widgets/archive/archive_ui.dart';
import 'package:movies/ui/widgets/not_ready.dart';

/// 主页：新番周历（今天展开成卡片架）+ 追更三列。
@RoutePage(name: 'HomeRoute')
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  /// 展开的是哪一天；null = 跟随今天
  int? _expandedWeekday;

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
    final homeAsync = ref.watch(homeControllerProvider);
    final followAsync = ref.watch(followFeedProvider);
    final tone = ArchiveTone.of(context);

    return Scaffold(
      backgroundColor: tone.pageEnd,
      body: Atmosphere(
        child: Stack(
          children: [
            Positioned.fill(
              child: homeAsync.when(
                loading: () => const NotReady(),
                error: (e, st) => ArchiveLoadError(message: e.toString()),
                data: (home) => SingleChildScrollView(
                  padding: archivePagePadding(context),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      buildWeekly(home),
                      const SizedBox(height: 30),
                      buildFollow(followAsync.value ?? const []),
                      const SizedBox(height: 24),
                      Divider(
                        height: ArchiveGeometry.hairlineWidth,
                        thickness: ArchiveGeometry.hairlineWidth,
                        color: tone.hairline,
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          ArchiveCode('WEEKLY / 按周一分组', color: tone.muted),
                          const Spacer(),
                          ArchiveCode('点开作品会立即检查', color: tone.muted),
                        ],
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              ),
            ),
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: FrostedHeader(
                child: ArchiveMasthead(
                  title: '动漫档案',
                  code: 'MOVIES / DISCOVERY ARCHIVE',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── 01 / WEEKLY ────────────────────────────────────────────────────

  Widget buildWeekly(HomeState home) {
    final today = DateTime.now().weekday;
    final expandedWeekday = _expandedWeekday ?? today;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ArchiveSection(
          title: '新番日历',
          code: '01 / WEEKLY',
          subtitle: '本周 7 天 · 共 ${home.total} 部 · 点一天展开',
          trailing: ArchiveCode(
            'TODAY / ${const ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'][today - 1]}',
            color: ArchiveTone.of(context).muted,
          ),
        ),
        const SizedBox(height: 6),
        for (final day in home.days)
          _WeekRow(
            day: day,
            expanded: day.weekday == expandedWeekday,
            onToggle: () => setState(
              () => _expandedWeekday = expandedWeekday == day.weekday
                  ? -1
                  : day.weekday,
            ),
            onAnimeTap: (anime, heroTag) => context.router.push(
              AnimeDetailRoute(animeId: anime.bangumiId, heroTag: heroTag),
            ),
          ),
      ],
    );
  }

  // ── 02 / FOLLOW（三列：全部追更条目，有更新的排前面 + 绿色说明）──────

  Widget buildFollow(List<LibraryResume> entries) {
    final tone = ArchiveTone.of(context);
    final updating = entries.where((entry) => entry.hasUpdate).toList();
    // followFeed 已把有更新的排在最前；这里按类型分组，保留顺序
    final tv = entries.where((entry) => entry.isAnime).toList();
    final comic = entries.where((entry) => entry.isComic).toList();
    final novel = entries.where((entry) => entry.isNovel).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ArchiveSection(
          title: '追更',
          code: '02 / FOLLOW',
          subtitle: entries.isEmpty
              ? '追更来自收藏与阅读记录'
              : updating.isEmpty
              ? '${entries.length} 部在追 · 暂无新内容'
              : '${updating.length} 部有更新 · 共 ${entries.length} 部在追',
          trailing: InkWell(
            onTap: () => ref.read(currentNavIndexProvider.notifier).goTo(2),
            child: ArchiveCode('查看全部 →', color: tone.ink),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _FollowColumn(code: 'TV', label: '番剧', entries: tv),
            ),
            const SizedBox(width: 24),
            Expanded(
              child: _FollowColumn(code: 'COMIC', label: '漫画', entries: comic),
            ),
            const SizedBox(width: 24),
            Expanded(
              child: _FollowColumn(code: 'NOVEL', label: '小说', entries: novel),
            ),
          ],
        ),
        if (entries.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: ArchiveCode('EMPTY / 还没有收藏或阅读记录', color: tone.muted),
          ),
      ],
    );
  }
}

/// 周历的一行：折叠态 = 紧凑一条；展开态 = 下方铺卡片架。
class _WeekRow extends StatelessWidget {
  const _WeekRow({
    required this.day,
    required this.expanded,
    required this.onToggle,
    required this.onAnimeTap,
  });

  final CalendarDay day;
  final bool expanded;
  final VoidCallback onToggle;
  final void Function(Anime anime, String? heroTag) onAnimeTap;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    final today = day.isToday;
    final count = day.animes.length;

    final header = InkWell(
      onTap: onToggle,
      hoverColor: tone.raised,
      child: Container(
        decoration: BoxDecoration(
          color: expanded ? tone.raised : null,
          border: Border(
            bottom: BorderSide(
              color: tone.hairline,
              width: ArchiveGeometry.hairlineWidth,
            ),
          ),
        ),
        child: Row(
          children: [
            if (today)
              Container(width: 2, height: expanded ? 48 : 56, color: tone.ink),
            SizedBox(
              width: 96,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 0, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      day.label,
                      style: (today ? ArchiveType.title : ArchiveType.meta)
                          .copyWith(color: today ? tone.ink : tone.muted),
                    ),
                    const SizedBox(height: 2),
                    ArchiveCode(day.dateLabel, color: tone.muted),
                  ],
                ),
              ),
            ),
            // 折叠态：三张叠放小封面（替代罗列番名，避免一行全是字）
            if (!expanded)
              SizedBox(
                width: 100,
                height: 46,
                child: Stack(
                  children: [
                    for (var i = 0; i < count.clamp(0, 3); i++)
                      Positioned(
                        left: i * 22.0,
                        top: 0,
                        child: _MiniCover(
                          url: day.animes[i].image,
                          active: i == 0,
                        ),
                      ),
                  ],
                ),
              ),
            if (expanded) const Spacer(),
            if (today && !expanded)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ArchiveCode('今天', color: tone.success),
              ),
            ArchiveCode('$count 部', color: tone.muted),
            const SizedBox(width: 10),
            Icon(
              expanded
                  ? Icons.expand_less_rounded
                  : Icons.chevron_right_rounded,
              size: 16,
              color: tone.muted,
            ),
            const SizedBox(width: 10),
          ],
        ),
      ),
    );

    if (!expanded) return header;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (var index = 0; index < count; index++)
                _ShelfCard(
                  anime: day.animes[index],
                  heroTag: 'weekly-${day.weekday}-$index',
                  onTap: () => onAnimeTap(
                    day.animes[index],
                    'weekly-${day.weekday}-$index',
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 展开态的单张番剧卡（120×196：封面 120×152 + 标题）
class _ShelfCard extends StatelessWidget {
  const _ShelfCard({
    required this.anime,
    required this.heroTag,
    required this.onTap,
  });

  final Anime anime;
  final String heroTag;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    final score = anime.score;

    return SizedBox(
      width: 120,
      child: InkWell(
        onTap: onTap,
        hoverColor: Colors.transparent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Hero(
              tag: heroTag,
              child: Container(
                width: 120,
                height: 152,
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
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.network(
                      anime.image,
                      cacheWidth: 240,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Icon(
                        Icons.image_not_supported_outlined,
                        size: 18,
                        color: tone.muted,
                      ),
                    ),
                    if (score != null)
                      Positioned(
                        left: 6,
                        top: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: tone.ink.withValues(alpha: 0.78),
                            borderRadius: BorderRadius.circular(2),
                          ),
                          child: Text(
                            score.toStringAsFixed(1),
                            style: ArchiveType.code.copyWith(
                              color: tone.milk,
                              letterSpacing: 0.2,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              anime.title ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ArchiveType.meta.copyWith(
                color: tone.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniCover extends StatelessWidget {
  const _MiniCover({required this.url, this.active = false});

  final String url;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return Container(
      width: 34,
      height: 46,
      decoration: BoxDecoration(
        color: tone.raised,
        borderRadius: BorderRadius.circular(2),
        border: Border.all(
          color: active ? tone.hairlineStrong : tone.hairline,
          width: ArchiveGeometry.hairlineWidth,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.network(
        url,
        cacheWidth: 68,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
  }
}

/// 追更的一列（TV / COMIC / NOVEL）
class _FollowColumn extends StatelessWidget {
  const _FollowColumn({
    required this.code,
    required this.label,
    required this.entries,
  });

  final String code;
  final String label;
  final List<LibraryResume> entries;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            ArchiveCode(code, color: tone.ink),
            const SizedBox(width: 8),
            Text(label, style: ArchiveType.micro.copyWith(color: tone.muted)),
            const Spacer(),
            ArchiveCode('${entries.length} 部', color: tone.muted),
          ],
        ),
        const SizedBox(height: 6),
        Divider(
          height: ArchiveGeometry.hairlineWidth,
          thickness: ArchiveGeometry.hairlineWidth,
          color: tone.hairline,
        ),
        if (entries.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: ArchiveCode('—', color: tone.muted),
          )
        else
          for (final entry in entries.take(3)) _FollowRow(entry: entry),
      ],
    );
  }
}

class _FollowRow extends StatelessWidget {
  const _FollowRow({required this.entry});

  final LibraryResume entry;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return InkWell(
      hoverColor: tone.raised,
      onTap: () {
        final bangumiId = entry.bangumiId;
        if (bangumiId != null) {
          context.router.push(AnimeDetailRoute(animeId: bangumiId));
        } else {
          context.openLibraryResume(
            entry,
            unitId: entry.latestUnitId,
            episode: entry.latestUnitCount,
          );
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36,
              height: 48,
              decoration: BoxDecoration(
                color: tone.raised,
                borderRadius: BorderRadius.circular(2),
                border: Border.all(
                  color: tone.hairline,
                  width: ArchiveGeometry.hairlineWidth,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: (entry.posterUrl ?? '').isEmpty
                  ? Icon(Icons.menu_book_outlined, size: 14, color: tone.muted)
                  : Image.network(
                      entry.posterUrl!,
                      cacheWidth: 72,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ArchiveType.meta.copyWith(
                      color: tone.ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    entry.followLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ArchiveType.code.copyWith(
                      // 有更新的用苔绿，只是“在追”的用 muted
                      color: entry.hasUpdate ? tone.success : tone.muted,
                      letterSpacing: 0.2,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
