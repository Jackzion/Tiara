import 'package:lumberdash/lumberdash.dart';
import 'package:movies/data/api/anilist_api_service.dart';
import 'package:movies/data/api/bangumi_api_service.dart';
import 'package:movies/data/models/anime.dart';
import 'package:movies/data/models/calendar_day.dart';
import 'package:movies/data/models/genre.dart';
import 'package:movies/data/parsing/search_result_parser.dart';
import 'package:movies/data/repositories/anime_cache_repository.dart';
import 'package:movies/state/genre_controller.dart';

/// 动漫数据仓库
/// 只负责「取数 + 解析」；缓存统一在 AnimeCacheRepository（DB）
class AnimeRepository {
  AnimeRepository({
    required this.bangumiApiService,
    required this.aniListApiService,
    required this.cache,
  });

  /// Bangumi API 服务
  final BangumiApiService bangumiApiService;

  /// AniList API 服务
  final AniListApiService aniListApiService;

  /// 详情快照缓存（SWR 的本地一侧）
  final AnimeCacheRepository cache;

  /// 动漫标签列表（分类页）
  List<Genre>? animeGenres;

  /// 初始化：标签
  Future<void> setup() async {
    await setupGenres();
  }

  /// 加载题材标签
  static const List<String> sourceTagNames = [
    '游戏改',
    '原创',
    '小说改',
    '动画改',
    '漫画改',
    '影视改',
  ];
  static const List<String> genreTagNames = [
    '科幻',
    '奇幻',
    '恋爱',
    '百合',
    '治愈',
    '悬疑',
    '推理',
    '机战',
    '校园',
    '音乐',
    '日常',
    '搞笑',
    '动作',
    '冒险',
    '魔法',
    '青春',
    '剧情',
    '恐怖',
    '历史',
    '运动',
    '美食',
    '萌',
    '后宫',
  ];
  static const List<String> regionTagNames = ['中国', '日本', '美国', '韩国', '台湾'];
  static const List<String> audienceTagNames = [
    '少年',
    '少女',
    '青年',
    'BL',
    '一般向',
    'GL',
    '名著',
    '儿童',
    '女性',
    'TL',
    '无cp',
  ];
  static const List<String> progressTagNames = ['已完结', '连载中', '停载'];
  Future<void> setupGenres() async {
    final tagNames = [
      ...genreTagNames,
      ...regionTagNames,
      ...audienceTagNames,
      ...progressTagNames,
      ...sourceTagNames,
    ];
    animeGenres = [
      for (var i = 0; i < tagNames.length; i++)
        Genre(malId: i + 1, name: tagNames[i]),
    ];
  }

  /// 一周里的一天（[weekday] 1=周一 … 7=周日）。
  ///
  /// [date] 是「本周」对应的日期，供周历左侧显示 `12/07`。
  /// [animes] 按在看人数降序（人气优先）。
  Future<List<CalendarDay>> getCalendarDays() async {
    try {
      final response = await bangumiApiService.getCalendar();
      if (response.statusCode != 200) {
        logError('Failed to load calendar: ${response.statusCode}');
        return const [];
      }
      final data = response.data;
      if (data is! List) return const [];

      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final monday = today.subtract(Duration(days: today.weekday - 1));

      final days = <CalendarDay>[];
      for (final raw in data) {
        if (raw is! Map) continue;
        final items = raw['items'];
        if (items is! List) continue;
        final weekday = _weekdayOf(raw, items);
        if (weekday == null || weekday < 1 || weekday > 7) continue;

        final rawItems =
            items.whereType<Map>().map((e) {
              return Map<String, dynamic>.from(e);
            }).toList()..sort(
              (a, b) => collectionDoing(b).compareTo(collectionDoing(a)),
            );

        days.add(
          CalendarDay(
            weekday: weekday,
            date: monday.add(Duration(days: weekday - 1)),
            animes: rawItems.map(Anime.fromBangumi).toList(),
          ),
        );
      }
      days.sort((a, b) => a.weekday.compareTo(b.weekday));
      return days;
    } catch (e) {
      logError('Error loading calendar: $e');
      return const [];
    }
  }

  /// `/calendar` 的 `weekday` 是对象 `{"en":"Mon","cn":"星期一","ja":"月耀日","id":1}`
  /// （不是数字）；个别镜像只给 `items[].air_weekday`，所以这里两级兜底。
  static int? _weekdayOf(Map<dynamic, dynamic> raw, List<dynamic> items) {
    final weekday = raw['weekday'];
    if (weekday is num) return weekday.toInt();
    if (weekday is Map) {
      final id = weekday['id'];
      if (id is num) return id.toInt();
    }
    for (final item in items) {
      if (item is! Map) continue;
      final airWeekday = item['air_weekday'];
      if (airWeekday is num) return airWeekday.toInt();
    }
    return null;
  }

  /// 搜索动漫
  Future<BangumiSearchResult?> searchAnimes(
    String query,
    int page,
    List<String>? tags, {
    SubjectTypeFilter typeFilter = SubjectTypeFilter.all,
  }) async {
    try {
      final response = await bangumiApiService.searchSubjects(
        keyword: query,
        limit: 10,
        tags: tags,
        offset: page * 10,
        typeFilter: typeFilter,
      );
      if (response.statusCode == 200) {
        return BangumiSearchResult(
          response.data['total'] as int,
          parseSearchResults(response.data),
        );
      }
      logError('Failed to search anime: ${response.statusCode}');
      return null;
    } catch (e) {
      logError('Error searching anime: $e');
      return null;
    }
  }

  /// 确保动漫的补充数据已加载（横幅 / 简介）
  /// 走 AnimeCacheRepository：命中 subject_cache 时零网络
}

/// 搜索条目结果
class BangumiSearchResult {
  final int total;
  final List<Anime> animeList;

  BangumiSearchResult(this.total, this.animeList);
}
