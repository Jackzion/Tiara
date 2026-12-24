import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:movies/data/api/bangumi_endpoint.dart';
import 'package:movies/data/api/logging_interceptor.dart';

/// 探活目标类型
enum BangumiEndpointKind { v0, next }

/// 单个端点的探活结果
@immutable
class BangumiEndpointProbe {
  const BangumiEndpointProbe({
    required this.ok,
    this.latencyMs,
    this.statusCode,
    this.message,
  });

  final bool ok;
  final int? latencyMs;
  final int? statusCode;

  /// 失败原因（成功时为 null），如「超时」「HTTP 403」「非 JSON 响应」
  final String? message;

  Map<String, dynamic> toJson() => {
    'ok': ok,
    if (latencyMs != null) 'latencyMs': latencyMs,
    if (statusCode != null) 'statusCode': statusCode,
    if (message != null) 'message': message,
  };

  factory BangumiEndpointProbe.fromJson(Map<String, dynamic> json) {
    return BangumiEndpointProbe(
      ok: json['ok'] == true,
      latencyMs: json['latencyMs'] is num
          ? (json['latencyMs'] as num).toInt()
          : null,
      statusCode: json['statusCode'] is num
          ? (json['statusCode'] as num).toInt()
          : null,
      message: json['message'] is String ? json['message'] as String : null,
    );
  }
}

/// 一次探活（官方或某个镜像）的结果：v0 / Next 各自独立
@immutable
class BangumiMirrorTestResult {
  const BangumiMirrorTestResult({
    required this.testedAt,
    this.v0,
    this.next,
  });

  final BangumiEndpointProbe? v0;
  final BangumiEndpointProbe? next;
  final DateTime testedAt;

  bool get hasAny => v0 != null || next != null;

  bool get allOk => hasAny && (v0?.ok ?? true) && (next?.ok ?? true);

  Map<String, dynamic> toJson() => {
    'testedAt': testedAt.toUtc().toIso8601String(),
    if (v0 != null) 'v0': v0!.toJson(),
    if (next != null) 'next': next!.toJson(),
  };

  factory BangumiMirrorTestResult.fromJson(Map<String, dynamic> json) {
    final testedAt = DateTime.tryParse('${json['testedAt'] ?? ''}');
    if (testedAt == null) {
      throw const FormatException('缺少 testedAt');
    }
    return BangumiMirrorTestResult(
      testedAt: testedAt,
      v0: json['v0'] is Map
          ? BangumiEndpointProbe.fromJson(
              Map<String, dynamic>.from(json['v0'] as Map),
            )
          : null,
      next: json['next'] is Map
          ? BangumiEndpointProbe.fromJson(
              Map<String, dynamic>.from(json['next'] as Map),
            )
          : null,
    );
  }

  /// 解析 prefs 里缓存的整张探活表；坏条目直接跳过
  static Map<String, BangumiMirrorTestResult> decodeMap(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      final out = <String, BangumiMirrorTestResult>{};
      decoded.forEach((key, value) {
        if (key is! String || value is! Map) return;
        try {
          out[key] = BangumiMirrorTestResult.fromJson(
            Map<String, dynamic>.from(value),
          );
        } catch (_) {
          // 跳过损坏的单条缓存
        }
      });
      return out;
    } catch (_) {
      return const {};
    }
  }

  static String encodeMap(Map<String, BangumiMirrorTestResult> tests) {
    return jsonEncode({
      for (final entry in tests.entries) entry.key: entry.value.toJson(),
    });
  }
}

/// 镜像目录拉取结果（200 / 304 / 失败三态）
@immutable
class BangumiMirrorFetchOutcome {
  const BangumiMirrorFetchOutcome.ok(this.snapshot, this.etag)
    : notModified = false,
      error = null;

  const BangumiMirrorFetchOutcome.notModified(this.etag)
    : snapshot = null,
      notModified = true,
      error = null;

  const BangumiMirrorFetchOutcome.failed(this.error)
    : snapshot = null,
      notModified = false,
      etag = null;

  final BangumiMirrorSnapshot? snapshot;
  final String? etag;
  final bool notModified;
  final String? error;
}

/// 镜像导航站接口客户端：目录拉取（ETag/304）与轻量本地探活。
///
/// 探活只发最小请求、全部并行、单项 5s 上限：
/// - v0：`GET /v0/subjects/1`（约 3KB）
/// - Next：`GET /p1/subjects/1/comments?limit=1`（约 0.5KB）
class BangumiMirrorApi {
  BangumiMirrorApi({
    Dio? portalDio,
    Dio? probeDio,
    String portalBaseUrl = bangumiMirrorPortalUrl,
  }) {
    _portalDio =
        portalDio ??
        Dio(
          BaseOptions(
            baseUrl: portalBaseUrl,
            connectTimeout: const Duration(seconds: 4),
            receiveTimeout: const Duration(seconds: 6),
            headers: const {
              'Accept': 'application/json',
              'User-Agent': 'movies-app/1.0',
            },
          ),
        )..interceptors.add(LoggingInterceptor(tag: 'BangumiMirror'));
    _probeDio =
        probeDio ??
        Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 3),
            receiveTimeout: const Duration(seconds: 3),
            headers: const {
              'Accept': 'application/json',
              'User-Agent': 'movies-app/1.0',
            },
          ),
        )..interceptors.add(LoggingInterceptor(tag: 'BangumiProbe'));
  }

  late final Dio _portalDio;
  late final Dio _probeDio;

  /// 单项探活硬上限（含 DNS / 连接 / 响应）
  static const Duration probeTimeout = Duration(seconds: 5);

  /// 拉取镜像目录；带上 [etag] 时数据没变会返回 304
  Future<BangumiMirrorFetchOutcome> fetchMirrors({String? etag}) async {
    try {
      final response = await _portalDio
          .get<dynamic>(
            bangumiMirrorListPath,
            options: Options(
              headers: {
                'Accept': 'application/json',
                if (etag != null && etag.isNotEmpty) 'If-None-Match': etag,
              },
              receiveTimeout: const Duration(seconds: 6),
              validateStatus: (status) => status == 200 || status == 304,
            ),
          )
          .timeout(const Duration(seconds: 7));
      final newEtag = response.headers.value('etag');
      if (response.statusCode == 304) {
        return BangumiMirrorFetchOutcome.notModified(newEtag ?? etag);
      }
      var data = response.data;
      if (data is String) {
        data = jsonDecode(data);
      }
      if (data is! Map) {
        return const BangumiMirrorFetchOutcome.failed('镜像目录返回格式异常');
      }
      final snapshot = BangumiMirrorSnapshot.fromJson(
        Map<String, dynamic>.from(data),
        fetchedAt: DateTime.now(),
      );
      return BangumiMirrorFetchOutcome.ok(snapshot, newEtag);
    } on TimeoutException {
      return const BangumiMirrorFetchOutcome.failed('请求超时');
    } on DioException catch (e) {
      return BangumiMirrorFetchOutcome.failed(_describeDioError(e));
    } catch (e) {
      return BangumiMirrorFetchOutcome.failed('请求失败');
    }
  }

  /// 并行探测一组端点（官方或单个镜像）
  Future<BangumiMirrorTestResult> probeEndpoints({
    String? v0Url,
    String? nextUrl,
  }) async {
    BangumiEndpointProbe? v0;
    BangumiEndpointProbe? next;
    await Future.wait([
      if (v0Url != null && v0Url.isNotEmpty)
        probe(baseUrl: v0Url, kind: BangumiEndpointKind.v0).then(
          (result) => v0 = result,
        ),
      if (nextUrl != null && nextUrl.isNotEmpty)
        probe(baseUrl: nextUrl, kind: BangumiEndpointKind.next).then(
          (result) => next = result,
        ),
    ]);
    return BangumiMirrorTestResult(v0: v0, next: next, testedAt: DateTime.now());
  }

  /// 探测单个端点：只认「2xx + JSON + 非错误信封 + 结构符合预期」
  Future<BangumiEndpointProbe> probe({
    required String baseUrl,
    required BangumiEndpointKind kind,
  }) async {
    final base = _trimHost(baseUrl);
    final path = kind == BangumiEndpointKind.v0
        ? '/v0/subjects/1'
        : '/p1/subjects/1/comments';
    final query = kind == BangumiEndpointKind.next
        ? const {'limit': 1}
        : null;
    final stopwatch = Stopwatch()..start();
    try {
      final response = await _probeDio
          .get<dynamic>(
            '$base$path',
            queryParameters: query,
            options: Options(
              receiveTimeout: const Duration(seconds: 3),
              validateStatus: (_) => true,
            ),
          )
          .timeout(probeTimeout);
      stopwatch.stop();
      final latency = stopwatch.elapsedMilliseconds;
      final code = response.statusCode ?? 0;
      if (code < 200 || code >= 300) {
        return BangumiEndpointProbe(
          ok: false,
          latencyMs: latency,
          statusCode: code,
          message: 'HTTP $code',
        );
      }
      final contentType =
          response.headers.value(Headers.contentTypeHeader)?.toLowerCase() ??
          '';
      final data = response.data;
      if (contentType.contains('text/html') || data is String || data == null) {
        return BangumiEndpointProbe(
          ok: false,
          latencyMs: latency,
          statusCode: code,
          message: '非 JSON 响应',
        );
      }
      if (_isErrorEnvelope(data)) {
        return BangumiEndpointProbe(
          ok: false,
          latencyMs: latency,
          statusCode: code,
          message: '错误信封',
        );
      }
      if (!_matchesKind(kind, data)) {
        return BangumiEndpointProbe(
          ok: false,
          latencyMs: latency,
          statusCode: code,
          message: '响应格式异常',
        );
      }
      return BangumiEndpointProbe(
        ok: true,
        latencyMs: latency,
        statusCode: code,
      );
    } on TimeoutException {
      return const BangumiEndpointProbe(ok: false, message: '超时');
    } on DioException catch (e) {
      return BangumiEndpointProbe(ok: false, message: _describeDioError(e));
    } catch (_) {
      return const BangumiEndpointProbe(ok: false, message: '请求失败');
    }
  }

  static bool _isErrorEnvelope(Object? data) =>
      data is Map &&
      data['error'] != null &&
      data['code'] != null &&
      data['list'] == null &&
      data['data'] == null;

  static bool _matchesKind(BangumiEndpointKind kind, Object? data) {
    switch (kind) {
      case BangumiEndpointKind.v0:
        // /v0/subjects/1 返回条目对象（含 id）
        return data is Map && data['id'] != null;
      case BangumiEndpointKind.next:
        // /p1/subjects/1/comments 返回 { data: [...] } 或 { list: [...] }
        if (data is List) return true;
        return data is Map && (data['data'] != null || data['list'] != null);
    }
  }

  static String _describeDioError(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return '超时';
      case DioExceptionType.connectionError:
        return '无法连接';
      case DioExceptionType.badCertificate:
        return '证书错误';
      case DioExceptionType.cancel:
        return '已取消';
      case DioExceptionType.badResponse:
        final code = e.response?.statusCode;
        return code == null ? 'HTTP 错误' : 'HTTP $code';
      case DioExceptionType.unknown:
        return '网络错误';
    }
  }

  static String _trimHost(String raw) {
    var value = raw.trim();
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }
}
