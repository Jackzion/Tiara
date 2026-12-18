import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movies/data/models/anime_character.dart';
import 'package:movies/data/models/anime_staff.dart';
import 'package:movies/data/models/anime_trailer.dart';
import 'package:movies/state/subject_staff_provider.dart';
import 'package:movies/ui/screens/anime_detail/trailer.dart';
import 'package:movies/ui/theme/archive_tokens.dart';
import 'package:movies/ui/widgets/archive/archive_comments_section.dart';
import 'package:movies/ui/widgets/archive/archive_staff_list.dart';
import 'package:movies/ui/widgets/archive/archive_tab_bar.dart';
import 'package:movies/ui/widgets/archive/archive_ui.dart';
import 'package:movies/ui/widgets/horiz_cast.dart';

/// 详情页「条目关联」区块的页签。
enum _RelatedTab { trailers, characters, comments, staff }

/// 详情页「条目关联」区块：预告 / 角色 / 短评 / 制作人员。
///
/// 预告页签只在传入非空 [trailers] 时出现（TV 动画由调用方判断）；
/// 角色与制作人员来自 Bangumi 条目接口，短评复用
/// [ArchiveCommentsSection]（关掉它自己的区块头）。制作人员按页签
/// 懒加载，不打开不请求。
class AnimeRelatedSection extends ConsumerStatefulWidget {
  const AnimeRelatedSection({
    super.key,
    required this.subjectId,
    required this.characters,
    this.trailers = const [],
    this.onCharacterTap,
    this.onTrailerTap,
  });

  final int subjectId;
  final List<AnimeCharacter> characters;
  final List<AnimeTrailer> trailers;
  final ValueChanged<AnimeCharacter>? onCharacterTap;
  final ValueChanged<AnimeTrailer>? onTrailerTap;

  @override
  ConsumerState<AnimeRelatedSection> createState() =>
      _AnimeRelatedSectionState();
}

class _AnimeRelatedSectionState extends ConsumerState<AnimeRelatedSection> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  _RelatedTab _tab = _RelatedTab.characters;

  @override
  Widget build(BuildContext context) {
    final tabs = <({String label, _RelatedTab tab})>[
      if (widget.trailers.isNotEmpty) (label: '预告', tab: _RelatedTab.trailers),
      (label: '角色', tab: _RelatedTab.characters),
      (label: '短评', tab: _RelatedTab.comments),
      (label: '制作人员', tab: _RelatedTab.staff),
    ];
    // 页签集合可能因预告数据变化而变，当前页签不在集合里就回落到第一个
    final current = tabs.any((item) => item.tab == _tab)
        ? _tab
        : tabs.first.tab;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ArchiveSection(title: '条目关联', code: '04 / RELATED'),
        const SizedBox(height: 6),
        ArchiveTabBar(
          tabs: [for (final item in tabs) item.label],
          selectedIndex: tabs.indexWhere((item) => item.tab == current),
          onChanged: (index) => setState(() => _tab = tabs[index].tab),
        ),
        const SizedBox(height: 16),
        switch (current) {
          _RelatedTab.trailers => _TrailersTab(
            trailers: widget.trailers,
            onTrailerTap: widget.onTrailerTap,
          ),
          _RelatedTab.characters => _CharactersTab(
            characters: widget.characters,
            onCharacterTap: widget.onCharacterTap,
          ),
          _RelatedTab.comments => ArchiveCommentsSection(
            subjectId: widget.subjectId,
            showHeader: false,
          ),
          _RelatedTab.staff => _StaffTab(subjectId: widget.subjectId),
        },
      ],
    );
  }
}

/// 预告页签：横向胶片条（仅 TV 动画会有内容）。
class _TrailersTab extends StatelessWidget {
  const _TrailersTab({required this.trailers, this.onTrailerTap});

  final List<AnimeTrailer> trailers;
  final ValueChanged<AnimeTrailer>? onTrailerTap;

  @override
  Widget build(BuildContext context) {
    if (trailers.isEmpty) {
      return const _EmptyTab(code: 'NO TRAILERS', label: '暂无预告');
    }
    return Trailer(videos: trailers, onVideoTap: onTrailerTap ?? (_) {});
  }
}

/// 角色页签：横向角色卡（原「演职员」区）。
class _CharactersTab extends StatelessWidget {
  const _CharactersTab({required this.characters, this.onCharacterTap});

  final List<AnimeCharacter> characters;
  final ValueChanged<AnimeCharacter>? onCharacterTap;

  @override
  Widget build(BuildContext context) {
    if (characters.isEmpty) {
      return const _EmptyTab(code: 'NO CHARACTERS', label: '暂无角色数据');
    }
    return HorizontalCast(
      characters: characters,
      onCharacterTap: onCharacterTap,
    );
  }
}

/// 制作人员页签：懒加载 + 按职位优先级排序。
class _StaffTab extends ConsumerWidget {
  const _StaffTab({required this.subjectId});

  final int subjectId;

  /// 主创职位优先；不在表里的职位排在后面（多为分集 Staff）
  static const _priority = <String>[
    '原作',
    '导演',
    '副导演',
    '系列构成',
    '脚本',
    '人物设定',
    '副人物设定',
    '总作画监督',
    '作画监督',
    '主动画师',
    '音乐',
    '音乐制作',
    '音乐制作人',
    '主题歌',
    '动画制作',
    '动画制片人',
    '制片人',
    '企划',
    '企画',
    '美术监督',
    '美术设计',
    '色彩设计',
    '摄影监督',
    '音响监督',
    '音响',
    '剪辑',
    '分镜',
    '演出',
    '设定',
    '道具设计',
  ];

  int _rank(AnimeStaff staff) {
    for (var i = 0; i < _priority.length; i++) {
      if (staff.relation == _priority[i]) return i * 10;
    }
    for (var i = 0; i < _priority.length; i++) {
      if (staff.relation.startsWith(_priority[i])) return i * 10 + 5;
    }
    return _priority.length * 10 + 20;
  }

  int _compare(AnimeStaff a, AnimeStaff b) {
    final rank = _rank(a).compareTo(_rank(b));
    if (rank != 0) return rank;
    return a.name.compareTo(b.name);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final staffAsync = ref.watch(subjectStaffProvider(subjectId));
    final staff = staffAsync.value;
    if (staff != null) {
      if (staff.isEmpty) {
        return const _EmptyTab(code: 'NO STAFF', label: '暂无制作人员数据');
      }
      final sorted = [...staff]..sort(_compare);
      return ArchiveStaffList(
        staff: [
          for (final item in sorted)
            ArchiveStaffEntry(relation: item.relation, name: item.name),
        ],
      );
    }
    if (staffAsync.hasError) {
      return _StaffError(
        onRetry: () => ref.invalidate(subjectStaffProvider(subjectId)),
      );
    }
    return const _StaffSkeleton();
  }
}

/// 页签空态。
class _EmptyTab extends StatelessWidget {
  const _EmptyTab({required this.code, required this.label});

  final String code;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Center(
        child: ArchiveCode(
          '$code / $label',
          color: tone.muted.withValues(alpha: 0.7),
        ),
      ),
    );
  }
}

/// 制作人员骨架：码行 + 六条职位/人名占位。
class _StaffSkeleton extends StatelessWidget {
  const _StaffSkeleton();

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    Widget bar(double width) => Container(
      width: width,
      height: 10,
      decoration: BoxDecoration(
        color: tone.raised,
        borderRadius: BorderRadius.circular(2),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const ArchiveCode('PRODUCTION'),
            const Spacer(),
            ArchiveCode('LOADING', color: tone.muted),
          ],
        ),
        const SizedBox(height: 10),
        const ArchiveDivider(),
        for (var i = 0; i < 6; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(
              children: [
                SizedBox(width: 92, child: bar(56)),
                const SizedBox(width: 12),
                Expanded(child: bar(double.infinity)),
              ],
            ),
          ),
      ],
    );
  }
}

/// 制作人员加载失败：保留页签结构，就地重试。
class _StaffError extends StatelessWidget {
  const _StaffError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const ArchiveCode('PRODUCTION'),
            const Spacer(),
            ArchiveCode('加载失败', color: tone.error),
          ],
        ),
        const SizedBox(height: 10),
        const ArchiveDivider(),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Row(
            children: [
              Icon(Icons.wifi_off_rounded, color: tone.muted, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '制作人员加载失败，请检查网络后重试',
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
