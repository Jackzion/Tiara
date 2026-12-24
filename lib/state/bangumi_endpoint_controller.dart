import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movies/data/api/bangumi_endpoint.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 启动时从 prefs 读到的端点选择（`main()` 里 override）；默认官方直连。
final bangumiEndpointSeedProvider = Provider<BangumiEndpointSelection>(
  (ref) => const BangumiEndpointSelection.official(),
);

/// 当前 Bangumi 端点选择：设置页切换，prefs 持久化。
///
/// 只有选择变化才通知；services 通过 watch 本 provider 重建，
/// 设置页的测试结果等临时状态放在 [bangumiMirrorControllerProvider]，
/// 不会触发 service 重建。
final bangumiEndpointProvider =
    NotifierProvider<BangumiEndpointNotifier, BangumiEndpointSelection>(
      BangumiEndpointNotifier.new,
    );

class BangumiEndpointNotifier extends Notifier<BangumiEndpointSelection> {
  @override
  BangumiEndpointSelection build() => ref.watch(bangumiEndpointSeedProvider);

  /// 切换端点并持久化；持久化失败不影响本次切换
  Future<void> select(BangumiEndpointSelection selection) async {
    if (state == selection) return;
    state = selection;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(bangumiEndpointPrefsKey, selection.encode());
    } catch (_) {
      // 忽略本地存储失败
    }
  }

  /// 恢复官方直连
  Future<void> selectOfficial() =>
      select(const BangumiEndpointSelection.official());

  /// 选中某个社区镜像（不含 API/Next 的镜像会被忽略）
  Future<void> selectMirror(BangumiMirrorInfo mirror) {
    if (!mirror.usable) return Future.value();
    return select(BangumiEndpointSelection.fromMirror(mirror));
  }
}
