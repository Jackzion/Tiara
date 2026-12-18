import 'package:flutter_test/flutter_test.dart';
import 'package:movies/data/models/anime.dart';
import 'package:movies/data/models/anime_character.dart';
import 'package:movies/data/models/anime_details.dart';
import 'package:movies/data/models/anime_extras.dart';
import 'package:movies/data/models/anime_trailer.dart';
import 'package:movies/state/genre_controller.dart';
import 'package:movies/utils/utils.dart';

void main() {
  group('Anime.fromBangumi', () {
    test('解析搜索结果条目', () {
      final anime = Anime.fromBangumi({
        'id': 400602,
        'name': '葬送のフリーレン',
        'name_cn': '葬送的芙莉莲',
        'summary': '勇者一行的故事……',
        'date': '2023-09-29',
        'platform': 'TV',
        'images': {'large': 'https://lain.bgm.tv/pic/cover/l/x.jpg'},
        'rating': {'rank': 42, 'score': 8.5},
        'eps': 28,
      });

      expect(anime.animeId, 400602);
      expect(anime.bangumiId, 400602);
      expect(anime.title, '葬送的芙莉莲');
      expect(anime.titleJapanese, '葬送のフリーレン');
      expect(anime.imageUrl, 'https://lain.bgm.tv/pic/cover/l/x.jpg');
      expect(anime.image, anime.imageUrl);
      expect(anime.score, 8.5);
      expect(anime.rank, 42);
      expect(anime.episodes, 28);
      expect(anime.aired, DateTime(2023, 9, 29));
    });

    test('解析日历条目（air_date 与顶层 rank）', () {
      final anime = Anime.fromBangumi({
        'id': 456080,
        'name': 'テスト',
        'name_cn': '测试动画',
        'air_date': '2026-07-06',
        'rank': 9953,
        'rating': {'score': 4.9},
        'collection': {'doing': 1405},
        'images': {'large': 'https://lain.bgm.tv/pic/cover/l/y.jpg'},
      });

      expect(anime.title, '测试动画');
      expect(anime.aired, DateTime(2026, 7, 6));
      expect(anime.rank, 9953);
      expect(anime.score, 4.9);
      expect(anime.doing, 1405);
    });

    test('name_cn 为空时回退日文名', () {
      final anime = Anime.fromBangumi({
        'id': 1,
        'name': 'Cowboy Bebop',
        'name_cn': '',
      });
      expect(anime.title, 'Cowboy Bebop');
    });
  });

  group('Anime.fromNextSubject', () {
    test('解析 Next SlimSubject（动画）', () {
      final anime = Anime.fromNextSubject({
        'id': 554779,
        'name': '生徒会にも穴はある！',
        'nameCN': '学生会也有洞！',
        'type': 2,
        'info': '12话 / 2026年10月3日 / 龍輪直征 / むちまろ / 今村亮',
        'rating': {'rank': 395, 'score': 7.82, 'total': 4385},
        'platform': {'id': 1, 'type': 'TV'},
        'images': {'large': 'https://lain.bgm.tv/pic/cover/l/x.jpg'},
      });

      expect(anime.bangumiId, 554779);
      expect(anime.title, '学生会也有洞！');
      expect(anime.titleJapanese, '生徒会にも穴はある！');
      expect(anime.image, 'https://lain.bgm.tv/pic/cover/l/x.jpg');
      expect(anime.aired, DateTime(2026, 10, 3));
      expect(anime.episodes, 12);
      expect(anime.score, 7.82);
      expect(anime.rank, 395);
      expect(anime.type, 'TV');
      expect(anime.subjectType, 2);
    });

    test('解析 Next SlimSubject（书籍：ISO 日期与话数）', () {
      final anime = Anime.fromNextSubject({
        'id': 41437,
        'name': 'スピリットサークル',
        'nameCN': '魂环',
        'type': 1,
        'info': '45话 / 2012-12-10 / 水上悟志 / 少年画報社',
        'rating': {'rank': 188, 'score': 8.35},
        'platform': {'id': 1001, 'type': 'Comic'},
        'images': {'large': 'https://lain.bgm.tv/pic/cover/l/y.jpg'},
      });

      expect(anime.aired, DateTime(2012, 12, 10));
      expect(anime.episodes, 45);
      expect(anime.subjectType, 1);
      expect(anime.type, 'Comic');
    });

    test('info 无话数/日期时不报错', () {
      final anime = Anime.fromNextSubject({
        'id': 1,
        'name': 'Test',
        'nameCN': '',
        'type': 2,
        'info': '2026年10月3日 / 导演',
      });

      expect(anime.title, 'Test');
      expect(anime.aired, DateTime(2026, 10, 3));
      expect(anime.episodes, isNull);
    });
  });

  group('GenrePageState.pageSize', () {
    test('默认 v0 搜索 10 条/页', () {
      expect(const GenrePageState().pageSize, 10);
    });

    test('热度 + 无关键词 + 具体分类走 Next 24 条/页', () {
      const state = GenrePageState(
        selectedSort: Sorting.heat,
        typeFilter: SubjectTypeFilter.anime,
      );
      expect(state.pageSize, 24);
    });

    test('热度 + 关键词仍走 v0 10 条/页', () {
      const state = GenrePageState(
        selectedSort: Sorting.heat,
        keyword: 'CLANNAD',
        typeFilter: SubjectTypeFilter.anime,
      );
      expect(state.pageSize, 10);
    });

    test('热度 + 全部分类无法走 Next，仍 10 条/页', () {
      const state = GenrePageState(selectedSort: Sorting.heat);
      expect(state.pageSize, 10);
    });
  });

  group('AnimeDetails.fromBangumi', () {
    test('解析详情并提取标签（跳过年份/放送形式）', () {
      final details = AnimeDetails.fromBangumi({
        'id': 400602,
        'name': '葬送のフリーレン',
        'name_cn': '葬送的芙莉莲',
        'summary': '简介……',
        'date': '2023-09-29',
        'platform': 'TV',
        'eps': 28,
        'total_episodes': 28,
        'images': {'large': 'https://lain.bgm.tv/pic/cover/l/x.jpg'},
        'rating': {'rank': 42, 'score': 8.5},
        'collection': {'wish': 10, 'collect': 20, 'doing': 5},
        'tags': [
          {'name': '奇幻', 'count': 338},
          {'name': '2023', 'count': 318},
          {'name': 'TV', 'count': 238},
          {'name': 'MADHouse', 'count': 232},
          {'name': '旅行', 'count': 219},
        ],
      });

      expect(details.bangumiId, 400602);
      expect(details.displayTitle, '葬送的芙莉莲');
      expect(details.imageUrl, 'https://lain.bgm.tv/pic/cover/l/x.jpg');
      expect(details.synopsis, '简介……');
      expect(details.year, 2023);
      expect(details.episodes, 28);
      expect(details.members, 35);
      expect(details.genres?.map((g) => g.name).toList(), [
        '奇幻',
        'MADHouse',
        '旅行',
      ]);
      expect(details.genres?.map((g) => g.count).toList(), [338, 232, 219]);
    });
  });

  group('AnimeCharacter.fromBangumi', () {
    test('解析角色与声优', () {
      final entry = AnimeCharacter.fromBangumi({
        'id': 161303,
        'name': 'フリーレン',
        'relation': '主角',
        'images': {'large': 'https://lain.bgm.tv/pic/crt/l/a.jpg'},
        'actors': [
          {
            'id': 21526,
            'name': '種﨑敦美',
            'images': {'large': 'https://lain.bgm.tv/pic/crt/l/b.jpg'},
            'career': ['seiyu'],
          },
        ],
      });

      expect(entry.character?.name, 'フリーレン');
      expect(entry.character?.imageUrl, 'https://lain.bgm.tv/pic/crt/l/a.jpg');
      expect(entry.role, '主角');
      expect(entry.voiceActors?.single.name, '種﨑敦美');
      expect(entry.voiceActors?.single.language, '日语');
    });
  });

  group('AnimeExtras', () {
    test('缓存 JSON 往返', () {
      const extras = AnimeExtras(
        bannerImage: 'https://s4.anilist.co/banner.jpg',
        youtubeId: 'tR8YH0G67Rk',
        trailerSite: 'youtube',
        trailerThumbnail: 'https://i.ytimg.com/vi/tR8YH0G67Rk/hqdefault.jpg',
      );
      final restored = AnimeExtras.fromJson(extras.toJson());
      expect(restored.bannerImage, 'https://s4.anilist.co/banner.jpg');
      expect(restored.youtubeId, 'tR8YH0G67Rk');
      expect(restored.trailerSite, 'youtube');
      expect(
        restored.trailerThumbnail,
        'https://i.ytimg.com/vi/tR8YH0G67Rk/hqdefault.jpg',
      );
    });
  });

  group('AnimeTrailer', () {
    test('AniList trailer 解析与直链拼接', () {
      final trailer = AnimeTrailer.fromAniList({
        'id': 'OhNwckCLzis',
        'site': 'youtube',
        'thumbnail': 'https://i.ytimg.com/vi/OhNwckCLzis/hqdefault.jpg',
      });
      expect(trailer.youtubeId, 'OhNwckCLzis');
      expect(trailer.site, 'youtube');
      expect(
        trailer.imageUrl,
        'https://i.ytimg.com/vi/OhNwckCLzis/hqdefault.jpg',
      );
      expect(trailer.videoUrl, 'https://www.youtube.com/watch?v=OhNwckCLzis');
      expect(
        trailer.thumbnailUrl,
        'https://i.ytimg.com/vi/OhNwckCLzis/hqdefault.jpg',
      );
    });

    test('无远端缩略图时按 YouTube ID 拼 hqdefault', () {
      const trailer = AnimeTrailer(title: 'PV', youtubeId: 'abc123');
      expect(
        trailer.thumbnailUrl,
        'https://img.youtube.com/vi/abc123/hqdefault.jpg',
      );
      expect(trailer.videoUrl, 'https://www.youtube.com/watch?v=abc123');
    });

    test('Dailymotion 源走 dailymotion 链接', () {
      const trailer = AnimeTrailer(
        title: 'PV',
        youtubeId: 'x7tdf0k',
        site: 'dailymotion',
      );
      expect(trailer.isDailymotion, isTrue);
      expect(trailer.videoUrl, 'https://www.dailymotion.com/video/x7tdf0k');
    });
  });
}
