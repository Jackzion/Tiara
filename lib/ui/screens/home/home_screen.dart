import 'dart:math' as math;

import 'package:auto_route/auto_route.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movies/data/models/anime.dart';
import 'package:movies/data/models/calendar_day.dart';
import 'package:movies/providers.dart';
import 'package:movies/router/app_routes.dart';
import 'package:movies/state/home_controller.dart';
import 'package:movies/ui/theme/archive_tokens.dart';
import 'package:movies/ui/widgets/archive/archive_ui.dart';
import 'package:movies/ui/widgets/not_ready.dart';

/// 主页：极简线条风格的周更索引 + 选中日的番剧卡片墙。
///
/// 左侧是「周索引」：选中的 weekday 展开，其余 weekday 以 Expanded 等分剩余高度；
/// 悬浮在索引区域滚动鼠标滚轮会切换选中的 weekday。右侧是当日更新的番剧卡片，
/// 底部对内容做渐变模糊覆盖，而不是一个固定底栏组件。
@RoutePage(name: 'HomeRoute')
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  /// 选中的 weekday；null = 跟随今天
  int? _selectedWeekday;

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
    final tone = ArchiveTone.of(context);
    final days = homeAsync.value?.days ?? const <CalendarDay>[];
    final selected = _resolveSelected(days);
    final headerDate = selected?.date ?? DateTime.now();
    final headerLabel = selected?.label ?? _weekdayLabel(headerDate.weekday);

    return Scaffold(
      backgroundColor: tone.pageEnd,
      body: Atmosphere(
        child: Stack(
          children: [
            Positioned.fill(
              child: homeAsync.when(
                loading: () => const NotReady(),
                error: (e, st) => ArchiveLoadError(message: e.toString()),
                data: (home) {
                  if (home.days.isEmpty) {
                    return Center(
                      child: ArchiveCode(
                        'NO SCHEDULE / 本周暂无放送数据',
                        color: tone.muted,
                      ),
                    );
                  }
                  return _buildContent(home, selected);
                },
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: FrostedHeader(
                child: LayoutBuilder(
                  builder: (context, constraints) => Row(
                    children: [
                      const Expanded(
                        child: ArchiveMasthead(
                          title: '新番周历',
                          code: 'WEEKLY / AIRING TIMELINE',
                        ),
                      ),
                      if (constraints.maxWidth >= 640) ...[
                        const SizedBox(width: 16),
                        _HeaderDate(label: headerLabel, date: headerDate),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(HomeState home, CalendarDay? selected) {
    final days = [...home.days]..sort((a, b) => a.weekday.compareTo(b.weekday));
    final selectedDay =
        selected ??
        days.firstWhere(
          (day) => day.weekday == DateTime.now().weekday,
          orElse: () => days.first,
        );
    final contentPadding = EdgeInsets.fromLTRB(
      ArchiveGeometry.pagePadding,
      MediaQuery.paddingOf(context).top + 72,
      ArchiveGeometry.pagePadding,
      0,
    );

    return Padding(
      padding: contentPadding,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide =
              constraints.maxWidth >= 860 && constraints.maxHeight >= 420;
          if (!wide) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _CompactWeekBar(
                  days: days,
                  selectedWeekday: selectedDay.weekday,
                  onSelect: _selectDay,
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: _DayUpdateStack(
                    days: days,
                    selectedWeekday: selectedDay.weekday,
                  ),
                ),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 220,
                child: _WeekGanttIndex(
                  days: days,
                  selectedWeekday: selectedDay.weekday,
                  onSelect: _selectDay,
                ),
              ),
              const SizedBox(width: 28),
              Expanded(
                child: _DayUpdateStack(
                  days: days,
                  selectedWeekday: selectedDay.weekday,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  CalendarDay? _resolveSelected(List<CalendarDay> days) {
    if (days.isEmpty) return null;
    final weekday = _selectedWeekday ?? DateTime.now().weekday;
    return days.firstWhere(
      (day) => day.weekday == weekday,
      orElse: () => days.firstWhere(
        (day) => day.weekday == DateTime.now().weekday,
        orElse: () => days.first,
      ),
    );
  }

  void _selectDay(int weekday) {
    if (_selectedWeekday == weekday) return;
    setState(() => _selectedWeekday = weekday);
  }
}

String _weekdayLabel(int weekday) =>
    '周${const ['一', '二', '三', '四', '五', '六', '日'][weekday - 1]}';

/// 顶部右侧日期 + ISO 周编号。
class _HeaderDate extends StatelessWidget {
  const _HeaderDate({required this.label, required this.date});

  final String label;
  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '${date.month}月${date.day}日 · $label',
          style: ArchiveType.meta.copyWith(
            color: tone.ink.withValues(alpha: 0.86),
            fontSize: 13,
          ),
        ),
        const SizedBox(height: 4),
        ArchiveCode(
          'WEEK ${_isoWeekNumber(date)} / ${date.year}',
          color: tone.muted,
        ),
      ],
    );
  }
}

int _isoWeekNumber(DateTime date) {
  final day = DateTime.utc(date.year, date.month, date.day);
  final thursday = day.add(Duration(days: 3 - ((day.weekday + 6) % 7)));
  final firstThursday = DateTime.utc(thursday.year, 1, 1);
  final firstWeekday = (firstThursday.weekday + 6) % 7;
  final firstThursdayOfYear = firstThursday.add(
    Duration(days: 3 - firstWeekday),
  );
  return 1 + thursday.difference(firstThursdayOfYear).inDays ~/ 7;
}

/// 左侧极简线条周索引。选中的 weekday 展开，其余 weekday 等分剩余高度。
class _WeekGanttIndex extends StatelessWidget {
  const _WeekGanttIndex({
    required this.days,
    required this.selectedWeekday,
    required this.onSelect,
  });

  final List<CalendarDay> days;
  final int selectedWeekday;
  final ValueChanged<int> onSelect;

  static const _collapsedStarts = [60.0, 54.0, 64.0, 52.0, 58.0, 48.0, 50.0];

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    final ordered = [...days]..sort((a, b) => a.weekday.compareTo(b.weekday));
    final selected = ordered.firstWhere(
      (day) => day.weekday == selectedWeekday,
      orElse: () => ordered.first,
    );
    final maxCount = ordered.fold<int>(
      1,
      (max, day) => math.max(max, day.animes.length),
    );

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerSignal: (event) {
        if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
        final current = ordered.indexWhere(
          (day) => day.weekday == selected.weekday,
        );
        final next = (current + (event.scrollDelta.dy > 0 ? 1 : -1)).clamp(
          0,
          ordered.length - 1,
        );
        if (next != current) onSelect(ordered[next].weekday);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ArchiveCode('WEEK INDEX', color: tone.ink.withValues(alpha: 0.8)),
              const Spacer(),
              ArchiveCode('SCROLL ↕', color: tone.muted, fontSize: 7.5),
            ],
          ),
          const SizedBox(height: 4),
          Divider(
            height: ArchiveGeometry.hairlineWidth,
            thickness: ArchiveGeometry.hairlineWidth,
            color: tone.ink.withValues(alpha: 0.18),
          ),
          const SizedBox(height: 3),
          SizedBox(
            height: 6,
            child: CustomPaint(
              painter: _RulerPainter(
                color: tone.ink.withValues(alpha: 0.22),
                vertical: false,
              ),
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final available = constraints.maxHeight;
                final others = ordered.length - 1;
                final desired = math.min(
                  270.0,
                  math.max(200.0, available * 0.36),
                );
                final selectedHeight = math.max(
                  160.0,
                  math.min(desired, available - 28.0 * others),
                );
                return Stack(
                  children: [
                    Positioned(
                      left: -11,
                      top: 0,
                      bottom: 0,
                      width: 6,
                      child: CustomPaint(
                        painter: _RulerPainter(
                          color: tone.ink.withValues(alpha: 0.18),
                          vertical: true,
                        ),
                      ),
                    ),
                    Positioned(
                      left: -8,
                      top: 0,
                      bottom: 0,
                      width: 1,
                      child: ColoredBox(
                        color: tone.ink.withValues(alpha: 0.14),
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final day in ordered)
                          if (day.weekday == selected.weekday)
                            SizedBox(
                              height: selectedHeight,
                              child: _SelectedDayBlock(
                                day: day,
                                height: selectedHeight,
                                onTap: () => onSelect(day.weekday),
                              ),
                            )
                          else
                            Expanded(
                              child: _CollapsedDayRow(
                                day: day,
                                lineStart: _collapsedStarts[day.weekday - 1],
                                lineWidth:
                                    60 + (day.animes.length / maxCount) * 72,
                                onTap: () => onSelect(day.weekday),
                              ),
                            ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// 选中的 weekday：展开 top N 部作品的甘特线，日线最长。
class _SelectedDayBlock extends StatelessWidget {
  const _SelectedDayBlock({
    required this.day,
    required this.height,
    required this.onTap,
  });

  final CalendarDay day;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    final shows = day.animes.take(_showCount(height)).toList();
    const lineTop = 80.0;
    const lineGap = 34.0;

    return Stack(
      children: [
        Positioned(
          left: 0,
          top: 0,
          child: GestureDetector(
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                ArchiveCode(day.code, color: tone.ink),
                const SizedBox(height: 1),
                Text(
                  day.label,
                  style: ArchiveType.title.copyWith(
                    color: tone.ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                ArchiveCode(
                  '${day.animes.length} 部',
                  color: tone.muted,
                  fontSize: 7.5,
                ),
              ],
            ),
          ),
        ),
        // 选中日的 day line 是全索引最长的一条。
        Positioned(
          left: 52,
          top: 22,
          child: Container(width: 144, height: 2, color: tone.ink),
        ),
        Positioned(
          left: 198,
          top: 20,
          child: _Capsule(color: tone.ink, width: 14, height: 6),
        ),
        for (var i = 0; i < shows.length; i++)
          ..._showLine(tone, shows[i], i, lineTop + i * lineGap),
        if (shows.isEmpty)
          Positioned(
            left: 52,
            top: lineTop,
            child: ArchiveCode('— / 暂无更新', color: tone.muted),
          ),
      ],
    );
  }

  List<Widget> _showLine(ArchiveTone tone, Anime anime, int index, double y) {
    final start = 52 + (anime.bangumiId % 36);
    final lineWidth = math.min(_showLineWidth(anime), 220.0 - start - 16);
    return [
      Positioned(
        left: 4,
        top: y - 5,
        child: ArchiveCode(
          '${index + 1}'.padLeft(2, '0'),
          color: tone.muted,
          fontSize: 7.2,
        ),
      ),
      Positioned(
        left: start.toDouble(),
        top: y - 15,
        child: SizedBox(
          width: math.max(60, 220.0 - start - 6).toDouble(),
          child: Text(
            anime.title ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ArchiveType.micro.copyWith(
              color: tone.ink.withValues(alpha: 0.86),
              fontSize: 9,
              height: 1.1,
            ),
          ),
        ),
      ),
      Positioned(
        left: start.toDouble(),
        top: y,
        child: Container(width: lineWidth, height: 1, color: tone.ink),
      ),
      Positioned(
        left: start + lineWidth + 3,
        top: y - 1.2,
        child: _Capsule(color: tone.ink, width: 7, height: 3),
      ),
    ];
  }
}

int _showCount(double blockHeight) {
  final fit = ((blockHeight - 94) / 34).floor();
  return fit.clamp(0, 5).toInt();
}

/// 日历接口不返回单集时长/话数；用它已有的 episodes，缺失时按 id 给一个稳定
/// 的视觉时长（只影响左侧索引线的长度，不展示具体数值）。
double _showLineWidth(Anime anime) {
  final episodes = anime.episodes;
  final durationUnits = episodes != null && episodes > 0
      ? episodes.toDouble()
      : 8 + (anime.bangumiId % 18).toDouble();
  return 28 + (durationUnits.clamp(1, 60) / 60) * 70;
}

/// 非选中 weekday：一条线占据 Expanded 分到的高度，垂直居中。
class _CollapsedDayRow extends StatelessWidget {
  const _CollapsedDayRow({
    required this.day,
    required this.lineStart,
    required this.lineWidth,
    required this.onTap,
  });

  final CalendarDay day;
  final double lineStart;
  final double lineWidth;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final mid = constraints.maxHeight / 2;
        final width = lineWidth.clamp(60.0, 132.0).toDouble();
        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            hoverColor: tone.raised.withValues(alpha: 0.35),
            child: Stack(
              children: [
                Positioned(
                  left: 0,
                  top: mid - 10,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ArchiveCode(day.code, color: tone.muted, fontSize: 8),
                      const SizedBox(width: 4),
                      Text(
                        day.label,
                        style: ArchiveType.micro.copyWith(
                          color: tone.muted,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  left: lineStart,
                  top: mid - 1,
                  child: Container(
                    width: width,
                    height: 2,
                    color: tone.ink.withValues(alpha: 0.38),
                  ),
                ),
                Positioned(
                  left: lineStart + width + 3,
                  top: mid - 2,
                  child: _Capsule(
                    color: tone.ink.withValues(alpha: 0.55),
                    width: 10,
                    height: 4,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Capsule extends StatelessWidget {
  const _Capsule({
    required this.color,
    required this.width,
    required this.height,
  });

  final Color color;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(height / 2),
      ),
    );
  }
}

/// 档案刻度尺：顶部横向 / 左侧纵向。
class _RulerPainter extends CustomPainter {
  const _RulerPainter({required this.color, required this.vertical});

  final Color color;
  final bool vertical;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    const step = 10.0;
    if (vertical) {
      for (var y = 0.0, i = 0; y <= size.height; y += step, i++) {
        final len = i % 4 == 0 ? 4.0 : 2.0;
        canvas.drawLine(Offset(0, y), Offset(len, y), paint);
      }
    } else {
      for (var x = 0.0, i = 0; x <= size.width; x += step, i++) {
        final len = i % 4 == 0 ? 5.0 : 2.0;
        canvas.drawLine(Offset(x, 0), Offset(x, len), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _RulerPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.vertical != vertical;
}

/// 窄屏：横向 weekday 选择条。
class _CompactWeekBar extends StatelessWidget {
  const _CompactWeekBar({
    required this.days,
    required this.selectedWeekday,
    required this.onSelect,
  });

  final List<CalendarDay> days;
  final int selectedWeekday;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return SizedBox(
      height: 52,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: days.length,
        separatorBuilder: (_, _) => const SizedBox(width: 18),
        itemBuilder: (context, index) {
          final day = days[index];
          final active = day.weekday == selectedWeekday;
          return InkWell(
            onTap: () => onSelect(day.weekday),
            hoverColor: tone.raised.withValues(alpha: 0.35),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ArchiveCode(
                        day.code,
                        color: active ? tone.ink : tone.muted,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        day.label,
                        style: ArchiveType.micro.copyWith(
                          color: active ? tone.ink : tone.muted,
                          fontWeight: active
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: active ? 52.0 : 28.0,
                    height: 2,
                    color: active ? tone.ink : tone.ink.withValues(alpha: 0.32),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 每天一个懒加载页面，用 IndexedStack 保留已访问 day 的卡片与图片状态：
/// 切换 weekday 不重建对应卡片，滚动位置与已解码图片都不会丢失。
class _DayUpdateStack extends StatefulWidget {
  const _DayUpdateStack({required this.days, required this.selectedWeekday});

  final List<CalendarDay> days;
  final int selectedWeekday;

  @override
  State<_DayUpdateStack> createState() => _DayUpdateStackState();
}

class _DayUpdateStackState extends State<_DayUpdateStack> {
  final Set<int> _visited = {};

  @override
  void initState() {
    super.initState();
    _visited.add(widget.selectedWeekday);
  }

  @override
  void didUpdateWidget(covariant _DayUpdateStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedWeekday != oldWidget.selectedWeekday) {
      _visited.add(widget.selectedWeekday);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedIndex = widget.days.indexWhere(
      (day) => day.weekday == widget.selectedWeekday,
    );
    return IndexedStack(
      index: selectedIndex < 0 ? 0 : selectedIndex,
      sizing: StackFit.expand,
      children: [
        for (final day in widget.days)
          if (_visited.contains(day.weekday))
            _DayUpdateSection(key: ValueKey(day.weekday), day: day)
          else
            const SizedBox.shrink(),
      ],
    );
  }
}

/// 当日更新的海报卡片墙。
class _DayUpdateSection extends StatelessWidget {
  const _DayUpdateSection({required this.day, super.key});

  final CalendarDay day;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ArchiveSection(
          title: '${day.label}更新列表',
          code: '01 / ${day.code}',
          subtitle:
              '${day.date.month} 月 ${day.date.day} 日 · 共 ${day.animes.length} 部作品 · 按在看排序',
          trailing: ArchiveCode(
            '${day.animes.length} 部 / 按在看排序',
            color: tone.muted,
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final columns = (width / 200).floor().clamp(2, 7).toInt();
              const gap = 18.0;
              final cardWidth = (width - gap * (columns - 1)) / columns;
              final posterHeight = cardWidth * 1.5;
              final extent = posterHeight + 74;
              return GridView.builder(
                primary: false,
                padding: EdgeInsets.zero,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: gap,
                  mainAxisSpacing: 20,
                  mainAxisExtent: extent,
                ),
                itemCount: day.animes.length,
                itemBuilder: (context, index) {
                  final anime = day.animes[index];
                  final heroTag =
                      'weekly-${day.weekday}-${anime.bangumiId}-$index';
                  return _HomeAnimeCard(
                    anime: anime,
                    width: cardWidth,
                    posterHeight: posterHeight,
                    heroTag: heroTag,
                    onTap: () => context.router.push(
                      AnimeDetailRoute(
                        animeId: anime.bangumiId,
                        heroTag: heroTag,
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _HomeAnimeCard extends StatelessWidget {
  const _HomeAnimeCard({
    required this.anime,
    required this.width,
    required this.posterHeight,
    required this.heroTag,
    required this.onTap,
  });

  final Anime anime;
  final double width;
  final double posterHeight;
  final String heroTag;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    final score = anime.score;
    final date = anime.aired;
    final doing = anime.doing;
    final meta = [
      if (date != null) '${date.year}.${date.month.toString().padLeft(2, '0')}',
      if (doing != null) '在看 ${_formatCount(doing)}',
    ].join(' · ');

    return InkWell(
      onTap: onTap,
      hoverColor: Colors.transparent,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Hero(
            tag: heroTag,
            child: Container(
              width: width,
              height: posterHeight,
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
                  if (anime.image.isEmpty)
                    Icon(
                      Icons.image_not_supported_outlined,
                      size: 18,
                      color: tone.muted,
                    )
                  else
                    CachedNetworkImage(
                      imageUrl: anime.image,
                      // 固定解码尺寸，窗口缩放时 provider cache key 不变化，
                      // 不会因为 cardWidth 改变而重新下载 / 解码。
                      memCacheWidth: 480,
                      maxWidthDiskCache: 480,
                      fit: BoxFit.cover,
                      fadeInDuration: Duration.zero,
                      fadeOutDuration: Duration.zero,
                      placeholder: (_, _) => ColoredBox(color: tone.raised),
                      errorWidget: (_, _, _) => Icon(
                        Icons.image_not_supported_outlined,
                        size: 18,
                        color: tone.muted,
                      ),
                    ),
                  if (score != null)
                    Positioned(
                      left: 8,
                      top: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: tone.ink.withValues(alpha: 0.82),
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
          const SizedBox(height: 8),
          SizedBox(
            height: 36,
            child: Text(
              anime.title ?? '',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: ArchiveType.title.copyWith(
                color: tone.ink,
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ArchiveType.micro.copyWith(
                    color: tone.muted,
                    fontSize: 10.5,
                  ),
                ),
              ),
              if (score != null) ...[
                const SizedBox(width: 6),
                Text(
                  '★ ${score.toStringAsFixed(1)}',
                  style: ArchiveType.micro.copyWith(
                    color: tone.warning,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Container(
            height: 1.5,
            width: double.infinity,
            color: tone.ink.withValues(alpha: 0.15),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                heightFactor: 1,
                widthFactor: ((score ?? 0) / 10).clamp(0.0, 1.0).toDouble(),
                child: ColoredBox(color: tone.ink.withValues(alpha: 0.85)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _formatCount(int value) {
  final text = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    if (i > 0 && (text.length - i) % 3 == 0) buffer.write(',');
    buffer.write(text[i]);
  }
  return buffer.toString();
}
