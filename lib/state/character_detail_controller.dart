import 'package:movies/data/models/character_detail.dart';
import 'package:movies/providers.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'character_detail_controller.g.dart';

/// 角色详情控制器：**点击角色才懒加载**。
///
/// - keepAlive：会话级缓存，同一角色反复打开不再打接口
/// - 失败交给 UI 层显示重试（invalidate 本 provider 即重来）
@Riverpod(keepAlive: true)
class CharacterDetailController extends _$CharacterDetailController {
  @override
  Future<CharacterDetail> build(int characterId) async {
    final response = await ref
        .read(bangumiApiServiceProvider)
        .getCharacter(characterId);
    final data = response.data;
    if (data is! Map<String, dynamic>) {
      throw Exception('加载角色详情失败（characterId: $characterId）');
    }
    return CharacterDetail.fromBangumi(data);
  }
}
