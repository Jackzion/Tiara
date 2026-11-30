import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:movies/data/models/anime_character.dart';
import 'package:movies/ui/theme/archive_tokens.dart';
import 'package:movies/ui/widgets/archive/archive_ui.dart';

/// 横向滚动的角色列表组件
/// 使用 GridView 展示角色头像和名字
/// 可选 [onCharacterTap]：点击角色卡回调（详情页用它弹出角色详情）；
/// 不传则卡片不可点，组件保持纯展示、可复用。
///
/// 角色多时超出宽度，底部有一条常驻横向滚动条，提示还能往右翻。
class HorizontalCast extends StatefulWidget {
  /// 角色信息列表
  final List<AnimeCharacter> characters;

  /// 点击角色卡回调
  final ValueChanged<AnimeCharacter>? onCharacterTap;

  const HorizontalCast({
    required this.characters,
    this.onCharacterTap,
    super.key,
  });

  @override
  State<HorizontalCast> createState() => _HorizontalCastState();
}

class _HorizontalCastState extends State<HorizontalCast> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final characters = widget.characters;
    if (characters.isEmpty) {
      return const SizedBox.shrink();
    }
    final tone = ArchiveTone.of(context);

    return SizedBox(
      height: 146,
      child: Scrollbar(
        controller: _controller,
        thumbVisibility: true,
        thickness: 3,
        radius: const Radius.circular(2),
        child: ListView.builder(
          controller: _controller,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          itemCount: characters.length,
          itemBuilder: (context, index) {
            final character = characters[index];
            final characterInfo = character.character;
            final imageUrl = characterInfo?.imageUrl ?? '';
            final name = characterInfo?.name ?? '';

            return Padding(
              padding: const EdgeInsets.only(right: 12),
              child: PressableScale(
                onTap: widget.onCharacterTap == null
                    ? null
                    : () => widget.onCharacterTap!(character),
                child: SizedBox(
                  width: 110,
                  child: Column(
                    children: [
                      SizedBox(
                        width: 80,
                        height: 80,
                        child: imageUrl.isNotEmpty
                            ? ClipOval(
                                child: Image(
                                  image: CachedNetworkImageProvider(imageUrl),
                                  width: 140,
                                  height: 140,
                                  fit: BoxFit.cover,
                                  alignment: Alignment.topCenter,
                                ),
                              )
                            : CircleAvatar(
                                backgroundColor: tone.raised,
                                child: Icon(
                                  Icons.person,
                                  color: tone.muted,
                                  size: 26,
                                ),
                              ),
                      ),
                      const SizedBox(height: 4),
                      SizedBox(
                        width: 80,
                        child: Text(
                          name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.labelSmall,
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
