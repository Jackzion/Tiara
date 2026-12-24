import 'package:dio/dio.dart';
import 'package:lumberdash/lumberdash.dart';
import 'package:movies/data/api/logging_interceptor.dart';
import 'package:movies/data/api/request_throttle.dart';
import 'package:movies/data/api/retry_interceptor.dart';

/// 所有候选主机都失败 / 响应无效时抛出的异常
class BangumiHostException implements Exception {
  const BangumiHostException(this.message, {this.host, this.path});

  final String message;
  final String? host;
  final String? path;

  @override
  String toString() => 'BangumiHostException: $message';
}

/// Bangumi 主机候选链客户端。
///
/// - 按 [hosts] 顺序逐跳尝试（镜像在前、官方在链尾）
/// - 镜像主机用独立的「快失败」Dio：短超时、不挂 [RetryInterceptor]，
///   单主机只试 1 次，连不上立即切下一跳，不把 15s 连接超时 × 3 次耗在坏镜像上
/// - 官方主机复用 service 传入的 [officialDio]（保留原有退避重试与长超时）
/// - 响应通过 [invalidResponse] 判定（非 JSON / 错误信封 / HTML 拦截页都算失败）
class BangumiHostClient {
  BangumiHostClient({
    required this.tag,
    required List<String> hosts,
    required Set<String> officialHosts,
    this.throttle,
    this.invalidResponse,
    Dio? officialDio,
    Dio? mirrorDio,
    Duration mirrorConnectTimeout = const Duration(seconds: 6),
    Duration mirrorReceiveTimeout = const Duration(seconds: 15),
  }) : hosts = normalizeHosts(hosts),
       officialHosts = {
         for (final host in officialHosts) _trimHost(host),
       } {
    this.officialDio =
        officialDio ?? _buildDio(tag: tag, retry: true);
    this.mirrorDio =
        mirrorDio ??
        _buildDio(
          tag: '$tag · 镜像',
          retry: false,
          connectTimeout: mirrorConnectTimeout,
          receiveTimeout: mirrorReceiveTimeout,
        );
  }

  final String tag;

  /// 候选主机（已去重、去尾斜杠），按尝试顺序排列
  final List<String> hosts;

  /// 官方主机集合：命中时使用 [officialDio]，否则使用 [mirrorDio]
  final Set<String> officialHosts;

  /// 每次主机尝试前的节流（保持原有 1 req/s，不因镜像而加速）
  final RequestThrottle? throttle;

  /// 返回 true 表示该响应不可用，继续切下一跳
  final bool Function(Response<dynamic> response)? invalidResponse;

  late final Dio officialDio;
  late final Dio mirrorDio;

  static List<String> normalizeHosts(Iterable<String> raw) {
    final out = <String>[];
    for (final item in raw) {
      final host = _trimHost(item);
      if (host.isEmpty || out.contains(host)) continue;
      out.add(host);
    }
    if (out.isEmpty) {
      throw ArgumentError.value(raw, 'hosts', '至少需要一个候选主机');
    }
    return List.unmodifiable(out);
  }

  static String _trimHost(String raw) {
    var value = raw.trim();
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  static Dio _buildDio({
    required String tag,
    required bool retry,
    Duration connectTimeout = const Duration(seconds: 15),
    Duration receiveTimeout = const Duration(seconds: 30),
  }) {
    final dio = Dio(
      BaseOptions(
        connectTimeout: connectTimeout,
        receiveTimeout: receiveTimeout,
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          'User-Agent': 'movies-app/1.0',
        },
      ),
    );
    dio.interceptors.add(LoggingInterceptor(tag: tag));
    if (retry) {
      dio.interceptors.add(RetryInterceptor(dio));
    }
    return dio;
  }

  Future<Response<dynamic>> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) {
    return _request('GET', path, queryParameters: queryParameters);
  }

  Future<Response<dynamic>> post(
    String path, {
    Map<String, dynamic>? queryParameters,
    Object? data,
  }) {
    return _request(
      'POST',
      path,
      queryParameters: queryParameters,
      data: data,
    );
  }

  Future<Response<dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? queryParameters,
    Object? data,
  }) async {
    Object? lastError;
    for (final host in hosts) {
      await throttle?.wait();
      final dio = officialHosts.contains(host) ? officialDio : mirrorDio;
      try {
        final response = await dio.request<dynamic>(
          '$host$path',
          queryParameters: queryParameters,
          data: data,
          options: Options(method: method),
        );
        if (invalidResponse?.call(response) ?? false) {
          lastError = BangumiHostException(
            '$tag $host$path 响应无效（非 JSON 或错误信封）',
            host: host,
            path: path,
          );
          logError('$lastError');
          continue;
        }
        return response;
      } catch (e) {
        lastError = e;
        logError('$tag $host$path failed: $e');
      }
    }
    throw lastError ?? BangumiHostException('$tag $path 请求失败', path: path);
  }
}
