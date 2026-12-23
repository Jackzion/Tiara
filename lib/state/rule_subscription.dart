import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movies/providers.dart';
import 'package:movies/services/rules/rule_subscription_service.dart';

/// 规则订阅状态在 prefs 里的键（JSON）
const String ruleSubscriptionPrefsKey = 'rule_subscription';

/// 规则订阅状态：订阅源 + 最近一次扫描结果 + 进行中的扫描进度
class RuleSubscriptionState {
  const RuleSubscriptionState({
    this.url,
    this.lastSyncedAt,
    this.ruleCount = 0,
    this.discardedCount = 0,
    this.ownedNames = const <String>{},
    this.syncing = false,
    this.progressDone = 0,
    this.progressTotal = 0,
    this.progressLabel,
    this.error,
  });

  /// 已订阅的 GitHub 仓库链接（规范化）；null / 空 = 未订阅
  final String? url;

  /// 最近一次扫描完成时间
  final DateTime? lastSyncedAt;

  /// 最近一次扫描写入的规则条数
  final int ruleCount;

  /// 最近一次扫描被舍弃的条目数（格式不合规 / 下载失败）
  final int discardedCount;

  /// 来自订阅的规则名（小写 nameKey）：刷新时清理下架规则、UI 打标用
  final Set<String> ownedNames;

  /// 是否正在扫描（读取目录 / 下载 JSON）
  final bool syncing;

  /// 扫描进度（已处理数 / 总数）
  final int progressDone;
  final int progressTotal;

  /// 进度阶段文案（如「扫描仓库规则」/「测试规则连通性」）；null = 默认
  final String? progressLabel;

  /// 最近一次订阅 / 刷新失败的原因（成功后清空）
  final String? error;

  bool get subscribed => url != null && url!.isNotEmpty;

  double? get progress =>
      progressTotal > 0 ? (progressDone / progressTotal).clamp(0, 1) : null;

  RuleSubscriptionState copyWith({
    String? url,
    DateTime? lastSyncedAt,
    int? ruleCount,
    int? discardedCount,
    Set<String>? ownedNames,
    bool? syncing,
    int? progressDone,
    int? progressTotal,
    String? progressLabel,
    bool clearProgressLabel = false,
    String? error,
    bool clearError = false,
  }) {
    return RuleSubscriptionState(
      url: url ?? this.url,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      ruleCount: ruleCount ?? this.ruleCount,
      discardedCount: discardedCount ?? this.discardedCount,
      ownedNames: ownedNames ?? this.ownedNames,
      syncing: syncing ?? this.syncing,
      progressDone: progressDone ?? this.progressDone,
      progressTotal: progressTotal ?? this.progressTotal,
      progressLabel: clearProgressLabel
          ? null
          : (progressLabel ?? this.progressLabel),
      error: clearError ? null : (error ?? this.error),
    );
  }

  /// 只持久化「订阅结果」，不存进行中的进度 / 瞬时错误
  Map<String, dynamic> toJson() => <String, dynamic>{
    'url': url,
    'lastSyncedAt': lastSyncedAt?.toIso8601String(),
    'ruleCount': ruleCount,
    'discardedCount': discardedCount,
    'ownedNames': ownedNames.toList(),
  };

  factory RuleSubscriptionState.fromJson(Map<String, dynamic> json) {
    final rawNames = json['ownedNames'];
    return RuleSubscriptionState(
      url: json['url'] as String?,
      lastSyncedAt: DateTime.tryParse(json['lastSyncedAt'] as String? ?? ''),
      ruleCount: (json['ruleCount'] as num?)?.toInt() ?? 0,
      discardedCount: (json['discardedCount'] as num?)?.toInt() ?? 0,
      ownedNames: rawNames is List
          ? rawNames.map((e) => e.toString()).toSet()
          : const <String>{},
    );
  }
}

/// 解析 prefs 里存的订阅状态；缺省 / 损坏回退未订阅
RuleSubscriptionState parseRuleSubscriptionState(String? raw) {
  if (raw == null || raw.trim().isEmpty) {
    return const RuleSubscriptionState();
  }
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return const RuleSubscriptionState();
    return RuleSubscriptionState.fromJson(Map<String, dynamic>.from(decoded));
  } catch (_) {
    return const RuleSubscriptionState();
  }
}

/// 启动时从 prefs 读到的初始值（`main()` 里 override）
final ruleSubscriptionSeedProvider = Provider<RuleSubscriptionState>(
  (ref) => const RuleSubscriptionState(),
);

/// 订阅扫描服务（连通性测试复用全局规则引擎）
final ruleSubscriptionServiceProvider = Provider<RuleSubscriptionService>(
  (ref) => RuleSubscriptionService(engine: ref.read(ruleEngineProvider)),
);

/// 规则订阅：设置页「规则管理」里订阅 / 手动刷新 / 取消订阅。
///
/// 纪律：只有 [subscribe]（首次订阅或换源）与 [refresh]（手动刷新）会扫描仓库；
/// 启动、打开弹窗等平时路径都不触发网络扫描。
final ruleSubscriptionProvider =
    NotifierProvider<RuleSubscriptionNotifier, RuleSubscriptionState>(
      RuleSubscriptionNotifier.new,
    );

class RuleSubscriptionNotifier extends Notifier<RuleSubscriptionState> {
  @override
  RuleSubscriptionState build() => ref.watch(ruleSubscriptionSeedProvider);

  /// 订阅（或换源）：扫描仓库 → 有效规则合并入库 → 清理上次订阅里已下架的规则。
  /// 返回 true 表示扫描成功并已更新订阅状态。
  Future<bool> subscribe(String input) async {
    final before = state;
    if (before.syncing) return false;
    final repoRef = parseGithubRepoUrl(input);
    if (repoRef == null) {
      state = before.copyWith(
        error: '请输入 GitHub 仓库链接，例如 https://github.com/Predidit/KazumiRules',
      );
      return false;
    }
    state = before.copyWith(
      syncing: true,
      progressDone: 0,
      progressTotal: 0,
      progressLabel: '读取仓库目录',
      clearError: true,
    );
    try {
      final service = ref.read(ruleSubscriptionServiceProvider);
      final result = await service.scan(
        repoRef,
        onProgress: (done, total) {
          if (!ref.mounted) return;
          state = state.copyWith(
            progressDone: done,
            progressTotal: total,
            progressLabel: '扫描仓库规则',
          );
        },
        onValidateProgress: (done, total) {
          if (!ref.mounted) return;
          state = state.copyWith(
            progressDone: done,
            progressTotal: total,
            progressLabel: '测试规则连通性',
          );
        },
      );
      if (!ref.mounted) return false;
      if (result.rules.isEmpty) {
        state = before.copyWith(
          syncing: false,
          progressDone: 0,
          progressTotal: 0,
          clearProgressLabel: true,
          error: result.failures.isEmpty
              ? '仓库里没有找到规则 JSON'
              : '没有可用规则（已舍弃 ${result.failures.length} 条）',
        );
        return false;
      }

      final repo = await ref.read(rulesRepositoryProvider.future);
      final newOwned = result.rules.map((r) => r.nameKey).toSet();
      // 上次订阅里有、这次没有的规则（上游下架 / 变成非法）→ 清掉
      await repo.removeByNames(before.ownedNames.difference(newOwned));
      await repo.mergeRules(result.rules, failures: result.failures);
      if (!ref.mounted) return true;

      final next = before.copyWith(
        url: repoRef.canonicalUrl,
        lastSyncedAt: DateTime.now(),
        ruleCount: result.rules.length,
        discardedCount: result.failures.length,
        ownedNames: newOwned,
        syncing: false,
        progressDone: 0,
        progressTotal: 0,
        clearProgressLabel: true,
        clearError: true,
      );
      state = next;
      await _persist(next);
      return true;
    } on RuleSubscriptionException catch (e) {
      if (ref.mounted) {
        state = before.copyWith(
          syncing: false,
          progressDone: 0,
          progressTotal: 0,
          clearProgressLabel: true,
          error: e.message,
        );
      }
      return false;
    } catch (e) {
      if (ref.mounted) {
        state = before.copyWith(
          syncing: false,
          progressDone: 0,
          progressTotal: 0,
          clearProgressLabel: true,
          error: '订阅失败：$e',
        );
      }
      return false;
    }
  }

  /// 手动刷新当前订阅（唯一的重复扫描入口）
  Future<bool> refresh() {
    final url = state.url;
    if (url == null || url.isEmpty) return Future.value(false);
    return subscribe(url);
  }

  /// 取消订阅：移除来自订阅的规则，清空订阅状态（手动导入的规则保留）
  Future<void> unsubscribe() async {
    if (state.syncing) return;
    final owned = state.ownedNames;
    if (owned.isNotEmpty) {
      try {
        final repo = await ref.read(rulesRepositoryProvider.future);
        await repo.removeByNames(owned);
      } catch (_) {
        // 清理失败也继续清空订阅状态，下次订阅会覆盖同名规则
      }
    }
    if (!ref.mounted) return;
    const cleared = RuleSubscriptionState();
    state = cleared;
    await _persist(cleared);
  }

  Future<void> _persist(RuleSubscriptionState next) async {
    try {
      final prefs = await ref.read(prefsProvider.future);
      if (!next.subscribed) {
        await prefs.remove(ruleSubscriptionPrefsKey);
        return;
      }
      await prefs.setString(
        ruleSubscriptionPrefsKey,
        jsonEncode(next.toJson()),
      );
    } catch (_) {
      // 持久化失败不影响本次订阅结果
    }
  }
}
