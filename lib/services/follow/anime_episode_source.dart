import 'package:lumberdash/lumberdash.dart';
import 'package:movies/data/api/bangumi_api_service.dart';
import 'package:movies/services/follow/follow_models.dart';

/// 番剧「已播分集」拉取：`GET /v0/episodes?subject_id=&type=0&limit=100`。
///
/// 只取 `airdate <= 今天` 的分集 —— `eps` / `total_episodes` 是**预定总集数**，
/// 一个季度里恒定不变，不能用它判断「又更了一集」。
class AnimeEpisodeSource {
  AnimeEpisodeSource(this.api);

  final BangumiApiService api;

  Future<List<FollowUnit>> airedEpisodes(int subjectId) async {
    try {
      final response = await api.getEpisodes(subjectId);
      if (response.statusCode != 200) {
        logError('[Follow] episodes ${response.statusCode} subject=$subjectId');
        return const [];
      }
      return parseAiredEpisodes(response.data);
    } catch (e) {
      logError('[Follow] episodes 失败 subject=$subjectId: $e');
      return const [];
    }
  }

  /// 解析分集响应：过滤掉未播（airdate 在今天之后），按 sort 升序。
  static List<FollowUnit> parseAiredEpisodes(Object? payload) {
    final raw = switch (payload) {
      Map<String, dynamic> map => map['data'],
      List<dynamic> list => list,
      _ => null,
    };
    if (raw is! List) return const [];

    final today = DateTime.now();
    final todayKey =
        '${today.year.toString().padLeft(4, '0')}-'
        '${today.month.toString().padLeft(2, '0')}-'
        '${today.day.toString().padLeft(2, '0')}';

    final aired = <({int sort, FollowUnit unit})>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final sort = item['sort'];
      final sortValue = sort is int ? sort : int.tryParse('$sort') ?? 0;
      final airdate = item['airdate'];
      final date = airdate is String ? airdate : '';
      // 没有日期的分集按「已播」处理（老番/剧场版常见）
      if (date.isNotEmpty && date.compareTo(todayKey) > 0) continue;
      final nameCn = item['name_cn'];
      final name = item['name'];
      final title = (nameCn is String && nameCn.trim().isNotEmpty)
          ? nameCn.trim()
          : (name is String && name.trim().isNotEmpty)
          ? name.trim()
          : '第 $sortValue 集';
      final id = item['id'];
      aired.add((
        sort: sortValue,
        unit: FollowUnit(
          id: id != null ? '$id' : 'ep-$sortValue',
          title: title,
        ),
      ));
    }
    aired.sort((a, b) => a.sort.compareTo(b.sort));
    return [for (final e in aired) e.unit];
  }
}
