import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:movies/utils/network_log_writer.dart';

/// 网络请求日志拦截器（仅 debug 生效）。
///
/// 在 [onRequest] 把开始时间戳塞进 `options.extra`，在 [onResponse] /
/// [onError] 取出来计算耗时；同时打印请求方法、URL、请求体、响应状态与
/// 响应体片段，并异步落盘到 `<应用支持目录>/logs/dio.log`
/// （见 [NetworkLogWriter]，5 MiB 轮转）。
///
/// 用 [kDebugMode] 控制：release 下各钩子直接透传，不打印也不写文件。
///
/// 用法：`dio.interceptors.add(LoggingInterceptor(tag: 'AniList'));`
class LoggingInterceptor extends Interceptor {
  LoggingInterceptor({
    required this.tag,
    this.maxBodyLength = 2000,
    this.logResponseBody = true,
  });

  /// 日志标签，用于区分不同 Dio 实例 / 数据源
  final String tag;

  /// 单段请求体 / 响应体日志的最大长度，超出截断
  final int maxBodyLength;

  /// 是否记录响应体片段（图片等二进制会显示字节数，不会打印内容）
  final bool logResponseBody;

  /// 请求开始时间戳（毫秒）在 `options.extra` 中的键
  static const String _startKey = '_logging_start_time';

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (!kDebugMode) {
      handler.next(options);
      return;
    }
    options.extra[_startKey] = DateTime.now().millisecondsSinceEpoch;

    final buffer = StringBuffer()
      ..write('--> [$tag] ${options.method} ${options.uri}');
    final body = _describeData(options.data);
    if (body != null) {
      buffer.write(' body=$body');
    }
    _write(buffer.toString());
    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    if (!kDebugMode) {
      handler.next(response);
      return;
    }
    final options = response.requestOptions;
    final cost = _costOf(options);
    final buffer = StringBuffer()
      ..write('<-- [$tag] ${response.statusCode} ${options.uri} (${cost}ms)');
    if (logResponseBody) {
      final body = _describeData(response.data);
      if (body != null) {
        buffer.write(' body=$body');
      }
    }
    _write(buffer.toString());
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    if (!kDebugMode) {
      handler.next(err);
      return;
    }
    final options = err.requestOptions;
    final cost = _costOf(options);
    final status = err.response?.statusCode;
    final buffer = StringBuffer()
      ..write(
        '<-- ERROR [$tag] ${status ?? err.type.name} '
        '${options.method} ${options.uri} (${cost}ms)',
      );
    if (err.message != null && err.message!.isNotEmpty) {
      buffer.write(' msg=${_oneLine(err.message!)}');
    }
    final body = _describeData(err.response?.data);
    if (body != null) {
      buffer.write(' body=$body');
    }
    _write(buffer.toString());
    handler.next(err);
  }

  /// 距请求开始经过的毫秒数；没记录到开始时间返回 -1
  int _costOf(RequestOptions options) {
    final start = options.extra[_startKey] as int?;
    if (start == null) return -1;
    return DateTime.now().millisecondsSinceEpoch - start;
  }

  /// 把请求 / 响应数据转成可读片段：二进制只报字节数，超长截断
  String? _describeData(dynamic data) {
    if (data == null) return null;
    String text;
    if (data is FormData) {
      final fields = data.fields.map((e) => '${e.key}=${e.value}').join('&');
      final files = data.files
          .map((e) => '${e.key}=<file:${e.value.filename}>')
          .join(', ');
      text = [
        if (fields.isNotEmpty) fields,
        if (files.isNotEmpty) files,
      ].join(' ');
      if (text.isEmpty) return null;
    } else if (data is List<int>) {
      return '<binary ${data.length} bytes>';
    } else if (data is String) {
      text = data;
    } else {
      try {
        text = jsonEncode(data);
      } catch (_) {
        text = data.toString();
      }
    }
    text = _oneLine(text);
    if (text.isEmpty) return null;
    if (text.length <= maxBodyLength) return text;
    final omitted = text.length - maxBodyLength;
    return '${text.substring(0, maxBodyLength)}…(+$omitted chars)';
  }

  /// 多行压成单行，避免一条日志被响应体里的换行拆散
  static String _oneLine(String text) {
    return text.replaceAll('\r', '').replaceAll('\n', r'\n');
  }

  void _write(String line) {
    NetworkLogWriter.instance.write(line);
  }
}
