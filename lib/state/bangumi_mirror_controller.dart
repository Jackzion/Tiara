import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movies/data/api/bangumi_endpoint.dart';
import 'package:movies/data/api/bangumi_mirror_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 设置页「数据源」区域的状态：镜像目录 + 本地探活结果。
///
/// 与端点选择分离：测试/刷新只改这里，不会触发 API service 重建。
@immutable
class BangumiMirrorState {
  const BangumiMirrorState({
    this.initialized = false,
    this.mirrors = const [],
    this.directoryUpdatedAt,
    this.directoryFetchedAt,
    this.directoryLoading = false,
    this.directoryError,
    this.directoryFromCache = false,
    this.tests = const {},
    this.testing = const {},
    this.testingAll = false,
  });

  /// 是否已从 prefs 恢复过一次缓存
  final bool initialized;

  /// 当前可用镜像（已过滤 active，按 recommended / weight 排序）
  final List<BangumiMirrorInfo> mirrors;

  /// 门户目录最近更新时间（meta.updatedAt）
  final DateTime? directoryUpdatedAt;

  /// 本机最近一次成功拉取目录的时间
  final DateTime? directoryFetchedAt;

  final bool directoryLoading;

  /// 最近一次拉取目录的失败原因；成功时为 null
  final String? directoryError;

  /// 当前列表是否来自本地缓存（尚未成功刷新）
  final bool directoryFromCache;

  /// 探活结果：key 为镜像 id，官方用 [bangumiOfficialProbeKey]
  final Map<String, BangumiMirrorTestResult> tests;

  /// 正在测试的 key 集合
  final Set<String> testing;

  final bool testingAll;

  static const Object _unset = Object();

  BangumiMirrorState copyWith({
    bool? initialized,
    List<BangumiMirrorInfo>? mirrors,
    Object? directoryUpdatedAt = _unset,
    Object? directoryFetchedAt = _unset,
    bool? directoryLoading,
    Object? directoryError = _unset,
    bool? directoryFromCache,
    Map<String, BangumiMirrorTestResult>? tests,
    Set<String>? testing,
    bool? testingAll,
  }) {
    return BangumiMirrorState(
      initialized: initialized ?? this.initialized,
      mirrors: mirrors ?? this.mirrors,
      directoryUpdatedAt: identical(directoryUpdatedAt, _unset)
          ? this.directoryUpdatedAt
          : directoryUpdatedAt as DateTime?,
      directoryFetchedAt: identical(directoryFetchedAt, _unset)
          ? this.directoryFetchedAt
          : directoryFetchedAt as DateTime?,
      directoryLoading: directoryLoading ?? this.directoryLoading,
      directoryError: identical(directoryError, _unset)
          ? this.directoryError
          : directoryError as String?,
      directoryFromCache: directoryFromCache ?? this.directoryFromCache,
      tests: tests ?? this.tests,
      testing: testing ?? this.testing,
      testingAll: testingAll ?? this.testingAll,
    );
  }
}

final bangumiMirrorControllerProvider =
    NotifierProvider<BangumiMirrorController, BangumiMirrorState>(
      BangumiMirrorController.new,
    );

/// 镜像目录 + 本地探活的控制器。
///
/// 只做轻量请求：目录拉取 1 个 GET（带 ETag，10 分钟 TTL），
/// 探活只测 `/v0/subjects/1` 与 `/p1/subjects/1/comments?limit=1`，
/// 全部并行、单项 5s 上限；结果持久化，重启后仍能看到上次状态与时间。
class BangumiMirrorController extends Notifier<BangumiMirrorState> {
  final BangumiMirrorApi _api = BangumiMirrorApi();

  String? _etag;

  @override
  BangumiMirrorState build() => const BangumiMirrorState();

  /// 设置页挂载时调用：恢复缓存；目录缺失或过期时静默刷新一次
  Future<void> ensureLoaded() async {
    if (state.initialized) return;
    state = state.copyWith(initialized: true);
    await _restoreCache();
    if (!ref.mounted) return;
    final fetchedAt = state.directoryFetchedAt;
    final stale =
        fetchedAt == null ||
        DateTime.now().difference(fetchedAt) >= bangumiMirrorDirectoryTtl;
    if (stale) {
      unawaited(refreshDirectory());
    }
  }

  /// 拉取镜像目录；[force] 为 false 时 10 分钟内不重复请求
  Future<void> refreshDirectory({bool force = false}) async {
    if (state.directoryLoading) return;
    final fetchedAt = state.directoryFetchedAt;
    if (!force &&
        fetchedAt != null &&
        DateTime.now().difference(fetchedAt) < bangumiMirrorDirectoryTtl) {
      return;
    }
    state = state.copyWith(directoryLoading: true, directoryError: null);
    final outcome = await _api.fetchMirrors(etag: _etag);
    if (!ref.mounted) return;
    if (outcome.notModified) {
      final now = DateTime.now();
      _etag = outcome.etag ?? _etag;
      state = state.copyWith(
        directoryLoading: false,
        directoryFetchedAt: now,
        directoryFromCache: false,
        directoryError: null,
      );
      await _persistDirectory();
      return;
    }
    final snapshot = outcome.snapshot;
    if (snapshot != null) {
      _etag = outcome.etag;
      state = state.copyWith(
        directoryLoading: false,
        mirrors: snapshot.mirrors,
        directoryUpdatedAt: snapshot.updatedAt,
        directoryFetchedAt: snapshot.fetchedAt,
        directoryFromCache: false,
        directoryError: null,
      );
      await _persistDirectory();
      return;
    }
    state = state.copyWith(
      directoryLoading: false,
      directoryError: outcome.error ?? '镜像目录请求失败',
    );
  }

  /// 测试官方直连（v0 + Next 并行）
  Future<void> testOfficial() {
    return _runTest(
      bangumiOfficialProbeKey,
      () => _api.probeEndpoints(
        v0Url: bangumiOfficialV0Url,
        nextUrl: bangumiOfficialNextUrl,
      ),
    );
  }

  /// 测试单个镜像（只测它支持的子服务）
  Future<void> testMirror(BangumiMirrorInfo mirror) {
    if (!mirror.usable) return Future.value();
    return _runTest(
      mirror.id,
      () => _api.probeEndpoints(
        v0Url: mirror.v0Url,
        nextUrl: mirror.nextUrl,
      ),
    );
  }

  /// 刷新目录并并行测试官方 + 全部可用镜像
  Future<void> testAll() async {
    if (state.testingAll) return;
    state = state.copyWith(testingAll: true);
    try {
      // 官方直连不依赖目录，和目录刷新并行；镜像测试等目录结果再一起并行
      final refreshFuture = refreshDirectory(force: true);
      final officialFuture = testOfficial();
      await refreshFuture;
      if (!ref.mounted) return;
      await Future.wait([
        officialFuture,
        for (final mirror in state.mirrors.where((m) => m.usable))
          testMirror(mirror),
      ]);
    } finally {
      if (ref.mounted) {
        state = state.copyWith(testingAll: false);
      }
    }
  }

  Future<void> _runTest(
    String key,
    Future<BangumiMirrorTestResult> Function() run,
  ) async {
    if (state.testing.contains(key)) return;
    state = state.copyWith(testing: {...state.testing, key});
    try {
      final result = await run();
      if (!ref.mounted) return;
      state = state.copyWith(
        tests: {...state.tests, key: result},
        testing: {...state.testing}..remove(key),
      );
      await _persistProbes();
    } catch (_) {
      if (!ref.mounted) return;
      state = state.copyWith(testing: {...state.testing}..remove(key));
    }
  }

  Future<void> _restoreCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawDirectory = prefs.getString(bangumiMirrorDirectoryPrefsKey);
      if (rawDirectory != null && rawDirectory.isNotEmpty) {
        final decoded = jsonDecode(rawDirectory);
        if (decoded is Map) {
          final map = Map<String, dynamic>.from(decoded);
          final mirrorsRaw = map['mirrors'];
          final fetchedAt = DateTime.tryParse('${map['fetchedAt'] ?? ''}');
          final updatedAt = DateTime.tryParse('${map['updatedAt'] ?? ''}');
          final snapshot = BangumiMirrorSnapshot.fromJson(
            {
              'mirrors': mirrorsRaw is List ? mirrorsRaw : const [],
              'meta': {
                'updatedAt': updatedAt?.toUtc().toIso8601String(),
              },
            },
            fetchedAt: fetchedAt,
          );
          _etag = map['etag'] is String ? map['etag'] as String : null;
          state = state.copyWith(
            mirrors: snapshot.mirrors,
            directoryUpdatedAt: updatedAt ?? snapshot.updatedAt,
            directoryFetchedAt: fetchedAt,
            directoryFromCache: true,
          );
        }
      }
      final rawProbes = prefs.getString(bangumiMirrorProbePrefsKey);
      final tests = BangumiMirrorTestResult.decodeMap(rawProbes);
      if (tests.isNotEmpty) {
        state = state.copyWith(tests: tests);
      }
    } catch (_) {
      // 缓存损坏：当作没有缓存，等待刷新
    }
  }

  Future<void> _persistDirectory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = jsonEncode({
        'etag': _etag,
        'fetchedAt': state.directoryFetchedAt?.toUtc().toIso8601String(),
        'updatedAt': state.directoryUpdatedAt?.toUtc().toIso8601String(),
        'mirrors': [for (final mirror in state.mirrors) mirror.toJson()],
      });
      await prefs.setString(bangumiMirrorDirectoryPrefsKey, payload);
    } catch (_) {
      // 缓存写失败不影响本次展示
    }
  }

  Future<void> _persistProbes() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        bangumiMirrorProbePrefsKey,
        BangumiMirrorTestResult.encodeMap(state.tests),
      );
    } catch (_) {
      // 缓存写失败不影响本次展示
    }
  }
}
