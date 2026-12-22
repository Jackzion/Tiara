import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:movies/data/database/models/gallery_models.dart';
import 'package:movies/ui/screens/gallery/gallery_utils.dart';
import 'package:movies/ui/theme/archive_tokens.dart';
import 'package:movies/utils/utils.dart';

/// 打开图库大图预览（全屏，翻页 + 缩放 + 键盘）。
///
/// 走 `showGeneralDialog` 而不是新路由：不新增 auto_route 页面（省一次
/// codegen），同时天然位于 Navigator 之上，Esc / 左右键只在预览里生效。
Future<void> showGalleryPreview(
  BuildContext context, {
  required List<GalleryImageRow> images,
  int initialIndex = 0,
  required Future<bool> Function(GalleryImageRow row) onDelete,
  required VoidCallback onChanged,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭预览',
    barrierColor: Colors.black.withValues(alpha: 0.92),
    transitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (dialogContext, animation, secondaryAnimation) =>
        GalleryPreview(
          images: images,
          initialIndex: initialIndex,
          onDelete: onDelete,
          onChanged: onChanged,
        ),
  );
}

/// 大图查看器：一页一图，支持缩放 / 键盘翻页 / 删除。
class GalleryPreview extends StatefulWidget {
  const GalleryPreview({
    super.key,
    required this.images,
    required this.initialIndex,
    required this.onDelete,
    required this.onChanged,
  });

  final List<GalleryImageRow> images;
  final int initialIndex;
  final Future<bool> Function(GalleryImageRow row) onDelete;

  /// 删除后通知列表刷新（预览自己也会同步移除）
  final VoidCallback onChanged;

  @override
  State<GalleryPreview> createState() => _GalleryPreviewState();
}

class _GalleryPreviewState extends State<GalleryPreview> {
  late final List<GalleryImageRow> _images = [...widget.images];
  late final PageController _controller = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex.clamp(0, _images.length - 1);

  /// 缩放：整页 / 宽适应（与 comic reader 的两档一致）
  bool _fitWidth = false;

  @override
  void initState() {
    super.initState();
    // 用 HardwareKeyboard 而不是 Focus：全局搜索层会抢焦点回去，
    // 焦点型快捷键在预览里不保险；这里是「预览打开期间的全局键」，
    // 只吞 Esc / ← / →，其余按键照旧放行（不影响全局搜索唤起）。
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    _controller.dispose();
    super.dispose();
  }

  void _go(int delta) {
    final target = _index + delta;
    if (target < 0 || target >= _images.length) return;
    _controller.animateToPage(
      target,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  Future<void> _delete() async {
    final row = _images[_index];
    final ok = await widget.onDelete(row);
    if (!ok || !mounted) return;
    setState(() {
      _images.removeAt(_index);
      if (_index >= _images.length) _index = _images.length - 1;
    });
    widget.onChanged();
    if (_images.isEmpty && mounted) {
      Navigator.of(context).maybePop();
    }
  }

  bool _onHardwareKey(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted) return false;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.escape:
        Navigator.of(context).maybePop();
        return true;
      case LogicalKeyboardKey.arrowLeft:
        _go(-1);
        return true;
      case LogicalKeyboardKey.arrowRight:
        _go(1);
        return true;
      default:
        return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_images.isEmpty) {
      return const Center(
        child: Text('没有图片', style: TextStyle(color: Colors.white)),
      );
    }
    final row = _images[_index];
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: PageView.builder(
              controller: _controller,
              itemCount: _images.length,
              onPageChanged: (index) => setState(() => _index = index),
              itemBuilder: (context, index) =>
                  _PreviewPage(row: _images[index], fitWidth: _fitWidth),
            ),
          ),
          // 顶栏
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: _ChromeBar(
              child: Row(
                children: [
                  _ChromeButton(
                    icon: Icons.arrow_back_rounded,
                    label: '返回',
                    onTap: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      row.fileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ArchiveType.meta.copyWith(
                        fontSize: 13,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '${_index + 1} / ${_images.length}',
                    style: ArchiveType.code.copyWith(color: Colors.white70),
                  ),
                ],
              ),
            ),
          ),
          // 底栏
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: _ChromeBar(
              top: false,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // 窄屏（手机竖屏）：去掉体积/时间与次要文案，只保留
                  // 标题 + 适配 + 删除，避免一行塞不下。
                  final compact = constraints.maxWidth < 520;
                  final title = Text(
                    '${row.workTitle} · ${row.chapterLabel}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ArchiveType.code.copyWith(color: Colors.white70),
                  );
                  final fitButton = _ChromeButton(
                    icon: _fitWidth ? Icons.fit_screen : Icons.width_full,
                    label: _fitWidth ? '整页' : '宽适应',
                    onTap: () => setState(() => _fitWidth = !_fitWidth),
                  );
                  final deleteButton = _ChromeButton(
                    icon: Icons.delete_outline_rounded,
                    label: '删除',
                    onTap: _delete,
                    danger: true,
                  );
                  if (compact) {
                    return Row(
                      children: [
                        Expanded(child: title),
                        const SizedBox(width: 8),
                        fitButton,
                        const SizedBox(width: 4),
                        deleteButton,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Flexible(child: title),
                      const SizedBox(width: 12),
                      Text(
                        '${formatBytes(row.bytes)} · ${formatStamp(row.savedAt)}',
                        style: ArchiveType.code.copyWith(color: Colors.white38),
                      ),
                      const Spacer(),
                      fitButton,
                      if (isDesktop()) ...[
                        const SizedBox(width: 8),
                        _ChromeButton(
                          icon: Icons.folder_open_rounded,
                          label: '显示位置',
                          onTap: () => revealImageDirectory(row),
                        ),
                      ],
                      const SizedBox(width: 8),
                      deleteButton,
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 在系统文件管理器里打开图片所在目录
Future<void> revealImageDirectory(GalleryImageRow row) async {
  final dir = File(row.path).parent.path;
  try {
    await Process.run(
      Platform.isWindows
          ? 'explorer'
          : (Platform.isMacOS ? 'open' : 'xdg-open'),
      [dir],
    );
  } catch (_) {
    // 定位失败不影响预览
  }
}

class _PreviewPage extends StatelessWidget {
  const _PreviewPage({required this.row, required this.fitWidth});

  final GalleryImageRow row;
  final bool fitWidth;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final size = MediaQuery.sizeOf(context);
    return InteractiveViewer(
      minScale: 1,
      maxScale: 5,
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: Image.file(
          File(row.path),
          fit: fitWidth ? BoxFit.fitWidth : BoxFit.contain,
          // 限宽解码：大图按屏宽解，省内存
          cacheWidth: (size.width * dpr).round(),
          gaplessPlayback: true,
          errorBuilder: (context, error, stack) => const Center(
            child: Text('文件已丢失', style: TextStyle(color: Colors.white70)),
          ),
        ),
      ),
    );
  }
}

class _ChromeBar extends StatelessWidget {
  const _ChromeBar({required this.child, this.top = true});

  final Widget child;
  final bool top;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(16, top ? 14 : 10, 16, top ? 10 : 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: top ? Alignment.topCenter : Alignment.bottomCenter,
          end: top ? Alignment.bottomCenter : Alignment.topCenter,
          colors: [
            Colors.black.withValues(alpha: 0.72),
            Colors.black.withValues(alpha: 0),
          ],
        ),
      ),
      child: SafeArea(top: top, bottom: !top, child: child),
    );
  }
}

class _ChromeButton extends StatelessWidget {
  const _ChromeButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final color = danger ? ArchiveTone.of(context).error : Colors.white;
    return Tooltip(
      message: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        hoverColor: Colors.white.withValues(alpha: 0.12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Text(
                label,
                style: ArchiveType.micro.copyWith(fontSize: 11.5, color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
