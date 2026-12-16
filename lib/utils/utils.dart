import 'dart:io';

import 'package:flutter/material.dart';
import 'package:movies/data/models/anime_trailer.dart';
import 'package:movies/data/database/models/database_models.dart';

/// 是否为桌面平台（Windows / macOS / Linux）
bool isDesktop() {
  return Platform.isWindows || Platform.isMacOS || Platform.isLinux;
}

Widget addVerticalSpace(double amount) {
  return SizedBox(height: amount);
}

Widget addHorizontalSpace(double amount) {
  return SizedBox(width: amount);
}

/// 动漫点击回调类型
typedef OnAnimeTap = void Function(int animeId, String? heroTag);

/// 预告片点击回调类型
typedef OnAnimeTrailerTap = void Function(AnimeTrailer trailer);

/// 收藏结果点击回调类型
typedef OnFavoriteResultsTap = void Function(DBFavorite favorite);

String youtubeUrlFromId(String videoId) {
  return 'https://www.youtube.com/watch?v=$videoId';
}

/// Bangumi v0 搜索结果每页条数
const int animeSearchPageSize = 10;

/// Bangumi Next `/p1/subjects` 浏览接口每页固定条数（只支持 page，没有 limit）
const int nextBrowsePageSize = 24;

/// 排序方式枚举
enum Sorting {
  aToz(name: 'A-Z'),
  zToa(name: 'Z-A'),
  rating(name: 'Rating'),
  year(name: 'Year'),

  /// 热度：分类页无关键词时走 Next `/p1/subjects?sort=trends`，
  /// 有关键词时仍走 v0 search（sort=heat，按收藏人数）。
  heat(name: 'Heat');

  const Sorting({required this.name});
  final String name;
}
