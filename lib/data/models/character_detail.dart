/// Bangumi 角色详情数据模型
/// 数据来源：`GET /v0/characters/{id}`（bgumi_v0.yaml Character schema）。
/// infobox 解析兼容 v0 的 `value` 与 next `/p1/characters/{id}` 的 `values`、
/// `{k, v}` 别名条目（参考 Kazumi character_full_item.dart 的防御式解析）。
library;

/// 角色资料行（infobox 一条：键 + 展平后的值）
class CharacterInfoField {
  /// 资料键（如「性别」「生日」「身高」）
  final String key;

  /// 资料值（多值已用 / 连接）
  final String value;

  const CharacterInfoField({required this.key, required this.value});
}

/// 角色详情
class CharacterDetail {
  const CharacterDetail({
    required this.id,
    required this.name,
    this.nameCn = '',
    this.image = '',
    this.summary = '',
    this.infobox = const [],
    this.gender,
    this.bloodTypeLabel,
    this.birthLabel,
  });

  /// 角色 ID（Bangumi character id）
  final int id;

  /// 角色名（日文原名）
  final String name;

  /// 中文名
  final String nameCn;

  /// 头像 URL（images.large → medium → small 依次回退）
  final String image;

  /// 角色简介
  final String summary;

  /// wiki 解析出的资料表
  final List<CharacterInfoField> infobox;

  /// 结构化字段（wiki 解析，可能为空）
  final String? gender;
  final String? bloodTypeLabel;
  final String? birthLabel;

  /// 组合资料表：infobox 优先，缺「性别/血型/生日」时用结构化字段补行
  List<CharacterInfoField> get profile {
    final rows = [...infobox];
    bool hasKey(String needle) =>
        rows.any((f) => f.key.contains(needle) && f.value.isNotEmpty);
    void addIf(String key, String? value) {
      if (value == null || value.isEmpty) return;
      rows.add(CharacterInfoField(key: key, value: value));
    }

    if (!hasKey('性别')) addIf('性别', gender);
    if (!hasKey('血型')) addIf('血型', bloodTypeLabel);
    if (!hasKey('生日') && !hasKey('出生')) addIf('生日', birthLabel);
    return rows;
  }

  String get imageUrl => image;

  /// 从 Bangumi 角色详情构造（v0 `/v0/characters/{id}` 与 p1 形态通吃）
  factory CharacterDetail.fromBangumi(Map<String, dynamic> json) {
    final images = json['images'] as Map<String, dynamic>?;
    final fields = _parseInfobox(json['infobox']);
    final gender = _text(json['gender']);
    final birth = _birthLabel(json);
    final blood = _bloodLabel(json['blood_type']);
    return CharacterDetail(
      id: json['id'] as int? ?? 0,
      name: _text(json['name']),
      nameCn: _text(json['name_cn'] ?? json['nameCN']),
      image: images == null
          ? ''
          : ['large', 'medium', 'small']
              .map((size) => _text(images[size]))
              .firstWhere((url) => url.isNotEmpty, orElse: () => ''),
      summary: _text(json['summary']),
      infobox: fields,
      gender: gender.isEmpty ? null : gender,
      bloodTypeLabel: blood,
      birthLabel: birth,
    );
  }

  static String _text(Object? value) =>
      value is String || value is num ? value.toString().trim() : '';

  /// 解析 infobox：
  /// - 条目键 `key`；值 `values`（p1）或 `value`（v0），均可为数组
  /// - 值元素为字符串，或 `{k: 别名, v: 值}`（如 `{k: 日文名, v: ...}`）
  static List<CharacterInfoField> _parseInfobox(Object? raw) {
    if (raw is! List) return const [];
    final fields = <CharacterInfoField>[];
    for (final entry in raw) {
      if (entry is! Map) continue;
      final key = _text(entry['key']);
      if (key.isEmpty) continue;
      final rawValues = entry['values'] ?? entry['value'];
      final values = rawValues is List ? rawValues : [rawValues];
      final parts = <String>[];
      for (final value in values) {
        final text = _text(value is Map ? value['v'] : value);
        if (text.isEmpty) continue;
        final label = value is Map ? _text(value['k']) : '';
        parts.add(label.isEmpty ? text : '$label：$text');
      }
      if (parts.isEmpty) continue;
      fields.add(CharacterInfoField(key: key, value: parts.join(' / ')));
    }
    return fields;
  }

  /// `1, 2, 3, 4` → `A, B, AB, O`（bgumi_v0.yaml BloodType）
  static String? _bloodLabel(Object? value) {
    final code = value is num ? value.toInt() : int.tryParse('$value');
    switch (code) {
      case 1:
        return 'A';
      case 2:
        return 'B';
      case 3:
        return 'AB';
      case 4:
        return 'O';
      default:
        return null;
    }
  }

  static String? _birthLabel(Map<String, dynamic> json) {
    final year = json['birth_year'] as int?;
    final mon = json['birth_mon'] as int?;
    final day = json['birth_day'] as int?;
    if (year == null && mon == null && day == null) return null;
    String two(int? v) => v == null ? '??' : v.toString().padLeft(2, '0');
    return '${year ?? '????'}-${two(mon)}-${two(day)}';
  }
}
