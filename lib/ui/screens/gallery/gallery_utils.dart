import 'package:flutter/material.dart';
import 'package:movies/data/database/models/gallery_models.dart';
import 'package:movies/data/repositories/gallery_repository.dart';
import 'package:movies/ui/theme/archive_tokens.dart';
import 'package:movies/ui/widgets/toast/toast_controller.dart';
import 'package:movies/ui/widgets/toast/toast_scope.dart';

/// 文件体积：1 位小数的 KB / MB
String formatBytes(int bytes) {
  if (bytes <= 0) return '—';
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(0)} KB';
  final mb = kb / 1024;
  return '${mb.toStringAsFixed(1)} MB';
}

/// 短日期：`12-09 16:42`
String formatStamp(DateTime time) {
  final local = time.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}

/// 删除前确认。返回 true 表示用户确认删除。
Future<bool> confirmDeleteImage(
  BuildContext context,
  GalleryImageRow row,
) async {
  final tone = ArchiveTone.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: tone.surface,
      title: const Text('删除这张图片？'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(row.fileName, style: ArchiveType.code.copyWith(color: tone.ink)),
          const SizedBox(height: 10),
          Text(
            '文件会被永久删除，无法恢复。',
            style: ArchiveType.meta.copyWith(color: tone.muted),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text('删除', style: TextStyle(color: ArchivePalette.error)),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// 确认 → 删文件 → 提示。返回是否真的删掉了。
Future<bool> deleteGalleryImage(
  BuildContext context, {
  required GalleryRepository repository,
  required GalleryImageRow row,
}) async {
  final confirmed = await confirmDeleteImage(context, row);
  if (!confirmed || !context.mounted) return false;

  final toaster = ToastScope.of(context);
  final ok = await repository.deleteImage(row);
  toaster.show(
    ok ? '已删除 ${row.fileName}' : '删除失败：${row.fileName}',
    kind: ok ? ToastKind.warning : ToastKind.error,
    groupKey: ok ? 'gallery-delete' : null,
    detail: ok ? row.workTitle : null,
  );
  return ok;
}
