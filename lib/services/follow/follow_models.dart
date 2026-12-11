/// 追更：来源类型。
enum FollowKind { anime, comic, novel }

/// 源里的一个阅读单元（番=一集，漫画=一话，小说=一章）。
class FollowUnit {
  const FollowUnit({required this.id, required this.title});

  final String id;
  final String title;
}

/// 一次追更检查的结果。
class FollowCheckResult {
  const FollowCheckResult({
    required this.hasUpdate,
    required this.delta,
    required this.isBaseline,
    required this.unitCount,
    this.previousCount,
    this.latestTitle,
  });

  /// 本次是否发现更新（首次检查只建基线，永远 false）
  final bool hasUpdate;

  /// 新增了多少话/集（拿不到精确值时为 1）
  final int delta;

  /// 是否是「首次建立基线」
  final bool isBaseline;

  /// 源里当前总数
  final int unitCount;

  /// 上一次记录的总数（算增量用，可能为 null）
  final int? previousCount;

  /// 源里最新一话/章的名字
  final String? latestTitle;
}
