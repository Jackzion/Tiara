/// Bangumi JSON 通用解析辅助
/// 解析日期字符串（如 2023-09-29）
DateTime? parseDate(String? value) {
  if (value == null || value.isEmpty) {
    return null;
  }
  return DateTime.tryParse(value);
}

/// 解析整型（数字或字符串）
int? parseInt(dynamic value) {
  if (value == null) {
    return null;
  }
  return value is num ? value.toInt() : int.tryParse(value.toString());
}

/// 解析浮点（数字或字符串）
double? parseDouble(dynamic value) {
  if (value == null) {
    return null;
  }
  return value is num ? value.toDouble() : double.tryParse(value.toString());
}

/// 从日期字符串提取年份
int? parseYear(String? date) {
  if (date == null || date.length < 4) {
    return null;
  }
  return int.tryParse(date.substring(0, 4));
}

/// 汇总收藏统计（想看/在看/看过/搁置/抛弃）
int? parseCollectionTotal(Map<String, dynamic>? collection) {
  if (collection == null) {
    return null;
  }
  var total = 0;
  var hasValue = false;
  for (final value in collection.values) {
    if (value is num) {
      total += value.toInt();
      hasValue = true;
    }
  }
  return hasValue ? total : null;
}

/// 解析 Bangumi Next `SlimSubject.info`（列表接口没有结构化日期/话数）。
///
/// 动画示例：`12话 / 2026年10月3日 / 导演 / ...`
/// 书籍示例：`45话 / 2012-12-10 / 作者 / 出版社`
/// 返回日期统一为 `YYYY-MM-DD`，便于再交给 [parseDate]。
({String? date, int? episodes, int? vols}) parseNextSubjectInfo(String? info) {
  if (info == null || info.trim().isEmpty) {
    return (date: null, episodes: null, vols: null);
  }
  final firstSegment = info.split('/').first.trim();
  final episodeMatch = RegExp(r'^(?:全)?(\d+)\s*话$').firstMatch(firstSegment);
  final volMatch = RegExp(r'^(?:全)?(\d+)\s*卷$').firstMatch(firstSegment);

  String? date;
  // 按片段顺序找第一个日期，避免误取后面作者/备注里的日期
  for (final segment in info.split('/')) {
    final iso = RegExp(r'\d{4}-\d{2}-\d{2}').firstMatch(segment);
    if (iso != null) {
      date = iso.group(0);
      break;
    }
    final cn = RegExp(r'(\d{4})年(\d{1,2})月(\d{1,2})日').firstMatch(segment);
    if (cn != null) {
      final month = cn.group(2)!.padLeft(2, '0');
      final day = cn.group(3)!.padLeft(2, '0');
      date = '${cn.group(1)}-$month-$day';
      break;
    }
  }

  return (
    date: date,
    episodes: episodeMatch == null
        ? null
        : int.tryParse(episodeMatch.group(1)!),
    vols: volMatch == null ? null : int.tryParse(volMatch.group(1)!),
  );
}
