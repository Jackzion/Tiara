import 'package:movies/data/models/anime.dart';

/// 放送周历里的一天。
class CalendarDay {
  const CalendarDay({
    required this.weekday,
    required this.date,
    required this.animes,
  });

  /// 1=周一 … 7=周日（Bangumi `/calendar` 的 weekday 同义）
  final int weekday;

  /// 本周对应的日期（左侧 `12/07` 用它）
  final DateTime date;

  /// 当天更新的条目，按在看人数降序
  final List<Anime> animes;

  /// `MON` / `TUE` …（档案编号风）
  String get code =>
      const ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'][weekday - 1];

  /// `周一` / `周二` …
  String get label =>
      '周${const ['一', '二', '三', '四', '五', '六', '日'][weekday - 1]}';

  /// `12/07`
  String get dateLabel =>
      '${date.month.toString().padLeft(2, '0')}/'
      '${date.day.toString().padLeft(2, '0')}';

  /// 是不是今天
  bool get isToday {
    final now = DateTime.now();
    return now.weekday == weekday;
  }
}
