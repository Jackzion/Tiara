import 'package:dio/dio.dart';
import 'package:movies/data/api/bangumi_endpoint.dart';
import 'package:movies/data/api/bangumi_host_client.dart';
import 'package:movies/data/api/request_throttle.dart';
import 'package:movies/data/api/retry_interceptor.dart';
import 'package:movies/data/api/logging_interceptor.dart';

/// Bangumi Next API 基础地址（官方直连）
/// v0（api.bgm.tv，见 bgumi_v0.yaml）没有 comments 端点；条目短评等
/// 社区数据在 Next API（next.bgm.tv / p1），Kazumi 同款用法。
const String bangumiNextApiUrl = bangumiOfficialNextUrl;

/// Bangumi Next API 服务
/// 提供条目短评、角色吐槽等 v0 缺失的社区数据。
///
/// 网络韧性：按 [hosts] 顺序逐跳尝试（设置里选中镜像时为「镜像 → 官方」，
/// 默认只有官方 next.bgm.tv）；镜像跳短超时单次尝试，官方跳保留退避重试。
/// 网关「HTTP 200 + 错误信封」视为失败继续换主机，绝不静默返回空列表。
class BangumiNextApiService {
  /// 构造函数，初始化 Dio
  BangumiNextApiService({List<String>? hosts})
    : hosts = BangumiHostClient.normalizeHosts(
        hosts ?? const [bangumiOfficialNextUrl],
      ) {
    dio = Dio(
      BaseOptions(
        baseUrl: this.hosts.first,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 30),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          'User-Agent': 'movies-app/1.0',
        },
      ),
    );

    // 计时拦截器：所有请求自动打印耗时
    dio.interceptors.add(LoggingInterceptor(tag: 'BangumiNext'));
    // 同一主机瞬时 502/超时：先退避重试 2 次，再交回主机兜底
    dio.interceptors.add(RetryInterceptor(dio));

    _client = BangumiHostClient(
      tag: 'BangumiNext',
      hosts: this.hosts,
      officialHosts: const {bangumiOfficialNextUrl},
      throttle: throttle,
      officialDio: dio,
      invalidResponse: _isInvalidResponse,
    );
  }

  /// 候选主机链（镜像在前、官方在链尾）
  final List<String> hosts;

  /// 官方 Dio 实例（带计时 + 退避重试）
  late final Dio dio;

  /// 请求节流器（Bangumi 有速率限制）
  final RequestThrottle throttle = RequestThrottle();

  late final BangumiHostClient _client;

  /// 获取条目短评（分页）
  /// 响应：`{ list|data: [...], total }`，单条含 user / rate / comment / updatedAt
  Future<Response> getSubjectComments(
    int id, {
    int limit = 20,
    int offset = 0,
  }) {
    return _client.get(
      '/p1/subjects/$id/comments',
      queryParameters: {'limit': limit, 'offset': offset},
    );
  }

  /// 获取角色吐槽（服务端未开放 limit/offset，一次返回全量）
  Future<Response> getCharacterComments(int id) {
    return _client.get('/p1/characters/$id/comments');
  }

  /// 浏览条目（分类页「热度」排序）。
  /// [sort] 支持 rank / trends / collects / date / title；trends = 近 30 天热度。
  /// [cat] 为平台分类 id（动画 TV=1、书籍漫画=1001、小说=1002 等）。
  /// [tagsCat] 为 meta（公共标签，默认）或 subject（用户标签）。
  ///
  /// 注意：`/p1/subjects` 是 Next 专属路由，官方 api.bgm.tv 会返回 404 错误信封；
  /// 候选链只包含 next 上游（next 镜像 + next.bgm.tv），不会落到 api.bgm.tv。
  Future<Response> browseSubjects({
    required int type,
    required String sort,
    int page = 1,
    int? cat,
    List<String>? tags,
    String? tagsCat,
  }) {
    final query = <String, dynamic>{'type': type, 'sort': sort, 'page': page};
    if (cat != null) query['cat'] = cat;
    if (tags != null && tags.isNotEmpty) query['tags'] = tags;
    if (tagsCat != null) query['tagsCat'] = tagsCat;
    return _client.get('/p1/subjects', queryParameters: query);
  }

  /// Next 响应只接受 JSON 对象/数组，且不能是网关错误信封
  static bool _isInvalidResponse(Response<dynamic> response) {
    final data = response.data;
    if (data is! Map && data is! List) return true;
    return _isErrorEnvelope(data);
  }

  /// 网关错误信封：`{request, code, error}`（HTTP 状态仍是 200）
  static bool _isErrorEnvelope(Object? data) =>
      data is Map &&
      data['error'] != null &&
      data['code'] != null &&
      data['list'] == null &&
      data['data'] == null;
}
