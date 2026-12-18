import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:movies/data/models/subject_comment.dart';
import 'package:movies/ui/theme/archive_tokens.dart';
import 'package:movies/ui/widgets/archive/archive_ui.dart';

/// 单条短评：头像 + 昵称/日期 + 评分章 + 正文（超长展开/收起）。
/// 列表项之间用 [ArchiveDivider] 分隔，卡片自身不套纸面板，
/// 与详情页「档案条目」的信息密度一致。
class ArchiveCommentCard extends StatefulWidget {
  const ArchiveCommentCard({required this.comment, super.key});

  /// 一条短评
  final SubjectComment comment;

  @override
  State<ArchiveCommentCard> createState() => _ArchiveCommentCardState();
}

class _ArchiveCommentCardState extends State<ArchiveCommentCard> {
  bool _expanded = false;

  static const _collapsedLines = 4;

  /// 正文较长时才给展开/收起（避免每条都挂一个按钮）
  bool get _collapsible =>
      widget.comment.comment.length > 120 ||
      '\n'.allMatches(widget.comment.comment).length >= _collapsedLines;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    final comment = widget.comment;
    final user = comment.user;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── 头像 + 昵称/日期 + 评分章 ────────────────────────
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Avatar(url: user.avatarUrl),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user.nickname.isEmpty ? '匿名用户' : user.nickname,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ArchiveType.title.copyWith(color: tone.ink),
                    ),
                    const SizedBox(height: 3),
                    if (comment.updatedAt != null)
                      ArchiveCode(_dateLabel(comment.updatedAt!)),
                  ],
                ),
              ),
              if (comment.hasRate) ...[
                const SizedBox(width: 12),
                // 评分章：等宽数字，10 分制
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: tone.hairlineStrong,
                      width: ArchiveGeometry.hairlineWidth,
                    ),
                    borderRadius: BorderRadius.circular(
                      ArchiveGeometry.coverRadius,
                    ),
                  ),
                  child: ArchiveCode('${comment.rate} / 10', color: tone.ink),
                ),
              ],
            ],
          ),

          // ── 正文（BBCode 一期按纯文本渲染） ───────────────────
          if (comment.comment.isNotEmpty) ...[
            const SizedBox(height: 10),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _collapsible
                  ? () => setState(() => _expanded = !_expanded)
                  : null,
              child: Stack(
                children: [
                  Text(
                    comment.comment,
                    maxLines: _expanded ? null : _collapsedLines,
                    overflow: _expanded ? null : TextOverflow.ellipsis,
                    style: ArchiveType.bodyRegular.copyWith(
                      color: tone.ink.withValues(alpha: 0.82),
                      fontSize: 16,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// `2024-05-01`
  static String _dateLabel(DateTime time) {
    final local = time.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)}';
  }
}

/// 圆形头像，无图占位。
class _Avatar extends StatelessWidget {
  const _Avatar({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return SizedBox(
      width: 36,
      height: 36,
      child: url.isEmpty
          ? CircleAvatar(
              backgroundColor: tone.raised,
              child: Icon(
                Icons.person_outline_rounded,
                color: tone.muted,
                size: 18,
              ),
            )
          : ClipOval(
              child: Image(
                image: CachedNetworkImageProvider(url),
                width: 36,
                height: 36,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => CircleAvatar(
                  backgroundColor: tone.raised,
                  child: Icon(
                    Icons.person_outline_rounded,
                    color: tone.muted,
                    size: 18,
                  ),
                ),
              ),
            ),
    );
  }
}
