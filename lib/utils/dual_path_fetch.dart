import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:movies/utils/system_proxy.dart';

/// 双路抓取：先走系统代理，失败立刻换直连重试，两路都失败才抛最后一次错误。
///
/// 为什么不用单路：运行环境里「直连」与「代理」的可用性会摇摆
/// （实测 2026-11-23：上午直连通/代理拒，下午直连超时代理通），
/// 单路策略必然在某个时段全挂；两路互补才能稳定。
Future<Uint8List> fetchBytesDualPath(
  String url, {
  Map<String, String>? headers,
  Duration attemptTimeout = const Duration(seconds: 15),
  bool logErrors = false,
}) async {
  Object? lastError;
  StackTrace? lastStack;
  for (final viaProxy in const [true, false]) {
    try {
      return await _fetchOne(
        url,
        headers,
        viaProxy: viaProxy,
        timeout: attemptTimeout,
      );
    } catch (e, st) {
      lastError = e;
      lastStack = st;
      if (logErrors) {
        debugPrint('[fetchBytesDualPath] $url viaProxy=$viaProxy 失败: $e');
      }
    }
  }
  Error.throwWithStackTrace(lastError!, lastStack!);
}

Future<Uint8List> _fetchOne(
  String url,
  Map<String, String>? headers, {
  required bool viaProxy,
  required Duration timeout,
}) async {
  final uri = Uri.parse(url);
  final client = HttpClient();
  client.findProxy = (_) => viaProxy ? SystemProxy.findProxyRule() : 'DIRECT';
  try {
    final req = await client.getUrl(uri).timeout(timeout);
    headers?.forEach(req.headers.set);
    final res = await req.close().timeout(timeout);
    if (res.statusCode != 200 && res.statusCode != 206) {
      throw HttpException('HTTP ${res.statusCode}', uri: uri);
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in res.timeout(timeout)) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  } finally {
    client.close(force: true);
  }
}
