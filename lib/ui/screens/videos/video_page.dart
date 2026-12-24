import 'dart:async';
import 'dart:math' as math;

import 'package:auto_route/auto_route.dart';
import 'package:better_player/better_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movies/data/models/anime_details.dart';
import 'package:movies/data/models/play_context.dart';
import 'package:movies/providers.dart';
import 'package:movies/services/video_source/video_source.dart';
import 'package:movies/services/video_source/webview_video_source_service.dart';
import 'package:movies/services/video_source/youtube_stream_service.dart';
import 'package:movies/ui/theme/theme.dart';
import 'package:movies/ui/widgets/archive/archive_work_link.dart';
import 'package:movies/utils/utils.dart';
import 'package:window_manager/window_manager.dart';

/// 使用 better_player 播放预告片 / 正片：
/// - Android: Media3 / ExoPlayer
/// - Windows / Linux: 内置 libmpv
/// - iOS / macOS: AVPlayer
@RoutePage(name: 'VideoPageRoute')
class VideoPage extends ConsumerStatefulWidget {
  /// 视频 ID 或播放地址 - youtube tiler
  final String animeVideo;

  /// 视频播放上下文
  final PlayContext? playContext;

  final AnimeDetails? animeDetail;

  const VideoPage(
    this.animeVideo,
    this.playContext,
    this.animeDetail, {
    super.key,
  });
  @override
  ConsumerState<VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends ConsumerState<VideoPage> {
  /// 播放器控制器。autoDispose 设为 false：由本页 dispose 时手动 forceDispose，
  late BetterPlayerController _controller;

  /// 播放器 widget 的稳定 key：竖屏/横屏布局切换时保持同一 State
  final GlobalKey _playerKey = GlobalKey();

  /// YouTube PV 取流（youtube_explode）
  final YoutubeStreamService _youtubeService = YoutubeStreamService();

  /// 缓存服务，dispose 里不要再碰 ref
  WebviewVideoSourceService? _webviewService;

  /// 当前线路下标（playroads 的 index）
  int _roadIndex = 0;

  /// 当前集下标（roads[_roadIndex].data 的 index，0-based）
  int _episodeIndex = 0;

  /// 正在解析 / 开播
  bool _resolving = false;

  /// 底部/侧栏错误提示（null = 无）
  String? _playError;

  /// 是否正片模式（有 playContext 且 rule 不为 null）
  bool get _isOnlinePlay => widget.playContext?.rule != null;

  /// 被其它页面盖住（如点顶栏作品档案）时主动暂停，回来再恢复，
  bool _pausedByCover = false;

  /// 横屏选集弹层打开中：弹层不是全屏页面，不应触发暂停
  bool _episodeSheetOpen = false;

  /// 作品编号：优先播放上下文，其次详情；顶栏右上角跳详情用
  int? get _animeId {
    final playId = widget.playContext?.animeId;
    if (playId != null && playId > 0) return playId;
    return widget.animeDetail?.bangumiId;
  }

  @override
  void initState() {
    super.initState();
    _controller = _createController();
    _controller.addEventsListener(_onPlayerEvent);
    _startPlayback();
  }

  BetterPlayerController _createController() {
    return BetterPlayerController(
      PlayerConfiguration(
        autoPlay: true,
        fit: BoxFit.contain,
        // 后台暂停 / 回前台恢复
        handleLifecycle: true,
        // 全屏按视频比例自适应（16:9 视频在超宽屏上不会拉伸）
        autoDetectFullscreenAspectRatio: true,
        // 全屏时按视频比例决定横竖屏：竖屏视频（<1）保持竖屏，其余转横屏
        autoDetectFullscreenDeviceOrientation: true,
        // 禁止 BetterPlayer widget 自己销毁 controller，统一由本页 dispose 负责
        autoDispose: false,
        // 全屏路由会盖住原 widget，默认行为会在不可见时暂停，
        // 这里交给 handleLifecycle 管生命周期，忽略可见性变化
        playerVisibilityChangedBehavior: (_) {},
        // 全屏路由走与我们相同的 App 主题（原实现用 package:material_ui 的 Scaffold，
        // 其 Theme/Material 祖先与 App 的 Flutter 3.47 Theme 不匹配，部分机型上会触发重建）
        routePageBuilder: (context, animation, secondaryAnimation, provider) {
          return Scaffold(
            backgroundColor: Colors.black,
            resizeToAvoidBottomInset: false,
            body: AnnotatedRegion<SystemUiOverlayStyle>(
              value: SystemUiOverlayStyle.light,
              child: SizedBox.expand(child: provider),
            ),
          );
        },
        controlsConfiguration: const PlayerControlsConfiguration(
          controlBarColor: Color(0x99000000),
          backgroundColor: Colors.black,
          textColor: Colors.white,
          iconsColor: Colors.white,
          loadingColor: Colors.white,
          progressBarPlayedColor: ArchivePalette.error,
          progressBarHandleColor: ArchivePalette.error,
          progressBarBufferedColor: Color(0x66FFFFFF),
          progressBarBackgroundColor: Color(0x3DFFFFFF),
          overflowMenuIconsColor: ArchivePalette.ink,
          overflowModalColor: ArchivePalette.surface,
          overflowModalTextColor: ArchivePalette.ink,
          enableProgressBar: true,
          enableProgressBarDrag: true,
          enableProgressText: true,
          enablePlayPause: true,
          enableReplay: true,
          enableSkips: true,
          enableMute: true,
          enableFullscreen: true,
          enableOverflowMenu: true,
          enablePlaybackSpeed: true,
          // 正片流没有字幕 / 多清晰度 / 音轨，Android 清单也没开画中画
          enableSubtitles: false,
          enableQualities: false,
          enableAudioTracks: false,
          enablePip: false,
          enableAirPlay: false,
          playbackSpeeds: [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0],
        ),
      ),
    );
  }

  void _startPlayback() {
    final play = widget.playContext;
    if (_isOnlinePlay) {
      final indices = play?.resolveStartIndices();
      if (indices != null) {
        _roadIndex = indices.$1;
        _episodeIndex = indices.$2;
      }
      // 首帧后再开播，避免 initState 里 setState
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _recordPlay();
        unawaited(_playEpisode());
      });
    } else {
      // 预告 / PV：youtube_explode 取流 → better_player
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(_playTrailer());
      });
    }
  }

  void _onPlayerEvent(PlayerEvent event) {
    switch (event.betterPlayerEventType) {
      case PlayerEventType.exception:
        final error = event.parameters?['exception'];
        debugPrint('[Play] exception => $error');
        if (mounted) {
          setState(() {
            _resolving = false;
            _playError = '视频播放失败：$error';
          });
        }
      case PlayerEventType.initialized:
        if (_resolving && mounted) {
          setState(() => _resolving = false);
        }
      case PlayerEventType.openFullscreen:
        // 桌面端 better_player 只推全屏路由，不会把原生窗口切全屏，这里补上
        if (isDesktop()) {
          unawaited(windowManager.setFullScreen(true));
        }
      case PlayerEventType.hideFullscreen:
        if (isDesktop()) {
          unawaited(windowManager.setFullScreen(false));
        } else {
          _restoreEdgeToEdgeAfterFullscreen();
        }
      default:
        break;
    }
  }

  /// better_player 退出全屏后会把系统栏切回 manual + 全部 overlay，
  /// 延迟一点（等它的路由 pop 完成）再恢复 App 的 edgeToEdge
  void _restoreEdgeToEdgeAfterFullscreen() {
    Future<void>.delayed(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    });
  }

  /// 路由被盖住 / 恢复时的暂停与续播。
  void _syncPausedByCover(bool covered) {
    if (!mounted || _controller.isDisposed) return;
    if (covered) {
      if (_controller.isFullScreen || _episodeSheetOpen) return;
      if (_pausedByCover || !_controller.isEngineReady) return;
      if (_controller.isPlaying() != true) return;
      _pausedByCover = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _controller.isDisposed || !_controller.isEngineReady) {
          return;
        }
        unawaited(
          _controller.pause().catchError((Object e) {
            debugPrint('[Play] pause on cover failed: $e');
          }),
        );
      });
    } else if (_pausedByCover) {
      _pausedByCover = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _controller.isDisposed || !_controller.isEngineReady) {
          return;
        }
        unawaited(
          _controller.play().catchError((Object e) {
            debugPrint('[Play] resume after cover failed: $e');
          }),
        );
      });
    }
  }

  @override
  void dispose() {
    // 离开播放页：作废在途取流，避免后台继续写状态
    // 注意：dispose 时 widget 已 deactivate，不能用 ref
    _webviewService?.cancel();
    _controller.removeEventsListener(_onPlayerEvent);
    // autoDispose=false，必须 forceDispose 才会真正释放 ExoPlayer / mpv
    _controller.dispose(forceDispose: true);
    super.dispose();
  }

  /// 预告片：YouTube videoId → 直链 → better_player
  Future<void> _playTrailer() async {
    final idOrUrl = widget.animeVideo.isNotEmpty
        ? widget.animeVideo
        : (widget.playContext?.detailUrl ?? '');
    if (idOrUrl.isEmpty) {
      setState(() => _playError = '缺少预告片视频 ID');
      return;
    }

    setState(() {
      _resolving = true;
      _playError = null;
    });

    try {
      final source = await _youtubeService.resolve(idOrUrl);
      debugPrint('[Play] trailer resolved => ${source.url}');
      if (!mounted || _controller.isDisposed) return;

      // 系统代理下直链出口 IP 是否一致需要实测；解析走 Dart HTTP（已走系统代理）
      await _controller.setupDataSource(
        PlayerDataSource(
          DataSourceType.network,
          source.url,
          headers: YoutubeStreamService.playbackHeaders,
        ),
      );
      if (!mounted || _controller.isDisposed) return;
      setState(() => _resolving = false);
    } catch (e) {
      debugPrint('[Play] trailer failed: $e');
      if (!mounted) return;
      setState(() {
        _resolving = false;
        _playError = '预告片解析失败：$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // 依赖 ModalRoute：被别的路由盖住 / 回到本页时会触发重建
    final route = ModalRoute.of(context);
    if (route != null) _syncPausedByCover(!route.isCurrent);

    final play = widget.playContext;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: ArchiveTone.of(context).surface,
        leading: BackButton(onPressed: () => context.router.maybePop()),
        centerTitle: false,
        title: Text(
          play?.title ?? 'Back',
          style: Theme.of(context).textTheme.headlineMedium,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (_animeId != null && _animeId! > 0)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(child: ArchiveWorkLink(animeId: _animeId)),
            ),
        ],
      ),
      body: play?.rule == null ? _buildTrailerBody() : _buildOnlineBody(play!),
    );
  }

  Widget _buildOnlineBody(PlayContext play) {
    final tone = ArchiveTone.of(context);
    return Container(
      color: tone.pageEnd,
      width: double.infinity,
      height: double.infinity,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 760;
          final landscape = constraints.maxWidth > constraints.maxHeight;

          // 用 min/max 而不是 clamp：极端尺寸（软键盘弹出 / 超矮窗口）下
          // clamp 的上下界会倒挂并抛 ArgumentError。
          final double maxPlayerHeight = constraints.maxHeight * 0.55;
          final double playerHeight = math.max(
            0.0,
            math.min(
              math.max(constraints.maxWidth * 9 / 16, 180.0),
              maxPlayerHeight,
            ),
          );

          // 三个尺寸分支都用同一个 Stack，且第 0 个子节点始终是播放器，
          // 只改 Positioned 的参数，保证旋转 / 全屏切换时 BetterPlayer 的
          // Element 槽位不变。否则布局分支一变，BetterPlayer 被 unmount 会
          // dispose controller，它的 dispose 里又会 pop 全屏路由并强制转回竖屏。
          Widget positionedPlayer() {
            if (wide) {
              return Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                right: 260,
                child: _buildPlayer(play),
              );
            }
            if (landscape) {
              return Positioned.fill(child: _buildPlayer(play));
            }
            return Positioned(
              left: 0,
              top: 0,
              right: 0,
              height: playerHeight,
              child: _buildPlayer(play),
            );
          }

          return Stack(
            children: [
              positionedPlayer(),
              if (wide)
                Positioned(
                  right: 0,
                  top: 0,
                  bottom: 0,
                  width: 260,
                  child: _buildEpisodePanel(play),
                )
              else if (landscape)
                Positioned(
                  right: 12,
                  bottom: 12,
                  child: SafeArea(
                    top: false,
                    left: false,
                    child: FilledButton.tonalIcon(
                      onPressed: () => _openEpisodeSheet(play),
                      icon: const Icon(Icons.playlist_play_rounded, size: 20),
                      label: Text(
                        '选集 · ${_episodeDisplayName(play, _roadIndex, _episodeIndex)}',
                      ),
                    ),
                  ),
                )
              else
                Positioned(
                  left: 0,
                  top: playerHeight,
                  right: 0,
                  bottom: 0,
                  child: _buildEpisodePanel(play),
                ),
            ],
          );
        },
      ),
    );
  }

  /// 视频渲染区：better_player 自带控制条（进度条 / 倍速 / 全屏）
  Widget _buildVideo() {
    return BetterPlayer(key: _playerKey, controller: _controller);
  }

  Widget _buildPlayer(PlayContext play) {
    return Stack(
      children: [
        Positioned.fill(
          // 视频渲染区
          child: _buildVideo(),
        ),
        if (_resolving)
          Positioned.fill(
            child: Container(
              color: Colors.black54,
              alignment: Alignment.center,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  addVerticalSpace(12),
                  Text(
                    '正在解析视频源…',
                    style: body2Regular.copyWith(color: Colors.white),
                  ),
                ],
              ),
            ),
          ),
        if (_playError != null && !_resolving)
          Positioned.fill(
            child: Container(
              color: Colors.black87,
              alignment: Alignment.center,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _playError!,
                      textAlign: TextAlign.center,
                      style: body2Regular.copyWith(color: Colors.white),
                    ),
                    addVerticalSpace(16),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        // 重试
                        ElevatedButton(
                          onPressed: _playEpisode,
                          child: const Text('重试'),
                        ),
                        // 换线路
                        OutlinedButton(
                          onPressed: () {
                            // 换下一条线路的第一集
                            if (play.roads.length <= 1) return;
                            final next = (_roadIndex + 1) % play.roads.length;
                            _changeEpisode(next, 0);
                          },
                          child: const Text('换线路'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// 手机横屏下的选集弹层
  Future<void> _openEpisodeSheet(PlayContext play) async {
    final tone = ArchiveTone.of(context);
    _episodeSheetOpen = true;
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: tone.surface,
        builder: (sheetContext) {
          final height = MediaQuery.sizeOf(sheetContext).height * 0.72;
          return StatefulBuilder(
            builder: (sheetContext, setSheetState) {
              return SafeArea(
                top: false,
                child: SizedBox(
                  height: height,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '线路与分集',
                                style: ArchiveType.section.copyWith(
                                  color: tone.ink,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: '关闭',
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () =>
                                  Navigator.of(sheetContext).maybePop(),
                            ),
                          ],
                        ),
                        Expanded(
                          child: _buildEpisodePanel(
                            play,
                            onChanged: () => setSheetState(() {}),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      );
    } finally {
      _episodeSheetOpen = false;
    }
  }

  Widget _buildEpisodePanel(PlayContext play, {VoidCallback? onChanged}) {
    final tone = ArchiveTone.of(context);
    return SafeArea(
      top: false,
      child: Container(
        color: tone.surface,
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('线路', style: body2Bold.copyWith(color: tone.ink)),
            addVerticalSpace(8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (var i = 0; i < play.roads.length; i++)
                  ChoiceChip(
                    label: Text(play.roads[i].name),
                    selected: i == _roadIndex,
                    onSelected: (_) {
                      _changeEpisode(i, 0);
                      onChanged?.call();
                    },
                  ),
              ],
            ),
            addVerticalSpace(12),
            Text('分集', style: body2Bold.copyWith(color: tone.ink)),
            addVerticalSpace(8),
            Expanded(
              child: GridView.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 120,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                  childAspectRatio: 1.6,
                ),
                itemCount: play.roads[_roadIndex].data.length,
                itemBuilder: (context, i) {
                  final selected = i == _episodeIndex;
                  return InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () {
                      _changeEpisode(_roadIndex, i);
                      onChanged?.call();
                    },
                    child: Container(
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(
                        color: selected ? tone.ink : tone.raised,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        _episodeDisplayName(play, _roadIndex, i),
                        style: body3Regular.copyWith(
                          color: selected ? tone.milk : tone.ink,
                        ),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  // 预告 trailer 视频渲染区
  Widget _buildTrailerBody() {
    return Container(
      color: ArchiveTone.of(context).pageEnd,
      width: double.infinity,
      height: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _buildVideo(),
          if (_resolving)
            ColoredBox(
              color: Colors.black54,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    addVerticalSpace(12),
                    Text(
                      '正在解析预告片…',
                      style: body2Regular.copyWith(color: Colors.white),
                    ),
                  ],
                ),
              ),
            ),
          if (_playError != null && !_resolving)
            ColoredBox(
              color: Colors.black87,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _playError!,
                        style: body2Regular.copyWith(color: Colors.white),
                        textAlign: TextAlign.center,
                      ),
                      addVerticalSpace(16),
                      FilledButton(
                        onPressed: () => unawaited(_playTrailer()),
                        child: const Text('重试'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 解析并播放当前 (_roadIndex, _episodeIndex) -> sourceurl -> better_player 开流
  Future<void> _playEpisode() async {
    // 验证 playContext 是否存在
    if (widget.playContext == null) return;
    final play = widget.playContext!;

    // 验证 playContext 数据是否齐全
    if (play.roads.isEmpty ||
        _roadIndex >= play.roads.length ||
        play.roads[_roadIndex].data.isEmpty ||
        _episodeIndex >= play.roads[_roadIndex].data.length) {
      setState(() => _playError = '集数解析失败');
      return;
    }

    final service = ref.read(webviewVideoSourceServiceProvider);
    _webviewService = service;

    // 作废上一次解析；
    service.cancel();
    // 停掉上一个媒体（还没 setup 过 dataSource 时 pause 会抛 StateError）
    if (_controller.isEngineReady) {
      try {
        await _controller.pause();
      } catch (e) {
        debugPrint('[Play] pause old media failed: $e');
      }
    }

    final pageUrl = play.episodePageUrl(_roadIndex, _episodeIndex);
    final episodeLabel = _episodeDisplayName(play, _roadIndex, _episodeIndex);

    debugPrint('[Play] 解析 $episodeLabel → $pageUrl');

    // 开始解析
    setState(() {
      _resolving = true;
      _playError = null;
    });

    try {
      // 无头 WebView 钓直链
      final source = await service.parseVideoSource(pageUrl);
      debugPrint('[Play] resolved => ${source.url} (${source.format})');

      // 判断组件是否已销毁（或控制器已被销毁，例如页面被弹出）
      if (!mounted || _controller.isDisposed) return;

      // 组装请求头（规则 UA / Referer）
      final headers = _buildHttpHeaders(play);

      // better_player 开流
      await _controller.setupDataSource(
        PlayerDataSource(
          DataSourceType.network,
          source.url,
          headers: headers,
          videoFormat: source.format == VideoSourceFormat.hls
              ? VideoFormat.hls
              : null,
        ),
      );
      if (!mounted || _controller.isDisposed) return;

      setState(() => _resolving = false);
    } on VideoSourceTimeoutException {
      debugPrint('[Play] 取流超时');
      if (!mounted) return;
      setState(() {
        _resolving = false;
        _playError = '视频解析超时，请重试或换线路';
      });
    } on VideoSourceCanceledException {
      // 换集/退出导致的主动取消：静默
      debugPrint('[Play] 取消（正常）');
      if (mounted) {
        setState(() => _resolving = false);
      }
    } catch (e) {
      debugPrint('[Play] 失败: $e');
      if (!mounted) return;
      setState(() {
        _resolving = false;
        _playError = '视频解析失败：$e';
      });
    }
  }

  /// 规则 → 播放请求头
  Map<String, String> _buildHttpHeaders(PlayContext play) {
    const fallbackUa =
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
        'AppleWebKit/537.36 (KHTML, like Gecko) '
        'Chrome/120.0.0.0 Safari/537.36';
    // 从规则中获取 UA / Referer
    final ua = play.rule?.userAgent.trim() ?? fallbackUa;
    final referer = play.rule?.referer.trim() ?? '';
    return {
      'user-agent': ua.isEmpty ? fallbackUa : ua,
      if (referer.isNotEmpty) 'referer': referer,
    };
  }

  /// 集显示名：优先 identifier，否则「第N集」
  String _episodeDisplayName(PlayContext play, int road, int ep) {
    final id = play.roads[road].identifier;
    if (ep < id.length && id[ep].isNotEmpty) return id[ep];
    return '第${ep + 1}集';
  }

  /// 用户点分集 / 换线路入口
  Future<void> _changeEpisode(int roadIndex, int episodeIndex) async {
    if (_roadIndex == roadIndex &&
        _episodeIndex == episodeIndex &&
        !_resolving) {
      return; // 点当前集 no-op
    }
    setState(() {
      _roadIndex = roadIndex;
      _episodeIndex = episodeIndex;
    });
    _recordPlay();
    await _playEpisode();
  }

  /// 记录「上次看到哪」：只写本地书库，失败不影响播放
  void _recordPlay() {
    final play = widget.playContext;
    if (play == null || play.rule == null || play.roads.isEmpty) return;
    unawaited(
      ref
          .read(libraryRepositoryProvider)
          .saveAnimePlay(
            play: play,
            roadIndex: _roadIndex,
            episodeIndex: _episodeIndex,
            posterUrl: widget.animeDetail?.image,
          )
          .catchError((Object error) {
            debugPrint('saveAnimePlay failed: $error');
          }),
    );
  }
}
