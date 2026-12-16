import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_adaptive_scaffold/flutter_adaptive_scaffold.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:movies/state/main_nav_index.dart';
import 'package:movies/ui/screens/favorites/favorite_screen.dart';
import 'package:movies/ui/screens/gallery/gallery_screen.dart';
import 'package:movies/ui/screens/genres/genre_screen.dart';
import 'package:movies/ui/screens/home/home_screen.dart';
import 'package:movies/ui/screens/settings/settings_screen.dart';
import 'package:movies/ui/theme/theme.dart';

/// 主框架：AdaptiveLayout 三槽位
/// primaryNavigation — 中屏及以上左侧 NavigationRail（**固定不展开**：只显示图标，
///   不随窗口宽度变成带文字标签的 extended 形态）
/// body — 当前页面
/// bottomNavigation — 小屏底部导航
@RoutePage(name: 'MainRoute')
class MainScreen extends ConsumerStatefulWidget {
  const MainScreen({super.key});

  @override
  ConsumerState<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends ConsumerState<MainScreen> {
  /// 缓存页面，避免切换时反复重建（第 5 个是设置）
  late final List<Widget> _screens = const [
    HomeScreen(),
    GenreScreen(),
    FavoriteScreen(),
    GalleryScreen(),
    SettingsScreen(),
  ];

  static const _navDestinations = <NavigationDestination>[
    NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
    NavigationDestination(icon: Icon(Symbols.genres), label: 'Genre'),
    NavigationDestination(icon: Icon(Icons.favorite), label: 'Favorites'),
    NavigationDestination(icon: Icon(Symbols.photo_library), label: 'Gallery'),
    NavigationDestination(
      icon: Icon(Icons.settings_outlined),
      label: 'Settings',
    ),
  ];

  static const _railDestinations = <NavigationRailDestination>[
    NavigationRailDestination(icon: Icon(Icons.home), label: Text('Home')),
    NavigationRailDestination(icon: Icon(Icons.tag), label: Text('Genre')),
    NavigationRailDestination(
      icon: Icon(Icons.favorite),
      label: Text('Favorites'),
    ),
    NavigationRailDestination(
      icon: Icon(Icons.photo_library_outlined),
      label: Text('Gallery'),
    ),
    NavigationRailDestination(
      icon: Icon(Icons.settings_outlined),
      label: Text('Settings'),
    ),
  ];

  void _onNavSelected(int navIndex) {
    ref.read(currentNavIndexProvider.notifier).goTo(navIndex);
  }

  @override
  Widget build(BuildContext context) {
    // 当前导航下标
    final currentIndex = ref.watch(currentNavIndexProvider);
    return Scaffold(
      backgroundColor: ArchiveTone.of(context).pageEnd,
      body: AdaptiveLayout(
        // 左侧导航轨：600 及以上都显示（medium 只覆盖 600–840，改成 mediumAndUp
        // 一次覆盖所有宽度；不要再用 mediumLargeAndUp 分档，那样只会得到 extended）
        primaryNavigation: SlotLayout(
          config: <Breakpoint, SlotLayoutConfig>{
            Breakpoints.mediumAndUp: SlotLayout.from(
              key: const Key('primaryNavigation'),
              builder: (_) => AdaptiveScaffold.standardNavigationRail(
                destinations: _railDestinations,
                selectedIndex: currentIndex,
                onDestinationSelected: _onNavSelected,
              ),
            ),
          },
        ),
        // 正文：当前页面（smallAndUp 无上限，覆盖所有宽度）
        body: SlotLayout(
          config: <Breakpoint, SlotLayoutConfig>{
            Breakpoints.smallAndUp: SlotLayout.from(
              key: const Key('body'),
              builder: (_) => _screens[currentIndex],
            ),
          },
        ),
        // 底部导航：仅小屏
        bottomNavigation: SlotLayout(
          config: <Breakpoint, SlotLayoutConfig>{
            Breakpoints.small: SlotLayout.from(
              key: const Key('bottomNavigation'),
              builder: (_) => AdaptiveScaffold.standardBottomNavigationBar(
                destinations: _navDestinations,
                currentIndex: currentIndex,
                onDestinationSelected: _onNavSelected,
              ),
            ),
          },
        ),
      ),
    );
  }
}
