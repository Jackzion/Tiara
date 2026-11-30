import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movies/data/models/anime_staff.dart';
import 'package:movies/providers.dart';

/// 条目制作人员：打开「制作人员」页签时才请求，同一条目在当前会话内复用结果。
///
/// 制作人员列表可能很长（上百人），不进 subject_cache 快照，避免把列表卡
/// 的缓存撑大；详情页需要时按需拉一次即可。
final subjectStaffProvider = FutureProvider.family<List<AnimeStaff>, int>((
  ref,
  subjectId,
) async {
  final response = await ref
      .read(bangumiApiServiceProvider)
      .getSubjectPersons(subjectId);
  final data = response.data;
  if (data is! List) {
    throw Exception('加载制作人员失败（subjectId: $subjectId）');
  }

  final staff = <AnimeStaff>[];
  for (final item in data) {
    if (item is! Map) continue;
    try {
      staff.add(AnimeStaff.fromBangumi(Map<String, dynamic>.from(item)));
    } catch (_) {
      // 单条坏数据不影响整张名单
    }
  }
  return staff;
});
