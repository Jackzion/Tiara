import 'package:auto_route/auto_route.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lumberdash/lumberdash.dart';
import 'package:movies/data/database/models/library_models.dart';
import 'package:movies/data/library/library_codec.dart';
import 'package:movies/data/models/anime_details.dart';
import 'package:movies/data/models/novel_source.dart';
import 'package:movies/data/models/play_context.dart';
import 'package:movies/providers.dart';
import 'package:movies/router/app_routes.dart';
import 'package:movies/router/resume_navigator.dart';
import 'package:movies/services/follow/follow_providers.dart';
import 'package:movies/state/anime_detail_controller.dart';
import 'package:movies/state/main_nav_index.dart';
import 'package:movies/state/search_state.dart';
import 'package:movies/ui/screens/anime_detail/anime_overview.dart';
import 'package:movies/ui/screens/anime_detail/anime_related_section.dart';
import 'package:movies/ui/screens/anime_detail/detail_banner.dart';
import 'package:movies/ui/screens/anime_detail/detail_image.dart';
import 'package:movies/ui/screens/comic_source_sheet/comic_source_sheet.dart';
import 'package:movies/ui/screens/novel_source_sheet/novel_source_sheet.dart';
import 'package:movies/ui/screens/source_sheet/source_sheet.dart';
import 'package:movies/ui/theme/archive_tokens.dart';
import 'package:movies/ui/widgets/archive/archive_character_sheet.dart';
import 'package:movies/ui/widgets/archive/archive_ui.dart';
import 'package:movies/ui/widgets/net_error_view.dart';
import 'package:movies/ui/widgets/not_ready.dart';
import 'package:movies/ui/widgets/toast/toast_controller.dart';
import 'package:movies/ui/widgets/toast/toast_scope.dart';

/// 动漫详情页：图版横幅 + 档案条目（简介 / 章节 / 标签 / 预告 / 演职员）。
@RoutePage(name: 'AnimeDetailRoute')
class AnimeDetail extends ConsumerStatefulWidget {
  final int animeId;

  /// 来源页 Hero 标签（列表页点击处生成），配对海报 Hero 动画
  final String? heroTag;

  const AnimeDetail(this.animeId, {this.heroTag, super.key});

  @override
  ConsumerState<AnimeDetail> createState() => _AnimeDetailState();
}

class _AnimeDetailState extends ConsumerState<AnimeDetail> {
  Timer? _followTimer;

  @override
  void initState() {
    super.initState();
    // 首屏稳定后再查追更：1 个请求（/v0/episodes），不挡渲染
    _followTimer = Timer(const Duration(milliseconds: 300), _checkFollow);
  }

  @override
  void dispose() {
    _followTimer?.cancel();
    super.dispose();
  }

  /// 点开即检查：只对「已收藏/读过」（书库里有行）的条目有效，
  /// 5 分钟内不重复打（节流在 FollowTracker 里）。
  Future<void> _checkFollow() async {
    if (!mounted) return;
    final id = widget.animeId;
    try {
      final result = await ref.read(followTrackerProvider).checkAnime(id);
      if (!mounted || result == null) return;
      // 批注由 detailFollowProvider 读库渲染；检查完让它重读
      ref.invalidate(detailFollowProvider('$id'));
      if (result.hasUpdate && result.delta > 0) {
        final title = _followToastTitle();
        ToastScope.of(context).show(
          '《$title》已更新 ${result.delta} 集',
          kind: ToastKind.success,
          detail: result.latestTitle == null
              ? null
              : '最新：${result.latestTitle}',
          groupKey: 'follow',
        );
      }
    } catch (e) {
      logError('[Detail] 追更检查失败 $id: $e');
    }
  }

  /// toast 文案用的标题：优先用详情里的中文名
  String _followToastTitle() {
    final details = ref
        .read(animeDetailControllerProvider(widget.animeId))
        .value
        ?.animeDetails;
    final name = details?.title;
    return (name != null && name.isNotEmpty) ? name : '#${widget.animeId}';
  }

  @override
  Widget build(BuildContext context) {
    final dataReadyAsync = ref.watch(dataReadyProvider);
    return dataReadyAsync.when(
      error: (e, st) => ArchiveLoadError(message: e.toString()),
      loading: () => NotReady(animeId: widget.animeId.toString()),
      data: (_) => buildScreen(),
    );
  }

  Widget buildScreen() {
    final detailAsync = ref.watch(
      animeDetailControllerProvider(widget.animeId),
    );
    return detailAsync.when(
      loading: () => NotReady(animeId: widget.animeId.toString()),
      error: (e, st) {
        logMessage('Error: ${e.toString()}');
        return NetErrorView(
          message: '动漫详情加载失败，请检查网络后重试',
          onRetry: () =>
              ref.invalidate(animeDetailControllerProvider(widget.animeId)),
          onBack: () => ref.read(appRouterProvider).maybePop(),
        );
      },
      data: (detailState) {
        if (detailState.animeDetails == null) {
          return NotReady(animeId: widget.animeId.toString());
        }
        return buildDetailScreen(detailState);
      },
    );
  }

  Widget buildDetailScreen(AnimeDetailState detailState) {
    final details = detailState.animeDetails!;
    final trailerVideos = detailState.trailerVideos;
    final characters = detailState.characters;

    return ArchivePage(
      title: details.displayTitle,
      code: 'ARCHIVE / WK-${widget.animeId.toString().padLeft(5, '0')}',
      leading: ArchiveIconButton(
        icon: Icons.arrow_back_rounded,
        label: '返回',
        onPressed: () => ref.read(appRouterProvider).maybePop(),
      ),
      actions: [
        ArchiveIconButton(
          icon: detailState.isFavorite ? Icons.favorite : Icons.favorite_border,
          label: detailState.isFavorite ? '取消收藏' : '收藏',
          filled: detailState.isFavorite,
          onPressed: () => ref
              .read(animeDetailControllerProvider(widget.animeId).notifier)
              .toggleFavorite(),
        ),
      ],
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: ArchiveGeometry.wideMaxWidth,
          ),
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: DetailBanner(
                  details: details,
                  bannerImage: detailState.bannerImage,
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  ArchiveGeometry.pagePadding,
                  0,
                  ArchiveGeometry.pagePadding,
                  64,
                ),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    _buildTitleBlock(details),
                    if (detailState.refreshFailed) ...[
                      const SizedBox(height: 10),
                      // SWR：刷新失败但旧数据可用 —— 只提示，不打断
                      Row(
                        children: [
                          Expanded(
                            child: ArchiveCode(
                              'STALE / 更新失败 · 显示 ${_staleLabel(detailState.fetchedAt)}',
                              color: ArchiveTone.of(context).warning,
                            ),
                          ),
                          ArchiveTextButton(
                            onPressed: detailState.refreshing
                                ? null
                                : () => ref
                                      .read(
                                        animeDetailControllerProvider(
                                          widget.animeId,
                                        ).notifier,
                                      )
                                      .refresh(),
                            child: const Text('重试'),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 26),
                    _buildPosterAndOverview(details),
                    const SizedBox(height: 36),
                    AnimeRelatedSection(
                      subjectId: widget.animeId,
                      characters: characters,
                      // 预告只给 TV 动画；没有预告时页签自动不出现
                      trailers: details.type == 'TV' ? trailerVideos : const [],
                      onTrailerTap: (video) {
                        final playContext = PlayContext(
                          animeId: widget.animeId,
                          title: details.title ?? '',
                          detailUrl: video.videoUrl,
                          roads: [],
                          preferredEpisode: 1,
                        );
                        context.router.push(
                          VideoPageRoute(
                            animeVideo: video.youtubeId ?? '',
                            playContext: playContext,
                            animeDetail: detailState.animeDetails,
                          ),
                        );
                      },
                      // 点击角色卡 → 底部弹出角色详情（懒加载 /v0/characters/{id}）
                      onCharacterTap: (character) => showArchiveCharacterSheet(
                        context,
                        character: character,
                      ),
                    ),
                  ]),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 档案条目头：大标题 + 一行等宽元信息 + 评分章
  Widget _buildTitleBlock(AnimeDetails details) {
    final tone = ArchiveTone.of(context);
    final meta = <String>[
      'WK-${widget.animeId.toString().padLeft(5, '0')}',
      if (details.year != null) '${details.year}',
      if (details.type != null && details.type!.isNotEmpty) details.type!,
      if (details.rank != null) 'RANK #${details.rank}',
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                details.displayTitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: ArchiveType.display.copyWith(color: tone.ink),
              ),
              const SizedBox(height: 7),
              ArchiveCode(meta.join('  ·  ')),
            ],
          ),
        ),
        if (details.score != null) ...[
          const SizedBox(width: 16),
          ArchiveCode('${details.score}', fontSize: 33),
        ],
      ],
    );
  }

  /// 左海报+元信息 / 右简介等档案段落；实际可用宽度不足 780 或高度过矮时纵向堆叠
  Widget _buildPosterAndOverview(AnimeDetails details) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // 用实际内容宽度而不是屏幕宽度：手机横屏屏幕够宽但扣掉内边距后并不够两栏
        final isWide =
            constraints.maxWidth >= 780 &&
            MediaQuery.sizeOf(context).height >= 480;
        return _buildPosterAndOverviewBody(details, isWide: isWide);
      },
    );
  }

  Widget _buildPosterAndOverviewBody(
    AnimeDetails details, {
    required bool isWide,
  }) {
    // 本地书库里是否有「上次看到哪」；没有就一切照旧
    final resume = ref.watch(animeResumeProvider(widget.animeId)).value;

    final genres = details.genres;
    final tagSection = genres == null || genres.isEmpty
        ? null
        : AnimeTagSection(
            genres: genres,
            displayTitle: details.displayTitle,
            onTagTap: (genre) {
              final container = ProviderScope.containerOf(
                context,
                listen: false,
              );
              container.read(currentNavIndexProvider.notifier).goTo(1);
              container.read(searchStateProvider.notifier).addTag(genre.name);
              context.router.pop();
            },
          );

    final posterAndMeta = _buildPosterColumn(
      details,
      isWide: isWide,
      stretch: false,
    );
    final overview = AnimeOverview(
      details: details,
      // 宽屏两栏：左海报 + 右简介/章节；标签区在两栏下方整宽铺开
      fillHeight: isWide,
      resume: resume,
      onResume: resume == null ? null : () => _resumePlay(resume, details),
      onEpisodeTap: resume == null
          ? null
          : (ep) => _playEpisode(resume, details, ep),
      onComicEpisodeTap: resume == null
          ? null
          : (resume, epId) async {
              await context.openComicReader(
                resume,
                epId: epId,
                animeDetail: details,
              );
              if (!mounted) return;
              // 回到详情页：刷新「上次看到哪」与目录里的当前话高亮
              ref.invalidate(animeResumeProvider(widget.animeId));
            },
      onNovelChapterTap: resume == null
          ? null
          : (chapter) => _openNovelChapter(resume, details, chapter),
      onWatchTap: () {
        switch (details.type) {
          case 'TV':
            _openSourceSheet(details);
            break;
          case '漫画':
            _openComicSourceSheet(details);
            break;
          case '小说':
            _openNovelSourceSheet(details);
            break;
          default:
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('不支持的播放类型：${details.type!}')),
            );
            break;
        }
      },
    );

    if (!isWide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(child: posterAndMeta),
          const SizedBox(height: 24),
          overview,
          if (tagSection != null) ...[const SizedBox(height: 28), tagSection],
        ],
      );
    }

    // 两栏自然高度、顶对齐（不强行等高）：IntrinsicHeight 对「Expanded +
    // 折行文本」询问内在尺寸时宽度与实际布局不一致，会持续溢出。
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 260, child: posterAndMeta),
            const SizedBox(width: 36),
            Expanded(child: overview),
          ],
        ),
        if (tagSection != null) ...[const SizedBox(height: 28), tagSection],
      ],
    );
  }

  Widget _buildPosterColumn(
    AnimeDetails details, {
    required bool isWide,
    bool stretch = false,
  }) {
    final posterWidth = isWide ? 260.0 : 200.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: stretch ? MainAxisSize.max : MainAxisSize.min,
      children: [
        SizedBox(
          width: posterWidth,
          child: DetailImage(
            details: details,
            width: posterWidth,
            heroTag: widget.heroTag,
          ),
        ),
        const SizedBox(height: 12),
        // 撑满栏高时把元信息推到底部，与右栏标签共底
        if (stretch) const Spacer() else const SizedBox(height: 16),
        SizedBox(
          width: isWide ? 260 : double.infinity,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ArchiveMetaLine(label: '中文名', value: details.displayTitle),
              if (details.episodes != null) ...[
                const SizedBox(height: 8),
                ArchiveMetaLine(
                  label: details.chapterCountLabel!,
                  value: '${details.chapterCount!}',
                ),
              ],
              if (details.members != null) ...[
                const SizedBox(height: 8),
                ArchiveMetaLine(
                  label: '收藏数',
                  value: _compactNumber(details.members!),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  static String _compactNumber(int value) =>
      value >= 10000 ? '${(value / 10000).toStringAsFixed(1)} 万' : '$value';

  /// 「显示的是哪天的存档」：MM-dd HH:mm
  static String _staleLabel(DateTime? fetchedAt) {
    if (fetchedAt == null) return '本地存档';
    final local = fetchedAt.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  /// 续看/续读：有存下来的上下文就直接进播放器/阅读器，否则退回选源
  Future<void> _resumePlay(LibraryResume resume, AnimeDetails details) async {
    // 小说（uid 前缀 novel:）进 NovelReader；漫画进 ComicReader
    if (resume.isNovel) {
      final sourceKey = resume.sourceKey;
      final bookId = resume.remoteId;
      final chapterId = resume.lastUnitId;
      if (sourceKey == null || bookId == null || chapterId == null) return;
      await context.router.push(
        NovelReaderRoute(
          sourceKey: sourceKey,
          bookId: bookId,
          chapterId: chapterId,
          title: resume.title,
          chapterTitle: resume.lastUnitTitle ?? '',
          animeDetail: details,
        ),
      );
      if (!mounted) return;
      ref.invalidate(animeResumeProvider(widget.animeId));
      return;
    }

    if (resume.isComic) {
      final sourceKey = resume.sourceKey;
      final comicId = resume.remoteId;
      final epId = resume.lastUnitId;
      if (sourceKey == null || comicId == null || epId == null) return;
      await context.router.push(
        ComicReaderRoute(
          sourceKey: sourceKey,
          comicId: comicId,
          epId: epId,
          title: resume.title,
          epTitle: resume.lastUnitTitle ?? '',
          animeDetail: details,
        ),
      );
      if (!mounted) return;
      ref.invalidate(animeResumeProvider(widget.animeId));
      return;
    }

    await _playEpisode(resume, details, resume.lastEpisode);
  }

  /// TV 话数直跳：有完整规则 / 线路时直接带所点集号进播放页；
  /// 上下文不完整（旧数据 / 规则被删）则退回选源面板并预填该集。
  Future<void> _playEpisode(
    LibraryResume resume,
    AnimeDetails details,
    int? episode,
  ) async {
    final rule = decodeRule(resume.ruleJson);
    final roads = decodeRoads(resume.roadsJson);
    if (rule == null || roads.isEmpty) {
      await _openSourceSheet(details, preferredEpisode: episode);
      return;
    }
    await context.router.push(
      VideoPageRoute(
        animeVideo: '',
        playContext: PlayContext(
          animeId: resume.bangumiId ?? widget.animeId,
          title: resume.title,
          detailUrl: resume.detailUrl ?? '',
          roads: roads,
          rule: rule,
          preferredEpisode: episode,
          preferredRoadIndex: resume.lastRoadIndex,
        ),
        animeDetail: details,
      ),
    );
    if (!mounted) return;
    ref.invalidate(animeResumeProvider(widget.animeId));
  }

  /// 小说章节直跳：novel source 目录里的章直接进阅读器
  Future<void> _openNovelChapter(
    LibraryResume resume,
    AnimeDetails details,
    NovelChapter chapter,
  ) async {
    if (resume.sourceKey == null || resume.remoteId == null) return;
    await context.router.push(
      NovelReaderRoute(
        sourceKey: resume.sourceKey!,
        bookId: resume.remoteId!,
        chapterId: chapter.chapterId,
        title: resume.title,
        chapterTitle: chapter.title,
        animeDetail: details,
      ),
    );
    if (!mounted) return;
    ref.invalidate(animeResumeProvider(widget.animeId));
  }

  Future<void> _openSourceSheet(
    AnimeDetails details, {
    int? preferredEpisode,
  }) async {
    final keyword = (details.title?.isNotEmpty ?? false)
        ? details.title!
        : (details.titleJapanese ?? '');
    if (keyword.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('缺少可用的搜索关键词')));
      return;
    }
    final playContext = await showSourceSheet(
      context,
      keyword: keyword,
      animeId: details.bangumiId,
      animeTitle: details.title ?? keyword,
      preferredEpisode: preferredEpisode,
    );

    if (playContext == null || !mounted) return;

    debugPrint('[Phase4] PlayContext => $playContext');
    context.router.push(
      VideoPageRoute(
        animeVideo: '',
        playContext: playContext,
        animeDetail: details,
      ),
    );
  }

  /// 打开选图源面板（书籍）
  Future<void> _openComicSourceSheet(AnimeDetails details) async {
    final keyword = (details.title?.isNotEmpty ?? false)
        ? details.title!
        : (details.titleJapanese ?? '');
    if (keyword.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('缺少可用的搜索关键词')));
      return;
    }
    final selection = await showComicSourceSheet(
      context,
      keywords: [keyword, ...?details.aliases],
      animeId: details.bangumiId,
      animeTitle: details.title ?? keyword,
    );
    if (selection == null || !mounted) return;
    await context.router.push(
      ComicReaderRoute(
        sourceKey: selection.sourceKey,
        comicId: selection.comicId,
        epId: selection.epId,
        title: selection.title,
        epTitle: selection.epTitle,
        animeDetail: details,
      ),
    );
    if (!mounted) return;
    // 重查 resume，更新目录信息
    ref.invalidate(animeResumeProvider(widget.animeId));
  }

  /// 打开选书面板（小说）
  Future<void> _openNovelSourceSheet(AnimeDetails details) async {
    final keyword = (details.title?.isNotEmpty ?? false)
        ? details.title!
        : (details.titleJapanese ?? '');
    if (keyword.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('缺少可用的搜索关键词')));
      return;
    }
    final selection = await showNovelSourceSheet(
      context,
      keyword: [keyword, ...?details.aliases],
      animeId: details.bangumiId,
      animeTitle: details.title ?? keyword,
    );
    if (selection == null || !mounted) return;
    await context.router.push(
      NovelReaderRoute(
        sourceKey: selection.sourceKey,
        bookId: selection.bookId,
        chapterId: selection.chapterId,
        title: selection.title,
        chapterTitle: selection.chapterTitle,
        animeDetail: details,
      ),
    );
    if (!mounted) return;
    ref.invalidate(animeResumeProvider(widget.animeId));
  }
}
