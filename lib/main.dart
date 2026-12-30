import 'dart:async';
import 'dart:io';

import 'package:colorize_lumberdash/colorize_lumberdash.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lumberdash/lumberdash.dart';
import 'package:movies/data/api/bangumi_endpoint.dart';
import 'package:movies/providers.dart';
import 'package:movies/services/comic_source/comic_rule_catalog.dart';
import 'package:movies/services/follow/follow_providers.dart';
import 'package:movies/services/gallery/gallery_providers.dart';
import 'package:movies/state/bangumi_endpoint_controller.dart';
import 'package:movies/state/genre_view_mode.dart';
import 'package:movies/state/rule_subscription.dart';
import 'package:movies/state/theme_mode.dart';
import 'package:movies/ui/search/global_search_scope.dart';
import 'package:movies/ui/theme/theme.dart';
import 'package:movies/ui/widgets/archive/archive_window_bar.dart';
import 'package:movies/ui/widgets/toast/toast_scope.dart';
import 'package:movies/utils/network_log_writer.dart';
import 'package:movies/utils/system_proxy.dart';
import 'package:movies/utils/utils.dart';
import 'package:movies/utils/webview_probe.dart';
import 'package:movies/utils/window_prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

void main() async {
  // pod_player 在 Windows/Linux/macOS 底层用 media_kit,
  // 必须显式初始化，否则视频播放会直接报 "Error while playing video"
  WidgetsFlutterBinding.ensureInitialized();

  // 图像解码缓存封顶：默认 100 MiB / 1000 张，对 1900px 的 AniList 横幅太宽松
  final imageCache = PaintingBinding.instance.imageCache;
  imageCache.maximumSize = 300;
  imageCache.maximumSizeBytes = 64 << 20;

  // debug 下每 30s 打一次内存概况，方便对比优化前后（release 不执行）
  if (kDebugMode) {
    Timer.periodic(const Duration(seconds: 120), (_) {
      final cache = PaintingBinding.instance.imageCache;
      debugPrint(
        '[mem] rss=${ProcessInfo.currentRss ~/ (1 << 20)}MB '
        'imageCache=${cache.currentSizeBytes ~/ (1 << 20)}MB '
        'cached=${cache.currentSize} live=${cache.liveImageCount}',
      );
    });
  }

  // 移动端：Android 15+ 强制 edge-to-edge，显式开启并让系统栏透明，
  // 页面自己用 MediaQuery.padding 让出状态栏 / 手势条。
  if (!isDesktop()) {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
      ),
    );
  }

  // 预读 prefs：窗口尺寸 / 主题模式 / 类型页展示模式等首帧前就要用到
  final sharedPrefs = await SharedPreferences.getInstance();

  // 桌面端专属：window_manager / desktop_window 只有 Windows/Linux/macOS
  // 原生实现，Android 上调用会抛 MissingPluginException 卡死启动流程。
  if (isDesktop()) {
    // set window options before show
    await windowManager.ensureInitialized();
    // 恢复上次退出时保存的窗口尺寸，没有记录则用默认 700×600
    final windowSize = loadWindowSize(sharedPrefs) ?? defaultWindowSize;
    final windowOptions = WindowOptions(
      // hide title bar
      titleBarStyle: TitleBarStyle.hidden,
      size: windowSize,
      minimumSize: minWindowSize,
    );
    // 拦截系统关闭（Alt+F4 / 任务栏关闭），交给 WindowListener 先落盘尺寸再退出
    await windowManager.setPreventClose(true);
    await windowManager.waitUntilReadyToShow(windowOptions, () async {
      await windowManager.show();
      await windowManager.focus();
    });
  }

  // 全局应用系统代理（API 请求与图片加载都走代理）
  applySystemProxy();

  // 初始化 lumberdash 日志工具
  putLumberdashToWork(withClients: [ColorizeLumberdash()]);

  // 每次启动清空上一次的 Dio 日志文件（仅 debug 落盘）
  if (kDebugMode) {
    await NetworkLogWriter.instance.clearOnStartup();
  }

  // 启动 APP 前检测 webView2 是否可用（仅 Windows 桌面有 WebView2）
  if (Platform.isWindows) {
    final ok = await probeHeadlessWebview();
    debugPrint('WebView2 available: $ok');
  }

  // 主题模式 / 类型页展示模式：预先读一次 prefs 作为初始值，避免首帧闪一下默认值
  final seedThemeMode = parseThemeMode(
    sharedPrefs.getString(themeModePrefsKey),
  );
  final seedGenreViewMode = parseAnimeViewMode(
    sharedPrefs.getString(genreViewModePrefsKey),
  );
  // 规则订阅状态：只读本地缓存，不在这里扫描仓库
  final seedRuleSubscription = parseRuleSubscriptionState(
    sharedPrefs.getString(ruleSubscriptionPrefsKey),
  );
  // Bangumi 端点：默认官方直连；用户选过镜像则沿用上次选择（含地址快照）
  final seedBangumiEndpoint = BangumiEndpointSelection.decode(
    sharedPrefs.getString(bangumiEndpointPrefsKey),
  );

  runApp(
    ProviderScope(
      overrides: [
        themeModeSeedProvider.overrideWithValue(seedThemeMode),
        genreViewModeSeedProvider.overrideWithValue(seedGenreViewMode),
        ruleSubscriptionSeedProvider.overrideWithValue(seedRuleSubscription),
        bangumiEndpointSeedProvider.overrideWithValue(seedBangumiEndpoint),
      ],
      child: const MainApp(),
    ),
  );
}

class MainApp extends ConsumerStatefulWidget {
  const MainApp({super.key});

  @override
  ConsumerState<MainApp> createState() => _MainAppState();
}

class _MainAppState extends ConsumerState<MainApp> with WindowListener {
  /// 退出流程防重入
  bool _exiting = false;

  /// 窗口尺寸写入队列：串行化多次 resize / 退出写入，避免旧值覆盖新值
  Future<void> _windowSizeTask = Future<void>.value();

  @override
  void initState() {
    super.initState();
    if (isDesktop()) {
      windowManager.addListener(this);
    }
    // 提前注入图库索引：阅读器保存图片时就能写索引行，
    // 不必等用户先打开过图库页
    ref.read(galleryStoreProvider);
    // 追更轮询：每 12 分钟检查一部（6 小时 30 个请求预算）
    ref.read(followSchedulerProvider).start();
    // 首帧定格后异步同步漫画图源规则，**只做一次**。
    // 放在 initState 而不是 build：build 会因路由/主题变化重跑，每次都会把
    // 33 个规则文件 stat 一遍，必要时还会重复下载。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(RuleCatalogService().syncOnStartup());
    });
  }

  @override
  void dispose() {
    if (isDesktop()) {
      windowManager.removeListener(this);
    }
    super.dispose();
  }

  /// 拖拽缩放结束时持久化窗口尺寸（最大化 / 全屏 / 最小化时不覆盖常规尺寸）
  @override
  void onWindowResized() {
    unawaited(_persistWindowSize());
  }

  /// 系统关闭（Alt+F4 / 任务栏关闭）被 setPreventClose 拦截：
  /// 先落盘窗口尺寸，再真正销毁窗口退出
  @override
  void onWindowClose() {
    unawaited(_quitApp());
  }

  Future<void> _persistWindowSize() {
    if (!isDesktop()) return Future<void>.value();
    _windowSizeTask = _windowSizeTask.then((_) => _writeWindowSize());
    return _windowSizeTask;
  }

  Future<void> _writeWindowSize() async {
    try {
      if (await windowManager.isMinimized() ||
          await windowManager.isMaximized() ||
          await windowManager.isFullScreen()) {
        return;
      }
      final size = await windowManager.getSize();
      final prefs = await SharedPreferences.getInstance();
      await saveWindowSize(prefs, size);
    } catch (_) {
      // 窗口状态读取 / 持久化失败不影响正常使用与退出
    }
  }

  Future<void> _quitApp() async {
    if (_exiting) return;
    _exiting = true;
    try {
      await _persistWindowSize();
      await windowManager.setPreventClose(false);
      await windowManager.destroy();
    } catch (_) {
      // 极端情况下兜底：直接关闭，避免窗口关不掉
      _exiting = false;
      await windowManager.setPreventClose(false);
      await windowManager.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(appRouterProvider);

    return MaterialApp.router(
      routerConfig: router.config(),
      title: 'Tiara',
      debugShowCheckedModeBanner: false,
      theme: createTheme(),
      darkTheme: createTheme(brightness: Brightness.dark),
      themeMode: ref.watch(themeModeProvider),
      // 全局搜索：包在路由子树外，Idle 吃可打印键 / Ctrl+K 唤起 Overlay
      // 全局消息：右下角 toast，同样在路由子树外（不参与返回栈）
      builder: (context, child) {
        final content = child ?? const SizedBox.shrink();
        final dark = Theme.of(context).brightness == Brightness.dark;
        // 状态栏图标明暗跟随主题（浅色纸底用深色图标，深色底用浅色图标）
        final overlayStyle = SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
          statusBarBrightness: dark ? Brightness.dark : Brightness.light,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarDividerColor: Colors.transparent,
          systemNavigationBarIconBrightness: dark
              ? Brightness.light
              : Brightness.dark,
          systemNavigationBarContrastEnforced: false,
        );
        // 自定义窗口栏只在桌面端显示；Android 用系统状态栏，不需要假标题栏
        final body = isDesktop()
            ? Scaffold(
                backgroundColor: ArchiveTone.of(context).pageEnd,
                body: Column(
                  children: [
                    // 自定义窗口栏
                    const ArchiveWindowBar(),
                    Expanded(child: content),
                  ],
                ),
              )
            : content;
        // 系统字号缩放封顶：档案风排版字号偏小，超大字号会把固定高度的行挤爆
        return MediaQuery.withClampedTextScaling(
          minScaleFactor: 0.85,
          maxScaleFactor: 1.3,
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: overlayStyle,
            child: GlobalSearchScope(child: ToastScope(child: body)),
          ),
        );
      },
    );
  }
}
