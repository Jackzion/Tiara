import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:movies/data/api/logging_interceptor.dart';
import 'package:movies/data/models/source_rule.dart';
import 'package:movies/network/rule_engine.dart';
import 'package:movies/utils/rule_import_parser.dart';

/// 规则连通性测试的固定关键词：拿它真搜一次，报错就说明规则不可用
const String ruleConnectivityTestKeyword = '学生会';

/// 用固定关键词实测一条规则：按规则发一次搜索请求，只看 HTTP 响应是否成功。
/// 成功（2xx）返回 null；失败返回原因文案（如「HTTP 404」「连接失败」）。
Future<String?> testRuleConnectivity(
  SourceRule rule,
  RuleEngine engine, {
  String keyword = ruleConnectivityTestKeyword,
}) {
  return engine.probeSearch(rule, keyword);
}

/// GitHub 仓库定位（规则订阅源）
class GithubRepoRef {
  const GithubRepoRef({
    required this.owner,
    required this.repo,
    this.branch,
    this.path,
  });

  final String owner;
  final String repo;

  /// 可选分支（`/tree/<branch>` 形态）；null = 仓库默认分支
  final String? branch;

  /// 可选仓库内子目录（`/tree/<branch>/sub/dir`）
  final String? path;

  String get slug => '$owner/$repo';

  /// 规范化后的仓库主页链接（持久化 / 展示用）
  String get canonicalUrl => 'https://github.com/$owner/$repo';

  /// GitHub contents API 地址
  Uri contentsApiUri() {
    final buffer = StringBuffer(
      'https://api.github.com/repos/$owner/$repo/contents',
    );
    if (path != null && path!.isNotEmpty) buffer.write('/$path');
    final uri = Uri.parse(buffer.toString());
    final query = <String, String>{};
    if (branch != null && branch!.isNotEmpty) query['ref'] = branch!;
    return query.isEmpty ? uri : uri.replace(queryParameters: query);
  }

  @override
  bool operator ==(Object other) =>
      other is GithubRepoRef &&
      other.owner.toLowerCase() == owner.toLowerCase() &&
      other.repo.toLowerCase() == repo.toLowerCase() &&
      other.branch == branch &&
      other.path == path;

  @override
  int get hashCode =>
      Object.hash(owner.toLowerCase(), repo.toLowerCase(), branch, path);

  @override
  String toString() =>
      'GithubRepoRef($slug'
      '${branch != null ? '@$branch' : ''}'
      '${path != null ? '/$path' : ''})';
}

/// 解析用户输入的 GitHub 仓库链接；不是 github 仓库地址返回 null。
///
/// 支持：
/// - `https://github.com/owner/repo`（末尾斜杠 / `.git` 后缀均可）
/// - `https://github.com/owner/repo/tree/<branch>[/子目录]`
/// - 省略协议的 `github.com/owner/repo`
GithubRepoRef? parseGithubRepoUrl(String input) {
  var raw = input.trim();
  if (raw.isEmpty) return null;
  if (!raw.contains('://')) raw = 'https://$raw';
  final Uri uri;
  try {
    uri = Uri.parse(raw);
  } catch (_) {
    return null;
  }
  final host = uri.host.toLowerCase();
  if (host != 'github.com' && host != 'www.github.com') return null;
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segments.length < 2) return null;
  final owner = segments[0];
  var repo = segments[1];
  if (repo.endsWith('.git')) repo = repo.substring(0, repo.length - 4);
  if (owner.isEmpty || repo.isEmpty) return null;
  if (segments.length == 2) {
    return GithubRepoRef(owner: owner, repo: repo);
  }
  // 只接受 /tree/<branch>[/子目录]，其余路径（issues / blob 等）不是订阅源
  if (segments.length >= 4 && segments[2] == 'tree') {
    return GithubRepoRef(
      owner: owner,
      repo: repo,
      branch: segments[3],
      path: segments.length > 4 ? segments.sublist(4).join('/') : null,
    );
  }
  return null;
}

/// 仓库目录里的一个规则 JSON 文件
class RuleRepoFile {
  const RuleRepoFile({required this.name, required this.downloadUrl});

  final String name;
  final String downloadUrl;
}

/// 从 GitHub contents API 响应里筛出规则 JSON 文件：
/// 只取顶层普通文件、扩展名 `.json`；跳过 `index.json`（KazumiRules 的元数据清单）。
List<RuleRepoFile> parseGithubContents(dynamic data) {
  if (data is! List) return const [];
  final files = <RuleRepoFile>[];
  for (final item in data) {
    if (item is! Map) continue;
    if (item['type'] != 'file') continue;
    final name = item['name']?.toString() ?? '';
    final lower = name.toLowerCase();
    if (!lower.endsWith('.json') || lower == 'index.json') continue;
    final downloadUrl = item['download_url']?.toString();
    if (downloadUrl == null || downloadUrl.isEmpty) continue;
    files.add(RuleRepoFile(name: name, downloadUrl: downloadUrl));
  }
  return files;
}

/// 订阅扫描结果：有效规则 + 被舍弃的原因（按文件归因）
class RuleScanResult {
  const RuleScanResult({
    required this.rules,
    required this.failures,
    required this.fileCount,
  });

  final List<SourceRule> rules;
  final List<String> failures;

  /// 仓库里扫描到的 JSON 文件数（不含 index.json）
  final int fileCount;
}

/// 订阅源请求 / 解析失败（message 可直接展示给用户）
class RuleSubscriptionException implements Exception {
  const RuleSubscriptionException(this.message);

  final String message;

  @override
  String toString() => 'RuleSubscriptionException($message)';
}

/// 规则订阅扫描服务：GitHub 仓库 → 目录 → 逐个 JSON 下载解析校验。
///
/// 只做「扫描」这一件事，不碰持久化；调用方（RuleSubscriptionNotifier）
/// 决定何时调用（首次订阅 / 手动刷新）。
class RuleSubscriptionService {
  RuleSubscriptionService({Dio? dio, RuleEngine? engine})
    : _dio =
          dio ??
          (Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              sendTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 20),
              headers: const {
                'User-Agent': 'Tiara/1.0',
                'Accept': 'application/vnd.github+json',
              },
            ),
          )..interceptors.add(LoggingInterceptor(tag: 'RuleSub'))),
      _engine = engine ?? RuleEngine();

  final Dio _dio;

  /// 连通性测试用的规则引擎（与选源面板同一套搜索实现）
  final RuleEngine _engine;

  /// 并发下载上限：避免一次把连接打满被限流
  static const int _concurrency = 8;

  /// 扫描仓库内所有规则 JSON。
  ///
  /// 校验两关：① 格式（解析 + validate）；② 连通性（固定关键词「学生会」发一次搜索请求，看 HTTP 是否 2xx）。
  /// 任一关失败都记入 [RuleScanResult.failures] 并舍弃，不中断整体；
  /// 目录请求失败抛 [RuleSubscriptionException]。
  Future<RuleScanResult> scan(
    GithubRepoRef ref, {
    void Function(int done, int total)? onProgress,
    void Function(int done, int total)? onValidateProgress,
  }) async {
    final listing = await _fetchListing(ref);
    final total = listing.length;
    onProgress?.call(0, total);
    if (total == 0) {
      return const RuleScanResult(rules: [], failures: [], fileCount: 0);
    }

    // 同名规则后者覆盖（保持插入顺序）
    final parsedByName = <String, SourceRule>{};
    final failures = <String>[];
    var done = 0;
    var next = 0;

    Future<void> worker() async {
      while (true) {
        final index = next++;
        if (index >= total) return;
        final file = listing[index];
        try {
          final content = await _fetchText(file.downloadUrl);
          final parsed = RuleImportParser.parse(content);
          for (final failure in parsed.failures) {
            failures.add('${file.name}：$failure');
          }
          for (final rule in parsed.rules) {
            parsedByName[rule.nameKey] = rule;
          }
        } catch (e) {
          failures.add('${file.name}：下载失败');
        }
        done++;
        onProgress?.call(done, total);
      }
    }

    await Future.wait([
      for (var i = 0; i < _concurrency && i < total; i++) worker(),
    ]);

    // 第二关：连通性测试（固定关键词「学生会」实测搜索，报错即舍弃）
    final candidates = parsedByName.values.toList(growable: false);
    final reachable = await _filterReachable(
      candidates,
      failures,
      onProgress: onValidateProgress,
    );

    return RuleScanResult(
      rules: reachable,
      failures: failures,
      fileCount: total,
    );
  }

  /// 逐条用固定关键词实测搜索；失败规则写入 [failures] 并丢弃
  Future<List<SourceRule>> _filterReachable(
    List<SourceRule> rules,
    List<String> failures, {
    void Function(int done, int total)? onProgress,
  }) async {
    final total = rules.length;
    onProgress?.call(0, total);
    if (total == 0) return const [];

    final kept = <SourceRule>[];
    var done = 0;
    var next = 0;

    Future<void> worker() async {
      while (true) {
        final index = next++;
        if (index >= total) return;
        final rule = rules[index];
        final error = await testRuleConnectivity(rule, _engine);
        if (error == null) {
          kept.add(rule);
        } else {
          failures.add('${rule.name}：$error');
        }
        done++;
        onProgress?.call(done, total);
      }
    }

    await Future.wait([
      for (var i = 0; i < _concurrency && i < total; i++) worker(),
    ]);

    // 并发完成顺序不稳定：按原顺序返回，保证规则列表顺序可复现
    final order = {for (var i = 0; i < rules.length; i++) rules[i].nameKey: i};
    kept.sort((a, b) => order[a.nameKey]!.compareTo(order[b.nameKey]!));
    return kept;
  }

  Future<List<RuleRepoFile>> _fetchListing(GithubRepoRef ref) async {
    try {
      final res = await _dio.get<dynamic>(
        ref.contentsApiUri().toString(),
        options: Options(responseType: ResponseType.plain),
      );
      final raw = res.data;
      final data = raw is String ? jsonDecode(raw) : raw;
      if (data is! List) {
        throw const RuleSubscriptionException('仓库目录响应异常，请确认链接指向仓库根目录');
      }
      return parseGithubContents(data);
    } on RuleSubscriptionException {
      rethrow;
    } on DioException catch (e) {
      throw RuleSubscriptionException(describeGithubError(e));
    } on FormatException {
      throw const RuleSubscriptionException('仓库目录响应异常，请确认链接指向仓库根目录');
    } catch (e) {
      throw RuleSubscriptionException('读取仓库目录失败：$e');
    }
  }

  Future<String> _fetchText(String url) async {
    final res = await _dio.get<String>(
      url,
      options: Options(
        responseType: ResponseType.plain,
        headers: const {'cache-time': 'no'}, // 绕开缓存拿最新规则
      ),
    );
    return res.data ?? '';
  }

  /// 把 Dio 异常翻译成可读文案
  static String describeGithubError(DioException e) {
    final status = e.response?.statusCode;
    if (status == 404) return '仓库不存在或无法访问';
    if (status == 403 || status == 429) return 'GitHub 接口限流，请稍后再试';
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return '网络超时，请检查网络后重试';
      case DioExceptionType.connectionError:
        return '网络连接失败，请检查网络';
      default:
        return '请求失败${status != null ? '（HTTP $status）' : ''}';
    }
  }
}
