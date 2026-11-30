/// 制作人员（Bangumi `/v0/subjects/{id}/persons` 的 `RelatedPerson` 投影）。
///
/// 只保留详情页需要的字段：职位（relation）+ 人名（name）+ 可选头像。
class AnimeStaff {
  const AnimeStaff({
    required this.name,
    required this.relation,
    this.id,
    this.image,
  });

  final int? id;
  final String name;

  /// 在条目中的职位，如「导演」「系列构成」「原画」
  final String relation;

  /// 头像（medium 优先；可能为空）
  final String? image;

  factory AnimeStaff.fromBangumi(Map<String, dynamic> json) {
    final images = json['images'];
    String? image;
    if (images is Map) {
      image =
          images['medium'] as String? ??
          images['large'] as String? ??
          images['small'] as String?;
    }
    return AnimeStaff(
      id: json['id'] as int?,
      name: (json['name'] as String?) ?? '',
      relation: (json['relation'] as String?) ?? '其他',
      image: image,
    );
  }
}
