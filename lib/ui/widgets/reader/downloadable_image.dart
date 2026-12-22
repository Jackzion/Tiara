import 'dart:io';

import 'package:flutter/material.dart';
import 'package:movies/data/database/models/gallery_models.dart';
import 'package:movies/services/image_saver/image_saver.dart';
import 'package:movies/ui/widgets/reader/save_image_button.dart';
import 'package:movies/ui/widgets/resilient_network_image.dart';
import 'package:movies/utils/utils.dart';

/// 阅读器里「可保存的图片」：包一层 hover 行为。
///
/// - 指针进入图片范围时右上角浮出保存按钮，移出淡出
/// - 静态时零视觉变化（opacity 0 + IgnorePointer，不挡拖选/翻页）
/// - 网络图走双路加载（代理/直连互补），本地文件直接复制
///
/// 只给 `novel_reader` / `novel_paged_view` 用；漫画页是「整页一个按钮」
/// （见 comic_reader 的 gallery），因为那里还叠着 InteractiveViewer。
class DownloadableImage extends StatefulWidget {
  /// 网络插图（小说）：双路加载 + 防盗链头
  const DownloadableImage.network(
    this.url, {
    super.key,
    this.headers,
    this.fit = BoxFit.contain,
    this.borderRadius = 2,
    this.saveName = 'image',
    this.saveFolders = const ['novel'],
    this.galleryIndex,
    this.loadingBuilder,
    this.errorBuilder,
  }) : file = null;

  /// 本地图片（备用于漫画单图场景）
  const DownloadableImage.file(
    this.file, {
    super.key,
    this.fit = BoxFit.contain,
    this.borderRadius = 2,
    this.saveName = 'image',
    this.saveFolders = const ['novel'],
    this.galleryIndex,
    this.loadingBuilder,
    this.errorBuilder,
  }) : url = null,
       headers = null;

  final String? url;
  final File? file;
  final Map<String, String>? headers;
  final BoxFit fit;
  final double borderRadius;

  /// 落盘文件名（不带扩展名）
  final String saveName;

  /// 保存成功后写入图库索引的上下文（kind/作品/话/页/id）
  final GalleryIndexInput? galleryIndex;

  /// 图库下的子目录层级，如 `['novel', '书名_章名']`
  final List<String> saveFolders;

  final ImageLoadingBuilder? loadingBuilder;
  final ImageErrorWidgetBuilder? errorBuilder;

  @override
  State<DownloadableImage> createState() => _DownloadableImageState();
}

class _DownloadableImageState extends State<DownloadableImage> {
  /// 只用 notifier 驱动按钮，避免 hover 导致整张图 rebuild
  final ValueNotifier<bool> _hovered = ValueNotifier(false);

  @override
  void dispose() {
    _hovered.dispose();
    super.dispose();
  }

  Future<SaveResult> _save() {
    final file = widget.file;
    if (file != null) {
      return ImageSaver.instance.saveFile(
        file,
        saveName: widget.saveName,
        folders: widget.saveFolders,
        index: widget.galleryIndex,
      );
    }
    return ImageSaver.instance.saveUrl(
      widget.url!,
      headers: widget.headers,
      saveName: widget.saveName,
      folders: widget.saveFolders,
      index: widget.galleryIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    final file = widget.file;
    final image = Image(
      image: file != null
          ? FileImage(file)
          : ResilientNetworkImage(widget.url!, headers: widget.headers),
      fit: widget.fit,
      gaplessPlayback: true,
      loadingBuilder: widget.loadingBuilder,
      errorBuilder: widget.errorBuilder,
    );

    return MouseRegion(
      onEnter: (_) => _hovered.value = true,
      onExit: (_) => _hovered.value = false,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            child: image,
          ),
          Positioned(
            top: 8,
            right: 8,
            child: ValueListenableBuilder<bool>(
              valueListenable: _hovered,
              builder: (context, hovered, _) {
                // 触屏没有 hover：保存按钮常驻，否则手机端永远点不到
                final visible = !isDesktop() || hovered;
                return IgnorePointer(
                  ignoring: !visible,
                  child: AnimatedOpacity(
                    opacity: visible ? 1 : 0,
                    duration: const Duration(milliseconds: 150),
                    curve: Curves.easeOut,
                    child: SaveImageButton(task: _save),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
