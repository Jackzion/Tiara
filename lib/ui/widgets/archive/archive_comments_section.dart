import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movies/state/subject_comments_controller.dart';
import 'package:movies/ui/theme/archive_tokens.dart';
import 'package:movies/ui/widgets/archive/archive_comment_card.dart';
import 'package:movies/ui/widgets/archive/archive_ui.dart';

/// 条目短评区块：`06 / COMMENTS`。
/// 首屏 20 条 + 「加载更多」分页；空态/错误态/骨架就地处理，
/// 失败保留已加载数据（与详情页 SWR 风格一致）。
class ArchiveCommentsSection extends ConsumerWidget {
  const ArchiveCommentsSection({required this.subjectId, super.key});

  /// Bangumi 条目 ID
  final int subjectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final commentsAsync = ref.watch(
      subjectCommentsControllerProvider(subjectId),
    );
    // Riverpod 3 对 build 失败自动重试，期间是 AsyncLoading(error:, retrying:)，
    // `when(error:)` 不会触发——所以显式分支：有旧数据显示旧数据（SWR），
    // 无旧数据且有错误 → 错误态，其余 → 骨架。
    final loaded = commentsAsync.value;
    if (loaded != null) {
      return _CommentsBody(subjectId: subjectId, state: loaded);
    }
    if (commentsAsync.hasError) {
      return _CommentsError(
        onRetry: () =>
            ref.invalidate(subjectCommentsControllerProvider(subjectId)),
      );
    }
    return const _CommentsSkeleton();
  }
}

/// 已加载数据的区块主体。
class _CommentsBody extends StatelessWidget {
  const _CommentsBody({required this.subjectId, required this.state});

  final int subjectId;
  final SubjectCommentsState state;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ArchiveSection(
          title: '短评',
          code: '06 / COMMENTS',
          trailing: state.total > 0
              ? ArchiveCode('${state.total} ENTRIES')
              : null,
        ),
        const SizedBox(height: 10),
        if (state.items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Text(
                '暂无短评',
                style: ArchiveType.meta.copyWith(
                  color: tone.muted.withValues(alpha: 0.65),
                ),
              ),
            ),
          )
        else
          for (final (index, comment) in state.items.indexed) ...[
            if (index > 0) ArchiveDivider(indent: 48),
            ArchiveCommentCard(comment: comment),
          ],

        // ── 分页脚：加载中 / 失败重试 / 加载更多 / 结束 ────────
        if (state.items.isNotEmpty) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              if (state.loadingMore) ...[
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: tone.muted,
                  ),
                ),
                const SizedBox(width: 10),
                const ArchiveCode('LOADING'),
              ] else if (state.loadMoreFailed) ...[
                const ArchiveCode('加载失败', color: ArchivePalette.error),
                const SizedBox(width: 10),
                ArchiveTextButton(
                  onPressed: () => _loadMore(context),
                  icon: Icons.refresh_rounded,
                  child: const Text('重试'),
                ),
              ] else if (state.hasMore) ...[
                ArchiveTextButton(
                  onPressed: () => _loadMore(context),
                  icon: Icons.expand_more_rounded,
                  child: const Text('加载更多'),
                ),
              ] else ...[
                ArchiveCode('END / ${state.total}'),
              ],
            ],
          ),
        ],
      ],
    );
  }

  void _loadMore(BuildContext context) {
    final container = ProviderScope.containerOf(context, listen: false);
    container
        .read(subjectCommentsControllerProvider(subjectId).notifier)
        .loadMore();
  }
}

/// 首屏骨架：三条占位短评。
class _CommentsSkeleton extends StatelessWidget {
  const _CommentsSkeleton();

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    Widget block(double w, double h) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: tone.raised,
        borderRadius: BorderRadius.circular(ArchiveGeometry.coverRadius),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ArchiveSection(title: '短评', code: '06 / COMMENTS'),
        const SizedBox(height: 10),
        for (var i = 0; i < 3; i++) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                block(36, 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      block(120, 14),
                      const SizedBox(height: 10),
                      block(double.infinity, 12),
                      const SizedBox(height: 6),
                      block(double.infinity, 12),
                      const SizedBox(height: 6),
                      block(180, 12),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (i < 2) ArchiveDivider(indent: 48),
        ],
      ],
    );
  }
}

/// 首屏加载失败：就地重试。
class _CommentsError extends StatelessWidget {
  const _CommentsError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ArchiveSection(title: '短评', code: '06 / COMMENTS'),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Row(
            children: [
              Icon(Icons.wifi_off_rounded, color: tone.muted, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '短评加载失败，请检查网络后重试',
                  style: ArchiveType.meta.copyWith(color: tone.muted),
                ),
              ),
              ArchiveTextButton(
                onPressed: onRetry,
                icon: Icons.refresh_rounded,
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
