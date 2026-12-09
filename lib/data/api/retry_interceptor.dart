import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';

/// 失败重试拦截器（指数退避）。
///
/// 解决的问题：`next.bgm.tv` 会吐 502/504 或直接断连，一次失败就让详情页
/// 少一块数据；`BangumiNextApiService` 虽然有主机兜底，但同一主机的瞬时
/// 抖动值得再试两次。AniList/Bangumi v0 同理（可选装配）。
///
/// 只重试「重试有意义」的情况：
/// - 状态码命中 [retryStatusCodes]（默认 408/500/502/503/504）
/// - 无响应的连接类错误（连接失败/连接超时/收发超时）
/// 4xx 业务错误（如 404）直接透出，不浪费配额；**429 也不重试** ——
/// 那是按分钟计的限流，几百毫秒的退避毫无意义，交给上层冷却处理。
///
/// 重试次数记在 `RequestOptions.extra` 里，随请求走完整条拦截器链，
/// 因此退避次数在链上可累积，且不会被无限放大。
///
/// 用法：`dio.interceptors.add(RetryInterceptor(dio))`
class RetryInterceptor extends Interceptor {
  RetryInterceptor(
    this.dio, {
    this.maxRetries = 2,
    this.baseDelay = const Duration(milliseconds: 300),
    Set<int>? retryStatusCodes,
    this.retryableMethods = const {'GET', 'HEAD', 'POST'},
  }) : retryStatusCodes =
           retryStatusCodes ?? const {408, 500, 502, 503, 504};

  /// 用同一个 Dio 重发请求（复用适配器/拦截器/超时配置）
  final Dio dio;

  /// 首次失败之后最多再试几次（默认 2 → 总共 3 次请求）
  final int maxRetries;

  /// 首次退避时长；第 n 次重试前等 `baseDelay * 2^n`
  final Duration baseDelay;

  /// 值得重试的 HTTP 状态码
  final Set<int> retryStatusCodes;

  /// 可重试的方法：本项目所有 POST（搜索/GraphQL）都是只读查询
  final Set<String> retryableMethods;

  /// 重试次数在 extra 里的键
  static const String _attemptKey = 'retry_interceptor_attempt';

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final options = err.requestOptions;
    if (!_shouldRetry(err)) {
      handler.next(err);
      return;
    }

    final attempt = (options.extra[_attemptKey] as int?) ?? 0;
    if (attempt >= maxRetries) {
      handler.next(err);
      return;
    }

    // 指数退避：300ms → 600ms → 1200ms…
    final delay = baseDelay * math.pow(2, attempt).toInt();
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    options.extra[_attemptKey] = attempt + 1;

    try {
      final response = await dio.fetch<dynamic>(options);
      handler.resolve(response);
    } on DioException catch (retryError) {
      // 重试本身失败：把新的错误交回链上（次数已记在 extra，不会无限重试）
      handler.next(retryError);
    } catch (e, st) {
      handler.next(
        DioException(
          requestOptions: options,
          error: e,
          stackTrace: st,
          message: '重试请求失败',
        ),
      );
    }
  }

  bool _shouldRetry(DioException err) {
    final method = err.requestOptions.method.toUpperCase();
    if (!retryableMethods.contains(method)) return false;

    final status = err.response?.statusCode;
    if (status != null) return retryStatusCodes.contains(status);

    // 没有响应：只有连接类错误值得再试（取消/未知名错误不重试）
    return switch (err.type) {
      DioExceptionType.connectionError ||
      DioExceptionType.connectionTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.sendTimeout => true,
      _ => false,
    };
  }
}
