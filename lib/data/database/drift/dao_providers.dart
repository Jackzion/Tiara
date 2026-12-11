import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movies/data/database/drift/gallery_dao.dart';
import 'package:movies/data/database/drift/library_entry_dao.dart';
import 'package:movies/data/database/drift/subject_cache_dao.dart';
import 'package:movies/providers.dart';

/// DAO 层 provider。
///
/// 用普通 `Provider`（不进 codegen）：DAO 只是表的薄封装，没有生命周期，
/// 唯一持有连接的是 `animeDatabaseProvider`。

/// 书库条目：收藏 / 续看续读 / 追更
final libraryEntryDaoProvider = Provider<LibraryEntryDao>((ref) {
  return LibraryEntryDao(ref.read(animeDatabaseProvider));
});

/// 详情快照缓存
final subjectCacheDaoProvider = Provider<SubjectCacheDao>((ref) {
  return SubjectCacheDao(ref.read(animeDatabaseProvider));
});

/// 图库索引
final galleryDaoProvider = Provider<GalleryDao>((ref) {
  return GalleryDao(ref.read(animeDatabaseProvider));
});
