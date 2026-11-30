import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:movies/data/models/anime_character.dart';
import 'package:movies/ui/widgets/archive/archive_ui.dart';

/// 横向滚动的角色列表组件
/// 使用 GridView 展示角色头像和名字
/// 可选 [onCharacterTap]：点击角色卡回调（详情页用它弹出角色详情）；
/// 不传则卡片不可点，组件保持纯展示、可复用。
class HorizontalCast extends StatelessWidget {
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
  Widget build(BuildContext context) {
    if (characters.isEmpty) {
      return const SizedBox.shrink();
    }

    return SizedBox(
      height: 140,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: characters.length,
        itemBuilder: (context, index) {
          final character = characters[index];
          final characterInfo = character.character;
          final imageUrl = characterInfo?.imageUrl ?? '';
          final name = characterInfo?.name ?? '';

          return Padding(
            padding: const EdgeInsets.only(right: 12),
            child: PressableScale(
              onTap: onCharacterTap == null
                  ? null
                  : () => onCharacterTap!(character),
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
                          : const CircleAvatar(
                              child: Icon(Icons.person),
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
    );
  }
}
