import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movies/data/database/drift/drift_database.dart';
import 'package:movies/data/database/drift/gallery_dao.dart';
import 'package:movies/data/database/models/gallery_models.dart';
import 'package:movies/data/repositories/gallery_repository.dart';
import 'package:movies/providers.dart';
import 'package:movies/services/image_saver/image_saver.dart';

/// 图库相关 provider。
///
/// 刻意**不用** `@riverpod` 注解：图库是后加的功能，走 codegen 需要重跑
/// build_runner 才能生成 `providers.g.dart`；这里用两个普通 `Provider`
/// 达到同样效果，也不影响既有生成物。
final galleryStoreProvider = Provider<GalleryStore>((ref) {
  final database = ref.read(driftDatabaseProvider) as DriftDatabase;
  final store = GalleryDao(database.animeDatabase);
  // 保存图片时直接写索引，图库页就不用扫盘
  ImageSaver.instance.attachStore(store);
  return store;
});

final galleryRepositoryProvider = Provider<GalleryRepository>((ref) {
  return GalleryRepository(
    store: ref.read(galleryStoreProvider),
    rootDir: ImageSaver.instance.galleryRoot,
  );
});
