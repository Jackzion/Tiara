import 'dart:io';

import 'package:lumberdash/lumberdash.dart';
import 'package:movies/data/api/anilist_api_service.dart';
import 'package:movies/data/api/bangumi_api_service.dart';
import 'package:movies/data/api/bangumi_next_api_service.dart';
import 'package:movies/data/api/wenku8_api_service.dart';
import 'package:movies/data/database/drift/anime_database.dart';
import 'package:movies/data/database/drift/dao_providers.dart';
import 'package:movies/data/database/models/library_models.dart';
import 'package:movies/data/models/comic_source.dart';
import 'package:movies/data/repositories/anime_cache_repository.dart';
import 'package:movies/data/repositories/anime_repository.dart';
import 'package:movies/data/repositories/comic_repository.dart';
import 'package:movies/data/repositories/favorite_repository.dart';
import 'package:movies/data/repositories/library_repository.dart';
import 'package:movies/data/repositories/novel_repository.dart';
import 'package:movies/data/repositories/rules_repository.dart';
import 'package:movies/data/repositories/wenku8_repository.dart';
import 'package:movies/network/rule_engine.dart';
import 'package:movies/router/app_routes.dart';
import 'package:movies/services/comic_source/comic_rule_catalog.dart';
import 'package:movies/services/commic/commic_image_loader.dart';
import 'package:movies/services/js/comic_source_parser.dart';
import 'package:movies/services/js/host_convert.dart';
import 'package:movies/services/js/host_html.dart';
import 'package:movies/services/js/host_network.dart';
import 'package:movies/services/js/js_engine_service.dart';
import 'package:movies/services/novel/novel_text_loader.dart';
import 'package:movies/services/video_source/webview_video_source_service.dart';
import 'package:movies/state/bangumi_endpoint_controller.dart';
import 'package:movies/utils/prefs.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';
part 'providers.g.dart';

/// 路由提供者
@Riverpod(keepAlive: true)
AppRouter appRouter(Ref ref) => AppRouter();

/// Bangumi API 服务提供者
/// 提供 BangumiApiService 实例（主数据源）
/// watch 端点选择：设置里切换镜像后重建 service，候选链随之更新
@Riverpod(keepAlive: true)
BangumiApiService bangumiApiService(Ref ref) {
  final endpoint = ref.watch(bangumiEndpointProvider);
  return BangumiApiService(hosts: endpoint.v0Hosts);
}

/// Bangumi Next API 服务提供者
/// 提供 BangumiNextApiService 实例（条目短评等 v0 缺失的社区数据）
/// watch 端点选择：设置里切换镜像后重建 service，候选链随之更新
@Riverpod(keepAlive: true)
BangumiNextApiService bangumiNextApiService(Ref ref) {
  final endpoint = ref.watch(bangumiEndpointProvider);
  return BangumiNextApiService(hosts: endpoint.nextHosts);
}

/// AniList API 服务提供者
/// 提供 AniListApiService 实例（补充横幅与 PV）
@Riverpod(keepAlive: true)
AniListApiService anilistApiService(Ref ref) => AniListApiService();

/// SharedPreferences 提供者
/// 异步加载本地存储实例
@Riverpod(keepAlive: true)
Future<SharedPreferences> sharedPrefs(Ref ref) =>
    SharedPreferences.getInstance();

/// Prefs 提供者
/// 封装 SharedPreferences，提供类型安全的存储方法
@Riverpod(keepAlive: true)
Future<Prefs> prefs(Ref ref) async {
  final sharedPrefs = await ref.read(sharedPrefsProvider.future);
  return Prefs(sharedPrefs);
}

/// Drift 数据库（唯一持有连接的地方；三个 DAO 都从这里取实例）
@Riverpod(keepAlive: true)
AnimeDatabase animeDatabase(Ref ref) {
  final database = AnimeDatabase();
  ref.onDispose(database.close);
  return database;
}

/// 动漫数据仓库提供者（取数 + 解析，无缓存）
/// watch 服务提供者：端点切换后仓库随之重建，避免持有旧 baseUrl 的 service
@Riverpod(keepAlive: true)
AnimeRepository animeRepository(Ref ref) => AnimeRepository(
  bangumiApiService: ref.watch(bangumiApiServiceProvider),
  aniListApiService: ref.read(anilistApiServiceProvider),
  cache: ref.watch(animeCacheRepositoryProvider),
);

/// 收藏仓库提供者（收藏 CRUD + 内存缓存）
@Riverpod(keepAlive: true)
FavoriteRepository favoriteRepository(Ref ref) =>
    FavoriteRepository(dao: ref.read(libraryEntryDaoProvider));

/// 书库仓库（收藏 + 续看指针；与 FavoriteRepository 共用同一张 library_entry）
@Riverpod(keepAlive: true)
LibraryRepository libraryRepository(Ref ref) =>
    LibraryRepository(dao: ref.read(libraryEntryDaoProvider));

/// 详情快照缓存（SWR 的本地一侧）
/// watch 服务提供者：端点切换后缓存仓库随之重建
@Riverpod(keepAlive: true)
AnimeCacheRepository animeCacheRepository(Ref ref) => AnimeCacheRepository(
  dao: ref.read(subjectCacheDaoProvider),
  bangumiApiService: ref.watch(bangumiApiServiceProvider),
  aniListApiService: ref.read(anilistApiServiceProvider),
  prefs: ref.read(prefsProvider.future),
);

/// 「继续观看」列表：有进度指针的条目，按最近播放排序
@riverpod
Future<List<LibraryResume>> recentPlays(Ref ref) =>
    ref.watch(libraryRepositoryProvider).recentPlays();

/// 详情页用：按 bangumiId 查续看信息（没有则为 null）
@riverpod
Future<LibraryResume?> animeResume(Ref ref, int bangumiId) =>
    ref.watch(libraryRepositoryProvider).findAnime(bangumiId);

/// 数据层就绪门：各仓库 setup（标签/收藏/补充缓存预热）完成后 UI 才渲染
/// 替代原 AnimeViewModel.setup() 的启动编排
@Riverpod(keepAlive: true)
Future<void> dataReady(Ref ref) async {
  await ref.read(animeRepositoryProvider).setup();
  await ref.read(favoriteRepositoryProvider).setup();
  // 每天一次的缓存滚动清理（失败不影响启动）
  await ref.read(animeCacheRepositoryProvider).cleanupIfNeeded();
}

/// 无头 WebView 取流服务（应用级单例）
/// keepAlive: 整个 App 生命周期内复用同一个 HeadlessWebview
@Riverpod(keepAlive: true)
WebviewVideoSourceService webviewVideoSourceService(Ref ref) {
  final service = WebviewVideoSourceService();
  // provider 被销毁时（极少见，keepAlive 一般活到 App 退出）顺带销毁 WebView
  ref.onDispose(() {
    // fire-and-forget：dispose 是异步的，不阻塞销毁流程
    service.dispose();
  });
  return service;
}

/// 规则仓库：应用内单例
/// 提供 RulesRepository 实例（负责规则数据的读写）
@Riverpod(keepAlive: true)
Future<RulesRepository> rulesRepository(Ref ref) async {
  final prefs = await ref.read(prefsProvider.future);
  return RulesRepository(prefs);
}

/// 规则引擎（无状态；Dio 复用）
@Riverpod(keepAlive: true)
RuleEngine ruleEngine(Ref ref) => RuleEngine();

@Riverpod(keepAlive: true)
HostNetwork hostNetwork(Ref ref) => HostNetwork();

@Riverpod(keepAlive: true)
HostConvert hostConvert(Ref ref) => HostConvert();

@Riverpod(keepAlive: true)
HostHtml hostHtml(Ref ref) => HostHtml();

@Riverpod(keepAlive: true)
JsEngineService jsEngineService(Ref ref) => JsEngineService(
  hostNetwork: ref.read(hostNetworkProvider),
  hostConvert: ref.read(hostConvertProvider),
  hostHtml: ref.read(hostHtmlProvider),
);

@Riverpod(keepAlive: true)
Future<ComicRepository> comicRepository(Ref ref) async {
  final engine = ref.read(jsEngineServiceProvider);
  await engine.ensureInit();
  final dir = await RuleCatalogService().ruleDir();
  final sources = <String, ComicSource>{};

  /// 遍历已经下载的所有规则 .js 文件
  await for (final entity in dir.list()) {
    if (entity is! File || !entity.path.endsWith('.js')) {
      continue;
    }
    try {
      // init ComicSource by js file
      final source = await ComicSourceParser(engine).createAndParse(
        await entity.readAsString(),
        entity.uri.pathSegments.last,
      );
      sources[source.key] = source;
    } catch (e) {
      // 单条失败不阻塞其它源
      logError('装载规则失败 ${entity.path}: $e');
    }
  }
  return ComicRepository(sources);
}

@Riverpod(keepAlive: true)
ComicImageLoader comicImageLoader(Ref ref) => ComicImageLoader();

/// wenku8 App XML API 客户端（魔改 appver + 社区中继，协议调研 §7.5）
@Riverpod(keepAlive: true)
Wenku8ApiService wenku8ApiService(Ref ref) => Wenku8ApiService();

/// 章节正文磁盘缓存（命中零网络）
@Riverpod(keepAlive: true)
NovelTextLoader novelTextLoader(Ref ref) => NovelTextLoader();

/// 小说仓库：wenku8 主源 + 内置 Demo 兜底（与 comicRepository 对称）
@Riverpod(keepAlive: true)
NovelRepository novelRepository(Ref ref) => NovelRepository({
  Wenku8Repository.sourceKey: Wenku8Repository(
    ref.read(wenku8ApiServiceProvider),
    ref.read(novelTextLoaderProvider),
  ).asSource(),
  DemoNovelSource.key: DemoNovelSource.create(),
});
