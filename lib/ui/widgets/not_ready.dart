import 'package:flutter/material.dart';
import 'package:movies/ui/theme/archive_tokens.dart';
import 'package:movies/ui/widgets/archive/archive_ui.dart';

/// 加载中占位组件。
class NotReady extends StatelessWidget {
  const NotReady({super.key, this.label = '正在载入', this.tilte, this.animeId});

  final String label;

  final String? tilte;

  final String? animeId;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return ArchivePage(
      title: tilte ?? '',
      code: 'ARCHIVE / WK-${animeId ?? ''.padLeft(5, '0')}',
      leading: ArchiveIconButton(
        icon: Icons.arrow_back_rounded,
        label: '返回',
        onPressed: () => Navigator.maybePop(context),
      ),
      child: ColoredBox(
        color: tone.pageEnd,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: tone.ink,
                  backgroundColor: tone.hairline,
                ),
              ),
              const SizedBox(height: 16),
              Text(label, style: ArchiveType.code.copyWith(color: tone.muted)),
            ],
          ),
        ),
      ),
    );
  }
}

/// 整页级错误占位。
class ArchiveLoadError extends StatelessWidget {
  const ArchiveLoadError({
    super.key,
    required this.message,
    this.label = '加载失败',
  });

  final String message;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: tone.pageEnd,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ERROR / LOAD',
                  style: ArchiveType.code.copyWith(color: scheme.error),
                ),
                const SizedBox(height: 10),
                Text(
                  label,
                  style: ArchiveType.section.copyWith(color: tone.ink),
                ),
                const SizedBox(height: 12),
                SelectableText(
                  message,
                  style: ArchiveType.meta.copyWith(
                    color: tone.muted,
                    height: 1.7,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
