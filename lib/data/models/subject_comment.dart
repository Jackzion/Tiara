/// Bangumi 条目短评数据模型
/// 数据来源：`GET https://next.bgm.tv/p1/subjects/{id}/comments`（Next API）。
/// 响应形如 `{ list|data: [...], total }`，两个列表键都兼容（参考 Kazumi
/// comment_response.dart）；单条含 `user` / `rate`(0-10) / `comment` / `updatedAt`。
library;

/// 短评作者
class CommentUser {
  const CommentUser({
    required this.id,
    this.nickname = '',
    this.avatarUrl = '',
  });

  /// 用户 ID
  final int id;

  /// 昵称
  final String nickname;

  /// 头像 URL（avatar.large → medium → small 依次回退）
  final String avatarUrl;

  /// 从 p1 用户对象构造
  factory CommentUser.fromBangumi(Map<String, dynamic> json) {
    final avatar = json['avatar'] as Map<String, dynamic>?;
    return CommentUser(
      id: json['id'] as int? ?? 0,
      nickname: (json['nickname'] as String?) ?? '',
      avatarUrl: avatar == null
          ? ''
          : ['large', 'medium', 'small']
              .map((size) => (avatar[size] as String?) ?? '')
              .firstWhere((url) => url.isNotEmpty, orElse: () => ''),
    );
  }
}

/// 一条短评
class SubjectComment {
  const SubjectComment({
    required this.user,
    this.rate = 0,
    this.comment = '',
    this.updatedAt,
  });

  /// 作者
  final CommentUser user;

  /// 评分（0-10，0 表示未评分）
  final int rate;

  /// 正文（含少量 BBCode 标记，一期按纯文本渲染）
  final String comment;

  /// 更新时间（秒级时间戳 → 本地时间）
  final DateTime? updatedAt;

  /// 「已评分」语义：rate > 0
  bool get hasRate => rate > 0;

  /// 从 p1 短评条目构造（updatedAt 为秒级时间戳）
  factory SubjectComment.fromBangumi(Map<String, dynamic> json) {
    final user = json['user'];
    final updatedAt = json['updatedAt'] ?? json['updated_at'];
    return SubjectComment(
      user: user is Map<String, dynamic>
          ? CommentUser.fromBangumi(user)
          : const CommentUser(id: 0),
      rate: json['rate'] as int? ?? 0,
      comment: (json['comment'] as String?) ?? '',
      updatedAt: updatedAt is num
          ? DateTime.fromMillisecondsSinceEpoch(updatedAt.toInt() * 1000)
          : null,
    );
  }
}

/// 一页短评
class SubjectCommentPage {
  const SubjectCommentPage({this.items = const [], this.total = 0});

  /// 本页条目
  final List<SubjectComment> items;

  /// 服务端统计的总条数
  final int total;

  /// 从 p1 分页响应构造（列表键兼容 `list` / `data`）
  factory SubjectCommentPage.fromBangumi(Map<String, dynamic> json) {
    final raw = (json['list'] ?? json['data']) as List<dynamic>?;
    final items = <SubjectComment>[];
    for (final entry in raw ?? const []) {
      if (entry is Map<String, dynamic>) {
        items.add(SubjectComment.fromBangumi(entry));
      }
    }
    return SubjectCommentPage(
      items: items,
      total: (json['total'] as num?)?.toInt() ?? items.length,
    );
  }
}
