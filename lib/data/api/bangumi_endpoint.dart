import 'dart:convert';

import 'package:flutter/foundation.dart';

/// Bangumi 官方 v0 API（api.bgm.tv）
const String bangumiOfficialV0Url = 'https://api.bgm.tv';

/// Bangumi 官方 Next API（next.bgm.tv，含 /p1 社区接口）
const String bangumiOfficialNextUrl = 'https://next.bgm.tv';

/// 镜像导航站（公开 JSON 接口，不要抓 HTML 文档页）
const String bangumiMirrorPortalUrl = 'https://bangumi.wiki';

/// 镜像目录接口路径（GET，公开、CORS、ETag/304）
const String bangumiMirrorListPath = '/api/v1/mirrors';

/// 选中端点配置在 prefs 里的键
const String bangumiEndpointPrefsKey = 'bangumi_endpoint_selection';

/// 镜像目录缓存在 prefs 里的键
const String bangumiMirrorDirectoryPrefsKey = 'bangumi_mirror_directory';

/// 镜像探活结果缓存在 prefs 里的键
const String bangumiMirrorProbePrefsKey = 'bangumi_mirror_probes';

/// 官方端点在探活结果 / 列表里的占位 key
const String bangumiOfficialProbeKey = 'official';

/// 镜像目录缓存有效期（与文档 Cache-Control 同量级，避免频繁请求）
const Duration bangumiMirrorDirectoryTtl = Duration(minutes: 10);

/// 探活结果视为「新鲜」的时长；超过仍显示但标为已过期
const Duration bangumiMirrorProbeFreshness = Duration(minutes: 10);

/// 镜像目录里的单个子服务（main / next / api / lain / doujin）
@immutable
class BangumiMirrorService {
  const BangumiMirrorService({
    required this.id,
    required this.name,
    required this.description,
    required this.upstream,
    required this.hosts,
    required this.urls,
  });

  final String id;
  final String name;
  final String description;

  /// 对应代理的官方域名，如 api.bgm.tv / next.bgm.tv
  final String upstream;

  final List<String> hosts;

  /// 拼好 https:// 的完整地址，客户端直接往后拼接口路径
  final List<String> urls;

  factory BangumiMirrorService.fromJson(Map<String, dynamic> json) {
    return BangumiMirrorService(
      id: _string(json['id']),
      name: _string(json['name']),
      description: _string(json['description']),
      upstream: _string(json['upstream']),
      hosts: _stringList(json['hosts']),
      urls: _normalizeUrls(_stringList(json['urls'])),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'upstream': upstream,
    'hosts': hosts,
    'urls': urls,
  };
}

/// 社区镜像（只保留公开接口返回的启用记录）
@immutable
class BangumiMirrorInfo {
  const BangumiMirrorInfo({
    required this.id,
    required this.name,
    required this.base,
    required this.url,
    required this.region,
    required this.weight,
    required this.recommended,
    required this.status,
    required this.note,
    required this.survivalDays,
    required this.services,
    this.updatedAt,
  });

  final String id;
  final String name;
  final String base;
  final String url;
  final String region;
  final int weight;
  final bool recommended;
  final String status;
  final String note;
  final int survivalDays;
  final List<BangumiMirrorService> services;
  final DateTime? updatedAt;

  /// v0 API 镜像地址（services 里 id == 'api' 的第一个 url）
  String? get v0Url => _serviceUrl('api');

  /// Next API 镜像地址（services 里 id == 'next' 的第一个 url）
  String? get nextUrl => _serviceUrl('next');

  bool get supportsV0 => v0Url != null;

  bool get supportsNext => nextUrl != null;

  /// 至少支持 v0 或 Next 之一，Tiara 才能选用
  bool get usable => supportsV0 || supportsNext;

  String? _serviceUrl(String serviceId) {
    for (final service in services) {
      if (service.id != serviceId) continue;
      for (final url in service.urls) {
        final normalized = _normalizeUrl(url);
        if (normalized != null) return normalized;
      }
    }
    return null;
  }

  factory BangumiMirrorInfo.fromJson(Map<String, dynamic> json) {
    final services = <BangumiMirrorService>[];
    final rawServices = json['services'];
    if (rawServices is List) {
      for (final item in rawServices) {
        if (item is! Map) continue;
        try {
          final service = BangumiMirrorService.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (service.id.isNotEmpty) services.add(service);
        } catch (_) {
          // 单个坏子服务不影响整条镜像
        }
      }
    }
    return BangumiMirrorInfo(
      id: _string(json['id']),
      name: _string(json['name']),
      base: _string(json['base']),
      url: _normalizeUrl(_string(json['url'])) ?? _string(json['url']),
      region: _string(json['region']),
      weight: _int(json['weight']),
      recommended: json['recommended'] == true,
      status: _string(json['status']),
      note: _string(json['note']),
      survivalDays: _int(json['survivalDays']),
      services: services,
      updatedAt: _dateTime(json['updatedAt']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'base': base,
    'url': url,
    'region': region,
    'weight': weight,
    'recommended': recommended,
    'status': status,
    'note': note,
    'survivalDays': survivalDays,
    'services': [for (final s in services) s.toJson()],
    'updatedAt': updatedAt?.toUtc().toIso8601String(),
  };
}

/// 门户返回的镜像目录快照（已过滤非 active 并按 weight 排序）
@immutable
class BangumiMirrorSnapshot {
  const BangumiMirrorSnapshot({
    required this.mirrors,
    required this.fetchedAt,
    this.updatedAt,
  });

  final List<BangumiMirrorInfo> mirrors;
  final DateTime fetchedAt;

  /// 目录最近更新时间（meta.updatedAt / X-Mirror-Updated-At）
  final DateTime? updatedAt;

  factory BangumiMirrorSnapshot.fromJson(
    Map<String, dynamic> json, {
    DateTime? fetchedAt,
  }) {
    final rawMirrors = json['mirrors'];
    final mirrors = <BangumiMirrorInfo>[];
    if (rawMirrors is List) {
      for (final item in rawMirrors) {
        if (item is! Map) continue;
        try {
          final info = BangumiMirrorInfo.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (info.id.isEmpty) continue;
          // 公开接口默认只返回 active；本地再兜一层，防止缓存里混入失效记录
          if (info.status.isNotEmpty && info.status != 'active') continue;
          mirrors.add(info);
        } catch (_) {
          // 单条坏数据跳过
        }
      }
    }
    // 门户已排好序；本地再排一次，保证缓存/旧数据也稳定
    mirrors.sort((a, b) {
      if (a.recommended != b.recommended) return a.recommended ? -1 : 1;
      final byWeight = b.weight.compareTo(a.weight);
      if (byWeight != 0) return byWeight;
      return a.name.compareTo(b.name);
    });
    DateTime? updatedAt;
    final meta = json['meta'];
    if (meta is Map) {
      updatedAt = _dateTime(meta['updatedAt']);
    }
    updatedAt ??= _dateTime(json['updatedAt']);
    return BangumiMirrorSnapshot(
      mirrors: List.unmodifiable(mirrors),
      fetchedAt: fetchedAt ?? DateTime.now(),
      updatedAt: updatedAt,
    );
  }
}

/// 当前选中的 Bangumi 端点：默认官方直连，可选社区镜像。
///
/// 只持久化选择结果与镜像地址快照，启动时不依赖镜像目录接口可达。
@immutable
class BangumiEndpointSelection {
  const BangumiEndpointSelection({
    this.mirrorId,
    this.mirrorName,
    this.v0Url,
    this.nextUrl,
  });

  /// 默认：官方直连
  const BangumiEndpointSelection.official()
    : mirrorId = null,
      mirrorName = null,
      v0Url = null,
      nextUrl = null;

  final String? mirrorId;
  final String? mirrorName;

  /// 镜像的 v0 地址；null 表示该服务走官方
  final String? v0Url;

  /// 镜像的 Next 地址；null 表示该服务走官方
  final String? nextUrl;

  bool get isOfficial => mirrorId == null;

  String get label => isOfficial ? '官方直连' : (mirrorName ?? mirrorId ?? '社区镜像');

  /// v0 请求候选链：镜像优先 → 官方兜底
  List<String> get v0Hosts => [
    if (v0Url != null && v0Url!.isNotEmpty) v0Url!,
    bangumiOfficialV0Url,
  ];

  /// Next 请求候选链：镜像优先 → 官方兜底
  List<String> get nextHosts => [
    if (nextUrl != null && nextUrl!.isNotEmpty) nextUrl!,
    bangumiOfficialNextUrl,
  ];

  factory BangumiEndpointSelection.fromMirror(BangumiMirrorInfo mirror) {
    return BangumiEndpointSelection(
      mirrorId: mirror.id,
      mirrorName: mirror.name,
      v0Url: mirror.v0Url,
      nextUrl: mirror.nextUrl,
    );
  }

  Map<String, dynamic> toJson() => {
    'mirrorId': mirrorId,
    'mirrorName': mirrorName,
    'v0Url': v0Url,
    'nextUrl': nextUrl,
  };

  factory BangumiEndpointSelection.fromJson(Map<String, dynamic> json) {
    final mirrorId = _stringOrNull(json['mirrorId']);
    if (mirrorId == null || mirrorId.isEmpty) {
      return const BangumiEndpointSelection.official();
    }
    final v0 = _normalizeUrl(_stringOrNull(json['v0Url']));
    final next = _normalizeUrl(_stringOrNull(json['nextUrl']));
    // 没有任何可用服务地址的坏记录回退官方
    if (v0 == null && next == null) {
      return const BangumiEndpointSelection.official();
    }
    return BangumiEndpointSelection(
      mirrorId: mirrorId,
      mirrorName: _stringOrNull(json['mirrorName']),
      v0Url: v0,
      nextUrl: next,
    );
  }

  String encode() => jsonEncode(toJson());

  /// 解析 prefs 里存的 JSON；缺失 / 非法时回退官方直连
  static BangumiEndpointSelection decode(String? raw) {
    if (raw == null || raw.isEmpty) {
      return const BangumiEndpointSelection.official();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return BangumiEndpointSelection.fromJson(
          Map<String, dynamic>.from(decoded),
        );
      }
    } catch (_) {
      // 忽略损坏的本地配置
    }
    return const BangumiEndpointSelection.official();
  }

  @override
  bool operator ==(Object other) =>
      other is BangumiEndpointSelection &&
      other.mirrorId == mirrorId &&
      other.mirrorName == mirrorName &&
      other.v0Url == v0Url &&
      other.nextUrl == nextUrl;

  @override
  int get hashCode => Object.hash(mirrorId, mirrorName, v0Url, nextUrl);

  @override
  String toString() =>
      'BangumiEndpointSelection(${isOfficial ? 'official' : '$mirrorId v0=$v0Url next=$nextUrl'})';
}

String _string(Object? value) => value is String ? value.trim() : '';

String? _stringOrNull(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

int _int(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? 0;
  return 0;
}

List<String> _stringList(Object? value) {
  if (value is! List) return const [];
  return [
    for (final item in value)
      if (item is String && item.trim().isNotEmpty) item.trim(),
  ];
}

DateTime? _dateTime(Object? value) {
  if (value is! String || value.trim().isEmpty) return null;
  return DateTime.tryParse(value.trim());
}

String? _normalizeUrl(String? raw) {
  if (raw == null) return null;
  var value = raw.trim();
  if (value.isEmpty) return null;
  if (!value.startsWith('http://') && !value.startsWith('https://')) {
    return null;
  }
  while (value.endsWith('/')) {
    value = value.substring(0, value.length - 1);
  }
  return value.isEmpty ? null : value;
}

List<String> _normalizeUrls(List<String> raw) => [
  for (final item in raw)
    if (_normalizeUrl(item) != null) _normalizeUrl(item)!,
];
