import 'dart:async';
import 'dart:io' show Platform;

import 'package:auto_route/auto_route.dart';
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
import 'package:movies/utils/system_proxy.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:movies/utils/utils.dart';

/// 视频播放页面
/// 使用 media_kit 播放预告片视频，支持播放控制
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

class _VideoPageState extends ConsumerState<VideoPage>
    with WidgetsBindingObserver {
  late Player player;
  late VideoController controller;

  /// 播放器代次：Android surface 被系统回收且无法自愈时重建 Player，
  /// 递增后作为 Video 的 key 让渲染子树干净重建
  int _playerGeneration = 0;

  /// 最近一次打开的媒体（surface 恢复后重开用）
  Media? _lastMedia;

  StreamSubscription<String>? _playerErrorSub;

  /// AndroidVideoController.wid：0 表示原生 surface 已被回收
  ValueNotifier<int?>? _widNotifier;
  Timer? _surfaceCheckTimer;
  bool _recoveringSurface = false;
  bool _disposed = false;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;

  /// 全屏状态（App 自己控制，不走 media_kit 的 fullscreen 路由）
  /// media_kit 的 fullscreen 会 push 第二个 Video 共用同一个 controller，
  /// 且 Android 上旋转 + 沉浸式会让系统回收 surface（wid=0）导致黑屏
  bool _isFullscreen = false;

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

  /// 作品编号：优先播放上下文，其次详情；顶栏右上角跳详情用
  int? get _animeId {
    final playId = widget.playContext?.animeId;
    if (playId != null && playId > 0) return playId;
    return widget.animeDetail?.bangumiId;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lifecycleState =
        WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed;
    // 直接用 media_kit,Windows desktop 上最稳的视频方案
    // (pod_player 就是包了一层 media_kit,直接用更可控)
    _createPlayer();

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
      // 预告 / PV：youtube_explode 取流 → media_kit
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(_playTrailer());
      });
    }
  }

  /// 创建 Player + VideoController，并挂上错误监听与 Android surface 监听
  void _createPlayer() {
    final p = Player(
      configuration: const PlayerConfiguration(
        // 默认 32MB；流媒体 16MB 足够，省一大截 mpv 缓冲
        bufferSize: 16 << 20,
      ),
    );
    final c = VideoController(p);
    player = p;
    controller = c;

    _playerErrorSub?.cancel();
    // 接住播放错误,避免卡死 UI
    _playerErrorSub = p.stream.error.listen((String error) {
      debugPrint('Player error: $error');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('视频错误: $error')));
      }
    });

    unawaited(_bindAndroidSurface(c));
  }

  /// 监听 AndroidVideoController.wid：surface 被回收时会变成 0
  Future<void> _bindAndroidSurface(VideoController c) async {
    if (!Platform.isAndroid) return;
    try {
      final platform = await c.platform.future;
      if (_disposed || controller != c) return;
      // AndroidVideoController.wid 没有从 media_kit_video 公开导出，动态取
      final wid = (platform as dynamic).wid;
      if (wid is! ValueNotifier<int?>) return;
      _widNotifier?.removeListener(_onWidChanged);
      _widNotifier = wid;
      wid.addListener(_onWidChanged);
    } catch (e) {
      debugPrint('[Play] bind android surface listener failed: $e');
    }
  }

  void _detachAndroidSurface() {
    _widNotifier?.removeListener(_onWidChanged);
    _widNotifier = null;
    _surfaceCheckTimer?.cancel();
    _surfaceCheckTimer = null;
  }

  void _onWidChanged() {
    final wid = _widNotifier?.value;
    if (wid == null || wid != 0) {
      // surface 可用（或刚创建），取消待执行的兜底恢复
      _surfaceCheckTimer?.cancel();
      _surfaceCheckTimer = null;
      return;
    }
    debugPrint('[Play] Android surface 被回收 (wid=0)');
    _surfaceCheckTimer?.cancel();
    _surfaceCheckTimer = Timer(const Duration(milliseconds: 1500), () {
      if (_disposed || !mounted) return;
      if (_widNotifier?.value != 0) return;
      if (_lifecycleState != AppLifecycleState.resumed) return;
      unawaited(_recoverAndroidSurface());
    });
  }

  /// 原生 surface 被回收且没有随 onResume 恢复时，重建 Player 重新拿 surface
  Future<void> _recoverAndroidSurface() async {
    if (_recoveringSurface || _disposed) return;
    _recoveringSurface = true;
    debugPrint('[Play] Android surface 未恢复，重建播放器');
    final media = _lastMedia;
    final position = player.state.position;
    final wasPlaying = player.state.playing;
    final old = player;
    _detachAndroidSurface();
    try {
      await old.dispose();
    } catch (e) {
      debugPrint('[Play] dispose old player failed: $e');
    }
    if (_disposed || !mounted) {
      _recoveringSurface = false;
      return;
    }
    setState(() {
      _playerGeneration++;
      _createPlayer();
    });
    _recoveringSurface = false;
    if (media == null) return;
    try {
      // 等新 controller 完成原生注册后再开流
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (_disposed) return;
      await player.open(media, play: wasPlaying);
      if (position > const Duration(seconds: 1)) {
        await player.seek(position);
      }
    } catch (e) {
      debugPrint('[Play] 重建后重开媒体失败: $e');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    if (state == AppLifecycleState.resumed) {
      // 回前台：若 surface 仍是被回收状态，交给兜底恢复
      _onWidChanged();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _detachAndroidSurface();
    _playerErrorSub?.cancel();
    if (_isFullscreen) {
      _isFullscreen = false;
      unawaited(_restoreSystemUi());
    }
    // 离开播放页：作废在途取流，避免后台继续写状态
    // 注意：dispose 时 widget 已 deactivate，不能用 ref
    _webviewService?.cancel();
    player.dispose();
    super.dispose();
  }

  /// 预告片：YouTube videoId → 直链 → media_kit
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
      if (!mounted) return;

      // 直链签名绑出口 IP：mpv 与解析走同一系统代理
      final proxy = SystemProxy.resolveMpvHttpProxy();
      if (proxy != null) {
        try {
          final native = player.platform;
          if (native is NativePlayer) {
            await native.setProperty('http-proxy', proxy);
          }
        } catch (e) {
          debugPrint('[Play] set http-proxy failed: $e');
        }
      }

      final media = Media(
        source.url,
        httpHeaders: YoutubeStreamService.playbackHeaders,
      );
      _lastMedia = media;
      await player.open(media, play: true);
      if (!mounted) return;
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
    final play = widget.playContext;
    final online = play?.rule != null;
    final scaffold = Scaffold(
      backgroundColor: _isFullscreen ? Colors.black : null,
      appBar: _isFullscreen ? null : _buildAppBar(play),
      body: _isFullscreen
          ? (online ? _buildPlayer(play!) : _buildTrailerBody())
          : (online ? _buildOnlineBody(play!) : _buildTrailerBody()),
    );
    if (!_isFullscreen) return scaffold;
    // 全屏时系统返回键先退出全屏
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_toggleFullscreen());
      },
      child: scaffold,
    );
  }

  PreferredSizeWidget _buildAppBar(PlayContext? play) {
    return AppBar(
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
    );
  }

  /// 进入/退出全屏：只切 App 自己的全屏状态 + 系统栏/方向，
  /// 不 push 新路由、不创建第二个 Video
  Future<void> _toggleFullscreen() async {
    if (isDesktop()) return;
    final entering = !_isFullscreen;
    setState(() => _isFullscreen = entering);
    debugPrint('[Play] fullscreen => $entering');
    if (entering) {
      await Future.wait([
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
        SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]),
      ]);
    } else {
      await _restoreSystemUi();
    }
  }

  Future<void> _restoreSystemUi() async {
    await Future.wait([
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge),
      SystemChrome.setPreferredOrientations(const []),
    ]);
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
          if (wide) {
            // 宽屏（桌面 / 平板横屏）：左播放器 + 右侧线路分集栏
            return Row(
              children: [
                Expanded(child: _buildPlayer(play)),
                SizedBox(width: 260, child: _buildEpisodePanel(play)),
              ],
            );
          }
          final landscape = constraints.maxWidth > constraints.maxHeight;
          if (landscape) {
            // 手机横屏：播放器占满，选集收进底部弹层
            return Stack(
              children: [
                Positioned.fill(child: _buildPlayer(play)),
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
                ),
              ],
            );
          }
          // 手机竖屏：上方 16:9 播放器 + 下方分集面板
          final playerHeight = (constraints.maxWidth * 9 / 16).clamp(
            180.0,
            constraints.maxHeight * 0.55,
          );
          return Column(
            children: [
              SizedBox(
                height: playerHeight,
                width: double.infinity,
                child: _buildPlayer(play),
              ),
              Expanded(child: _buildEpisodePanel(play)),
            ],
          );
        },
      ),
    );
  }

  /// 视频渲染区：统一包一层 MaterialVideoControlsTheme，
  /// 移动端把全屏按钮换成 App 自己的实现
  Widget _buildVideo() {
    return MaterialVideoControlsTheme(
      normal: MaterialVideoControlsThemeData(
        bottomButtonBar: [
          const MaterialPositionIndicator(),
          const Spacer(),
          if (isDesktop())
            const MaterialFullscreenButton()
          else
            MaterialCustomButton(
              icon: Icon(
                _isFullscreen
                    ? Icons.fullscreen_exit_rounded
                    : Icons.fullscreen_rounded,
              ),
              onPressed: () => unawaited(_toggleFullscreen()),
            ),
        ],
      ),
      fullscreen: kDefaultMaterialVideoControlsThemeDataFullscreen,
      child: Video(
        key: ValueKey('video-${widget.animeVideo}-$_playerGeneration'),
        controller: controller,
        fit: BoxFit.contain,
        controls: (VideoState state) {
          return MaterialVideoControls(state);
        },
      ),
    );
  }

  Widget _buildPlayer(PlayContext play) {
    return Stack(
      children: [
        Positioned.fill(
          // 视频渲染区:Video widget + VideoController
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

  /// 解析并播放当前 (_roadIndex, _episodeIndex) -> sourceurl -> media_kit 开流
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
    // 停掉上一个媒体
    await player.stop();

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

      // 判断组件是否已销毁
      if (!mounted) return;

      // 组装请求头（规则 UA / Referer）
      final headers = _buildHttpHeaders(play);

      // media_kit 开流
      final media = Media(source.url, httpHeaders: headers);
      _lastMedia = media;
      await player.open(media, play: true);
      if (!mounted) return;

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
