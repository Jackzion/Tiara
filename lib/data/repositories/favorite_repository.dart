import 'package:movies/data/database/drift/library_entry_dao.dart';
import 'package:movies/data/database/models/database_models.dart';
import 'package:movies/data/models/anime.dart';

/// 收藏仓库：收藏 CRUD + 内存缓存（供同步 isFavorite 使用）。
///
/// 收藏就是 library_entry 里 `favorite = 1` 的行，写入/删除都走
/// [LibraryEntryDao]；这里只加一层内存缓存，让 `isFavorite` 能同步调用。
class FavoriteRepository {
  FavoriteRepository({required this.dao});

  final LibraryEntryDao dao;

  /// 收藏内存缓存
  List<DBFavorite> _favorites = [];

  /// 初始化：预热收藏内存缓存
  Future<void> setup() async {
    await _reloadFavorites();
  }

  Future<void> _reloadFavorites() async {
    _favorites = await dao.favorites();
  }

  /// 按行 ID 移除收藏
  Future<bool> removeFavorite(int id) async {
    final ok = await dao.removeFavorite(id);
    await _reloadFavorites();
    return ok;
  }

  /// 判断动漫是否已收藏（读内存缓存，setup/收藏变更后刷新）
  bool isFavorite(int animeId) {
    return _favorites.any((fav) => fav.animeId == animeId && fav.favorite);
  }

  /// 切换动漫收藏状态
  Future<void> toggleFavorite(Anime anime) async {
    final index = _favorites.indexWhere((fav) => fav.animeId == anime.animeId);
    // 已收藏 → 删除；未收藏 → 写入（只存卡片上已有的字段）
    if (index != -1) {
      await dao.removeFavorite(_favorites[index].id);
      await _reloadFavorites();
      return;
    }
    await dao.saveFavorite(
      DBFavorite(
        id: anime.animeId,
        animeId: anime.animeId,
        posterPath: anime.image,
        type: anime.type,
        favorite: true,
        popularity: anime.score ?? 0,
        releaseDate: anime.aired ?? DateTime.now(),
        title: anime.title ?? '',
        overview: anime.synopsis ?? '',
      ),
    );
    await _reloadFavorites();
  }
}
