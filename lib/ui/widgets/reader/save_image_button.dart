import 'package:flutter/material.dart';
import 'package:movies/services/image_saver/image_saver.dart';
import 'package:movies/ui/widgets/toast/toast_controller.dart';
import 'package:movies/ui/widgets/toast/toast_scope.dart';

/// 图片上的「保存到图库」小按钮（阅读器专用）。
///
/// - 半透明墨底 + 白图标：压在任何图片上都看得清（漫画白页 / 深色插图通吃）
/// - 三态：idle → 转圈 → ✓（900ms 回 idle）；失败由 toast 说明
/// - 保存逻辑由 [task] 注入，按钮只管交互与反馈
class SaveImageButton extends StatefulWidget {
  const SaveImageButton({
    super.key,
    required this.task,
    this.tooltip = '保存到图库',
    this.size = 30,
  });

  /// 执行保存（含下载/复制），返回结果用于按钮三态与提示文案
  final Future<SaveResult> Function() task;

  final String tooltip;
  final double size;

  @override
  State<SaveImageButton> createState() => _SaveImageButtonState();
}

class _SaveImageButtonState extends State<SaveImageButton> {
  bool _saving = false;
  bool _done = false;

  Future<void> _handleTap() async {
    if (_saving) return;
    final toaster = ToastScope.of(context);
    setState(() {
      _saving = true;
      _done = false;
    });

    SaveResult result;
    try {
      result = await widget.task();
    } catch (e) {
      result = SaveResult.failed(SaveFailure.unknown, '$e');
    }
    if (!mounted) return;

    setState(() {
      _saving = false;
      _done = result.ok;
    });
    _report(toaster, result);

    if (result.ok) {
      // ✓ 停留 900ms 后回到 idle，避免一直亮着
      Future<void>.delayed(const Duration(milliseconds: 900), () {
        if (mounted) setState(() => _done = false);
      });
    }
  }

  void _report(ToastController toaster, SaveResult result) {
    if (!result.ok) {
      toaster.show(
        '保存失败：${result.detail ?? '未知错误'}',
        kind: ToastKind.error,
        detail: widget.tooltip,
      );
      return;
    }
    if (result.deduped) {
      toaster.show(
        '这张图已在图库中',
        kind: ToastKind.info,
        duration: const Duration(milliseconds: 2500),
        detail: result.fileName,
        // 连存多张时只占一格：替换文案而不是堆一列
        groupKey: 'image-save',
      );
      return;
    }
    final dir = result.file?.parent.path;
    toaster.show(
      '已保存 ${result.fileName}',
      kind: ToastKind.success,
      detail: dir,
      groupKey: 'image-save',
      actionLabel: dir == null ? null : '打开目录',
      onAction: dir == null
          ? null
          : () => ImageSaver.instance.revealDirectory(dir),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: Semantics(
        button: true,
        label: widget.tooltip,
        child: Material(
          color: Colors.black.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(6),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: _saving ? null : _handleTap,
            hoverColor: Colors.white.withValues(alpha: 0.16),
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            child: SizedBox(
              width: widget.size,
              height: widget.size,
              child: Center(child: _buildIcon()),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildIcon() {
    if (_saving) {
      return const SizedBox(
        width: 14,
        height: 14,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: Colors.white,
        ),
      );
    }
    if (_done) {
      return const Icon(Icons.check_rounded, size: 18, color: Colors.white);
    }
    return const Icon(
      Icons.download_rounded,
      size: 17,
      color: Colors.white,
    );
  }
}
