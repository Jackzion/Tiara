import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movies/providers.dart';
import 'package:movies/ui/widgets/vert_anime_list.dart';

/// 类型页列表展示模式在 prefs 里的键
const String genreViewModePrefsKey = 'genre_view_mode';

/// 启动时从 prefs 读到的初始值（`main()` 里 override）；默认详细行。
final genreViewModeSeedProvider = Provider<AnimeViewMode>(
  (ref) => AnimeViewMode.detail,
);

/// 类型页列表展示模式：列表 / 详细 / 网格，切换后 prefs 持久化。
///
/// 不用 codegen（普通 NotifierProvider），与 [themeModeProvider] 同构；
/// 初始值由 [genreViewModeSeedProvider] 注入，避免首帧闪一下默认布局。
final genreViewModeProvider =
    NotifierProvider<GenreViewModeNotifier, AnimeViewMode>(
      GenreViewModeNotifier.new,
    );

class GenreViewModeNotifier extends Notifier<AnimeViewMode> {
  @override
  AnimeViewMode build() => ref.watch(genreViewModeSeedProvider);

  Future<void> setMode(AnimeViewMode mode) async {
    if (state == mode) return;
    state = mode;
    try {
      final prefs = await ref.read(prefsProvider.future);
      await prefs.setString(genreViewModePrefsKey, mode.name);
    } catch (_) {
      // 持久化失败不影响本次切换
    }
  }
}

/// 解析 prefs 里存的展示模式串；缺省 / 非法值回退详细行
AnimeViewMode parseAnimeViewMode(String? raw) {
  switch (raw) {
    case 'list':
      return AnimeViewMode.list;
    case 'grid':
      return AnimeViewMode.grid;
    case 'detail':
    default:
      return AnimeViewMode.detail;
  }
}
