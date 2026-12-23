import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:movies/router/app_routes.dart';
import 'package:movies/ui/theme/archive_tokens.dart';

/// 阅读器 / 播放器顶栏右上角的作品档案标牌：`ARCHIVE / WK-00001`。
///
/// 胶囊 + 发丝线 + 墨字，和 ArchiveIconButton 同一套控件语言；
/// 点击进入作品详情页。没有可用的作品编号（null / ≤ 0）时不占位。
class ArchiveWorkLink extends StatelessWidget {
  const ArchiveWorkLink({super.key, required this.animeId});

  /// Bangumi 条目 ID；为空或非法时不渲染
  final int? animeId;

  @override
  Widget build(BuildContext context) {
    final id = animeId;
    if (id == null || id <= 0) return const SizedBox.shrink();
    final tone = ArchiveTone.of(context);
    final code = 'ARCHIVE / WK-${id.toString().padLeft(5, '0')}';
    return Tooltip(
      message: '查看作品详情',
      waitDuration: const Duration(milliseconds: 500),
      child: Semantics(
        button: true,
        label: '$code，查看作品详情',
        child: Material(
          color: tone.milk,
          shape: StadiumBorder(
            side: BorderSide(
              color: tone.hairline,
              width: ArchiveGeometry.hairlineWidth,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => context.router.replace(AnimeDetailRoute(animeId: id)),
            customBorder: const StadiumBorder(),
            hoverColor: tone.raisedHigh,
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            child: ConstrainedBox(
              // 高度 30：顶栏里不压标题，也够手指 / 鼠标点中
              constraints: const BoxConstraints(minHeight: 30),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      code,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textScaler: TextScaler.noScaling,
                      style: ArchiveType.code.copyWith(
                        color: tone.ink,
                        fontSize: 11,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Icon(Icons.north_east_rounded, size: 12, color: tone.muted),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
