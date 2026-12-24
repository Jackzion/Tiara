import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 网络日志落盘器：把 Dio 请求日志追加写入 `<应用支持目录>/logs/dio.log`。
///
/// - 同时 `debugPrint` 到控制台，并异步追加到文件（不阻塞请求）。
/// - 写入按顺序串行化，避免并发请求交错写乱；多行先攒一批再落盘。
/// - 单文件超过 [maxFileBytes] 时轮转为 `dio.log.1`（只保留一份备份）。
/// - 初始化失败（例如单元测试里没有 path_provider 插件）时自动退化为
///   仅控制台输出，不影响业务请求。
class NetworkLogWriter {
  NetworkLogWriter._();

  /// 全局单例
  static final NetworkLogWriter instance = NetworkLogWriter._();

  /// 单个日志文件上限：5 MiB
  static const int maxFileBytes = 5 * 1024 * 1024;

  final List<String> _pending = [];
  Future<void>? _initFuture;
  Future<void> _writeChain = Future<void>.value();
  File? _file;
  bool _initialized = false;
  bool _flushScheduled = false;

  /// 当前日志文件路径（初始化完成后可用）
  String? get logFilePath => _file?.path;

  /// 应用启动时清空上一次会话的日志（含轮转备份），保证每次重启都是干净文件。
  ///
  /// 由 `main()` 在 debug 模式下 await 调用；初始化失败时退化为仅控制台输出。
  Future<void> clearOnStartup() async {
    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory(p.join(base.path, 'logs'));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final file = File(p.join(dir.path, 'dio.log'));
      final backup = File('${file.path}.1');
      if (await backup.exists()) {
        await backup.delete();
      }
      if (await file.exists()) {
        await file.delete();
      }
      _file = file;
      _initialized = true;
      debugPrint('[NetworkLog] 日志文件: ${file.path}');
    } catch (e) {
      _file = null;
      _initialized = true;
      debugPrint('NetworkLogWriter clear failed, console only: $e');
    }
  }

  /// 写入一行日志：控制台 + 异步落盘
  void write(String line) {
    final entry = '[${_formatTime(DateTime.now())}] $line';
    debugPrint(entry);
    _pending.add(entry);
    _scheduleFlush();
  }

  /// 等待缓冲区内的日志全部写完（调试/退出前可用）
  Future<void> flush() async {
    _scheduleFlush();
    await _writeChain;
  }

  void _scheduleFlush() {
    if (_flushScheduled) return;
    _flushScheduled = true;
    scheduleMicrotask(() {
      _flushScheduled = false;
      _writeChain = _writeChain.then((_) => _flush());
    });
  }

  Future<void> _flush() async {
    if (_pending.isEmpty) return;
    final batch = '${_pending.join('\n')}\n';
    _pending.clear();
    final file = await _resolveFile();
    if (file == null) return;
    try {
      await _rotateIfNeeded(file);
      await file.writeAsString(batch, mode: FileMode.append, flush: false);
    } catch (e) {
      debugPrint('NetworkLogWriter write failed: $e');
    }
  }

  Future<File?> _resolveFile() async {
    if (_initialized) return _file;
    _initFuture ??= _init();
    await _initFuture;
    return _file;
  }

  Future<void> _init() async {
    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory(p.join(base.path, 'logs'));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final file = File(p.join(dir.path, 'dio.log'));
      await _rotateIfNeeded(file);
      _file = file;
      debugPrint('[NetworkLog] 日志文件: ${file.path}');
    } catch (e) {
      // 没有 path_provider（如纯单测）时只保留控制台输出
      _file = null;
      debugPrint('NetworkLogWriter init failed, console only: $e');
    } finally {
      _initialized = true;
    }
  }

  Future<void> _rotateIfNeeded(File file) async {
    if (!await file.exists()) return;
    if (await file.length() <= maxFileBytes) return;
    final backup = File('${file.path}.1');
    if (await backup.exists()) {
      await backup.delete();
    }
    await file.rename(backup.path);
  }

  static String _formatTime(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    String three(int n) => n.toString().padLeft(3, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} '
        '${two(t.hour)}:${two(t.minute)}:${two(t.second)}.${three(t.millisecond)}';
  }
}
