import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movies/state/subject_comments_controller.dart';
import 'package:movies/ui/theme/archive_tokens.dart';
import 'package:movies/ui/widgets/archive/archive_comment_card.dart';
import 'package:movies/ui/widgets/archive/archive_focus_pager.dart';
import 'package:movies/ui/widgets/archive/archive_ui.dart';

/// 条目短评区块：`06 / COMMENTS`。
/// 每页 20 条，底部用 [ArchiveFocusPager] 翻页；空态/错误态/骨架就地处理，
/// 失败保留当前页数据（与详情页 SWR 风格一致）。
class ArchiveCommentsSection extends ConsumerStatefulWidget {
  const ArchiveCommentsSection({
    required this.subjectId,
    this.showHeader = true,
    super.key,
  });

  /// Bangumi 条目 ID
  final int subjectId;

  /// 是否自带 `06 / COMMENTS` 区块头（嵌进页签时关掉）
  final bool showHeader;

  @override
  ConsumerState<ArchiveCommentsSection> createState() =>
      _ArchiveCommentsSectionState();
}

class _ArchiveCommentsSectionState
    extends ConsumerState<ArchiveCommentsSection> {
  /// 翻页后滚回短评顶部（分页器在列表底部）
  final _anchorKey = GlobalKey();

  Future<void> _changePage(int page) async {
    await ref
        .read(subjectCommentsControllerProvider(widget.subjectId).notifier)
        .goToPage(page);
    await _scrollToAnchor();
  }

  Future<void> _retry() async {
    await ref
        .read(subjectCommentsControllerProvider(widget.subjectId).notifier)
        .reload();
    await _scrollToAnchor();
  }

  Future<void> _scrollToAnchor() async {
    final anchor = _anchorKey.currentContext;
    if (anchor == null) return;
    await Scrollable.ensureVisible(
      anchor,
      alignment: 0.18,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final commentsAsync = ref.watch(
      subjectCommentsControllerProvider(widget.subjectId),
    );
    // Riverpod 3 对 build 失败自动重试，期间是 AsyncLoading(error:, retrying:)，
    // `when(error:)` 不会触发——所以显式分支：有旧数据显示旧数据（SWR），
    // 无旧数据且有错误 → 错误态，其余 → 骨架。
    final loaded = commentsAsync.value;
    if (loaded != null) {
      return _CommentsBody(
        key: _anchorKey,
        state: loaded,
        showHeader: widget.showHeader,
        onPageChanged: _changePage,
        onRetry: _retry,
      );
    }
    if (commentsAsync.hasError) {
      return _CommentsError(
        showHeader: widget.showHeader,
        onRetry: () =>
            ref.invalidate(subjectCommentsControllerProvider(widget.subjectId)),
      );
    }
    return _CommentsSkeleton(showHeader: widget.showHeader);
  }
}

/// 已加载数据的区块主体。
class _CommentsBody extends StatelessWidget {
  const _CommentsBody({
    super.key,
    required this.state,
    required this.showHeader,
    required this.onPageChanged,
    required this.onRetry,
  });

  final SubjectCommentsState state;
  final bool showHeader;
  final ValueChanged<int> onPageChanged;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showHeader) ...[
          ArchiveSection(
            title: '短评',
            code: '06 / COMMENTS',
            trailing: state.total > 0
                ? ArchiveCode('${state.total} ENTRIES')
                : null,
          ),
          const SizedBox(height: 10),
        ],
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

        // ── 翻页状态 ────────────────────────────────────────
        if (state.loading) ...[
          const SizedBox(height: 10),
          const LinearProgressIndicator(minHeight: 2),
        ],
        if (state.failed) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              const ArchiveCode('翻页失败', color: ArchivePalette.error),
              const SizedBox(width: 10),
              ArchiveTextButton(
                onPressed: onRetry,
                icon: Icons.refresh_rounded,
                child: const Text('重试'),
              ),
            ],
          ),
        ],
        if (state.total > 0) ...[
          const SizedBox(height: 12),
          ArchiveFocusPager(
            page: state.page,
            totalPages: state.pageCount,
            totalEntries: state.total,
            onPageChanged: onPageChanged,
          ),
        ],
      ],
    );
  }
}

/// 首屏骨架：三条占位短评。
class _CommentsSkeleton extends StatelessWidget {
  const _CommentsSkeleton({required this.showHeader});

  final bool showHeader;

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
        if (showHeader) ...[
          const ArchiveSection(title: '短评', code: '06 / COMMENTS'),
          const SizedBox(height: 10),
        ],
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
  const _CommentsError({required this.onRetry, required this.showHeader});

  final VoidCallback onRetry;
  final bool showHeader;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showHeader) ...[
          const ArchiveSection(title: '短评', code: '06 / COMMENTS'),
          const SizedBox(height: 10),
        ],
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
