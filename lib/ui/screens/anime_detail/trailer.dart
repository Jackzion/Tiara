import 'package:auto_size_text/auto_size_text.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:movies/data/models/anime_trailer.dart';
import 'package:movies/ui/theme/archive_tokens.dart';
import 'package:movies/utils/utils.dart';

/// 预告片：横向胶片条，每格 150×84，3px 圆角 + 发丝线。
/// 多条时底部有常驻横向滚动条。
class Trailer extends StatefulWidget {
  final List<AnimeTrailer> videos;
  final OnAnimeTrailerTap onVideoTap;

  const Trailer({required this.videos, required this.onVideoTap, super.key});

  @override
  State<Trailer> createState() => _TrailerState();
}

class _TrailerState extends State<Trailer> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final videos = widget.videos;
    if (videos.isEmpty) {
      return const SizedBox.shrink();
    }
    final tone = ArchiveTone.of(context);

    Widget frame(Widget child) => Container(
      height: 84,
      width: 150,
      decoration: BoxDecoration(
        color: tone.raised,
        borderRadius: BorderRadius.circular(ArchiveGeometry.coverRadius),
        border: Border.all(
          color: tone.hairline,
          width: ArchiveGeometry.hairlineWidth,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );

    return SizedBox(
      height: 126,
      child: Scrollbar(
        controller: _controller,
        thumbVisibility: true,
        thickness: 3,
        radius: const Radius.circular(2),
        child: ListView.builder(
          controller: _controller,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(bottom: 12),
          itemCount: videos.length,
          itemBuilder: (BuildContext context, int index) {
            final video = videos[index];
            return GestureDetector(
              onTap: () => widget.onVideoTap(video),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: Padding(
                  padding: const EdgeInsets.only(right: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Stack(
                        children: [
                          frame(
                            CachedNetworkImage(
                              imageUrl: video.thumbnailUrl,
                              memCacheWidth: 640,
                              fit: BoxFit.cover,
                              placeholder: (context, url) =>
                                  ColoredBox(color: tone.raised),
                              errorWidget: (context, url, error) => Icon(
                                Icons.movie_creation_outlined,
                                color: tone.muted,
                                size: 26,
                              ),
                            ),
                          ),
                          // 墨色播放章
                          Positioned(
                            right: 6,
                            bottom: 6,
                            child: Container(
                              width: 22,
                              height: 22,
                              decoration: BoxDecoration(
                                color: tone.ink.withValues(alpha: 0.82),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.play_arrow_rounded,
                                size: 15,
                                color: tone.surface,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        width: 150,
                        child: AutoSizeText(
                          video.title ?? 'Trailer ${index + 1}',
                          maxLines: 1,
                          style: ArchiveType.micro.copyWith(color: tone.muted),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
