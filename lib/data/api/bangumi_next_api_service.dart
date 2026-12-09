import 'package:dio/dio.dart';
import 'package:lumberdash/lumberdash.dart';
import 'package:movies/data/api/request_throttle.dart';
import 'package:movies/data/api/retry_interceptor.dart';
import 'package:movies/data/api/timing_interceptor.dart';

/// Bangumi Next API 基础地址
/// v0（api.bgm.tv，见 bgumi_v0.yaml）没有 comments 端点；条目短评等
/// 社区数据在 Next API（next.bgm.tv / p1），Kazumi 同款用法。
const String bangumiNextApiUrl = 'https://next.bgm.tv';

/// Bangumi Next API 服务
/// 提供条目短评、角色吐槽等 v0 缺失的社区数据。
///
/// 网络韧性：next.bgm.tv 偶发不可达（502 / 超时），按主机顺序兜底重试；
/// 网关「HTTP 200 + 错误信封」视为失败继续换主机，绝不静默返回空列表。
class BangumiNextApiService {
  /// Dio 实例
  late final Dio dio;

  /// 请求节流器（Bangumi 有速率限制）
  final RequestThrottle throttle = RequestThrottle();

  /// 主机兜底顺序：next 优先，api.bgm.tv 兜底
  static const List<String> hosts = [bangumiNextApiUrl, 'https://api.bgm.tv'];

  /// 构造函数，初始化 Dio
  BangumiNextApiService() {
    dio = Dio(BaseOptions(
      baseUrl: bangumiNextApiUrl,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'User-Agent': 'movies-app/1.0',
      },
    ));

    // 计时拦截器：所有请求自动打印耗时
    dio.interceptors.add(TimingInterceptor(tag: 'BangumiNext'));
    // 同一主机瞬时 502/超时：先退避重试 2 次，再交回主机兜底换 api.bgm.tv
    dio.interceptors.add(RetryInterceptor(dio));
  }

  /// 获取条目短评（分页）
  /// 响应：`{ list|data: [...], total }`，单条含 user / rate / comment / updatedAt
  Future<Response> getSubjectComments(
    int id, {
    int limit = 20,
    int offset = 0,
  }) {
    return _getWithFallback(
      '/p1/subjects/$id/comments',
      queryParameters: {'limit': limit, 'offset': offset},
    );
  }

  /// 获取角色吐槽（服务端未开放 limit/offset，一次返回全量）
  Future<Response> getCharacterComments(int id) {
    return _getWithFallback('/p1/characters/$id/comments');
  }

  /// 按 [hosts] 顺序尝试，直到拿到「非错误信封」的响应；
  /// 全部失败时抛最后一次错误。
  Future<Response> _getWithFallback(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    Object? lastError;
    for (final host in hosts) {
      await throttle.wait();
      try {
        final response = await dio.get(
          '$host$path',
          queryParameters: queryParameters,
        );
        if (_isErrorEnvelope(response.data)) {
          // 网关 200 + {code, error}：视为该主机不可用，继续兜底
          lastError = Exception('BangumiNext $host$path 返回错误信封');
          logError('$lastError');
          continue;
        }
        return response;
      } catch (e) {
        lastError = e;
        logError('BangumiNext $host$path failed: $e');
      }
    }
    throw lastError ?? Exception('BangumiNext $path 请求失败');
  }

  /// 网关错误信封：`{request, code, error}`（HTTP 状态仍是 200）
  static bool _isErrorEnvelope(Object? data) =>
      data is Map<String, dynamic> &&
      data['error'] != null &&
      data['code'] != null &&
      data['list'] == null &&
      data['data'] == null;
}
