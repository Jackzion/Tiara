/// 写入「续看/续读」所需字段。
///
/// 只包含离线拿不到、又不想再回源的信息；评分/简介/banner 由 bangumi 现取。
class LibraryPlayUpdate {
  const LibraryPlayUpdate({
    required this.uid,
    required this.type,
    required this.title,
    this.bangumiId,
    this.posterUrl,
    this.sourceKey,
    this.remoteId,
    this.detailUrl,
    this.ruleJson,
    this.roadsJson,
    this.playParamsJson,
    this.lastRoadIndex = 0,
    this.lastEpisode,
    this.lastEpisodeUrl,
    this.lastUnitId,
    this.lastUnitTitle,
  });

  /// 记录键 = bangumiId 的纯数字串（动画/漫画/小说共用一条）
  final String uid;

  /// 条目类型：直接存 details.type（'TV'/'剧场版'/'漫画'/'小说'…）
  final String? type;

  final String title;
  final int? bangumiId;
  final String? posterUrl;

  final String? sourceKey;
  final String? remoteId;
  final String? detailUrl;
  final String? ruleJson;
  final String? roadsJson;
  final String? playParamsJson;

  final int lastRoadIndex;
  final int? lastEpisode;
  final String? lastEpisodeUrl;
  final String? lastUnitId;
  final String? lastUnitTitle;
}

/// 追更检查结果（写回书库行的 5 个 raw 列）。
///
/// - [latestUnitCount]：源里最新总数（番=已播话数 / 漫画=话数 / 小说=章数）
/// - [latestUnitId]/[latestUnitTitle]：源里最新一话/章的 id 与名字
/// - [checkedAt]：本次检查时间（防重复、算活性窗口）
/// - [updatedAt]：本次若发现更新才写（活性窗口靠它判断"还在连载"）
class LibraryFollowState {
  const LibraryFollowState({
    required this.uid,
    this.latestUnitCount,
    this.latestUnitId,
    this.latestUnitTitle,
    required this.checkedAt,
    this.updatedAt,
  });

  final String uid;
  final int? latestUnitCount;
  final String? latestUnitId;
  final String? latestUnitTitle;
  final DateTime checkedAt;
  final DateTime? updatedAt;
}

/// 「继续观看」列表的一行：足够直接进入 video_page / comic_reader。
class LibraryResume {
  const LibraryResume({
    required this.id,
    required this.uid,
    required this.type,
    required this.title,
    required this.updatedAt,
    this.bangumiId,
    this.posterUrl,
    this.sourceKey,
    this.remoteId,
    this.detailUrl,
    this.ruleJson,
    this.roadsJson,
    this.playParamsJson,
    this.lastRoadIndex = 0,
    this.lastEpisode,
    this.lastEpisodeUrl,
    this.lastUnitId,
    this.lastUnitTitle,
    this.favorite = false,
    this.latestUnitCount,
    this.latestUnitId,
    this.latestUnitTitle,
    this.followCheckedAt,
    this.followUpdatedAt,
  });

  final int id;
  final String uid;

  /// 条目类型：直接存 details.type（'TV'/'剧场版'/'漫画'/'小说'…）
  final String? type;
  final String title;
  final DateTime updatedAt;

  final int? bangumiId;
  final String? posterUrl;

  final String? sourceKey;
  final String? remoteId;
  final String? detailUrl;
  final String? ruleJson;
  final String? roadsJson;
  final String? playParamsJson;

  final int lastRoadIndex;
  final int? lastEpisode;
  final String? lastEpisodeUrl;
  final String? lastUnitId;
  final String? lastUnitTitle;

  /// 是否收藏（收藏页 feed 用它区分「追更」与「普通收藏」）
  final bool favorite;

  // ── 追更（raw 列，见 LibraryFollowState）──
  final int? latestUnitCount;
  final String? latestUnitId;
  final String? latestUnitTitle;
  final DateTime? followCheckedAt;
  final DateTime? followUpdatedAt;

  bool get isComic => type == '漫画';
  bool get isNovel => type == '小说';

  /// 是否动画（TV/剧场版等，非漫画/小说）
  bool get isAnime => !isComic && !isNovel;

  /// 有没有未读更新。
  ///
  /// 漫画/小说比「最新单元 id」；动画比「已播话数 > 上次看到第几集」。
  /// 没有基线（未检查过）时一律 false —— 首次检查只建基线不报更新。
  bool get hasUpdate {
    if (followUpdatedAt == null) return false;
    if (isAnime) {
      final latest = latestUnitCount;
      if (latest == null) return false;
      return latest > (lastEpisode ?? 0);
    }
    final latest = latestUnitId;
    if (latest == null || latest.isEmpty) return false;
    return latest != lastUnitId;
  }

  /// 更新了几话/几集（算不出时返回 1）
  int get updateDelta {
    if (!hasUpdate) return 0;
    if (isAnime) {
      final latest = latestUnitCount ?? 0;
      final read = lastEpisode;
      // 没看过任何一集：拿不到「上次检查到的集数」这个基线，只报 1
      if (read == null) return 1;
      return latest > read ? latest - read : 1;
    }
    return 1;
  }

  /// 追更行的一行说明：`第 13 话 · 更新 2 话` / `第 9 集 · 更新 2 集`
  String get followLabel {
    final unit = isAnime
        ? (latestUnitCount != null ? '第 $latestUnitCount 集' : '已完结')
        : (latestUnitTitle?.isNotEmpty == true
              ? latestUnitTitle!
              : (latestUnitCount != null ? '共 $latestUnitCount 话' : '有新话'));
    if (!hasUpdate) return unit;
    final delta = updateDelta;
    return '$unit · 更新 $delta ${isAnime ? '集' : '话'}';
  }

  /// 上次位置标签：漫画/小说显示单元名（话名/章名），动画显示集数
  String get progressLabel {
    if (isComic || isNovel) {
      return lastUnitTitle?.isNotEmpty == true ? lastUnitTitle! : '继续阅读';
    }
    return lastEpisode != null ? '第 $lastEpisode 集' : '继续观看';
  }
}
