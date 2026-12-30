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
///   不随窗口宽度变成带文字标签的 extended 形态；设置项单独钉在导航轨底部）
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
    FavoriteScreen(),
    GenreScreen(),
    GalleryScreen(),
    SettingsScreen(),
  ];

  static const _navDestinations = <NavigationDestination>[
    NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
    NavigationDestination(icon: Icon(Icons.favorite), label: 'Favorites'),
    NavigationDestination(icon: Icon(Symbols.tag), label: 'Genre'),
    NavigationDestination(icon: Icon(Symbols.photo_library), label: 'Gallery'),
    NavigationDestination(
      icon: Icon(Icons.settings_outlined),
      label: 'Settings',
    ),
  ];

  /// 设置页在 [_screens] / [_navDestinations] 中的下标（第 5 项）
  static const _settingsIndex = 4;

  /// 左侧导航轨的普通项；设置项不在这里，由 [_MainNavigationRail] 钉在底部
  static const _railDestinations = <NavigationRailDestination>[
    NavigationRailDestination(icon: Icon(Icons.home), label: Text('Home')),
    NavigationRailDestination(
      icon: Icon(Icons.favorite),
      label: Text('Favorites'),
    ),
    NavigationRailDestination(icon: Icon(Icons.tag), label: Text('Genre')),
    NavigationRailDestination(
      icon: Icon(Icons.photo_library_outlined),
      label: Text('Gallery'),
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
              builder: (_) => _MainNavigationRail(
                destinations: _railDestinations,
                // 选中设置页时顶部 4 项都不高亮（selectedIndex 必须落在列表范围内）
                selectedIndex: currentIndex < _railDestinations.length
                    ? currentIndex
                    : null,
                onDestinationSelected: _onNavSelected,
                settingsSelected: currentIndex == _settingsIndex,
                onSettingsTap: () => _onNavSelected(_settingsIndex),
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
              builder: (_) => NavigationBar(
                destinations: _navDestinations,
                selectedIndex: currentIndex,
                onDestinationSelected: _onNavSelected,
                labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
              ),
            ),
          },
        ),
      ),
    );
  }
}

/// 左侧导航轨：普通项从顶部排列，设置单独钉在底部。
///
/// 包里 `AdaptiveScaffold.standardNavigationRail` 没有透出 `trailingAtBottom`，
/// 其 `trailing` 只会紧跟在普通项后面，所以这里直接用 [NavigationRail]；
/// 外层宽度（72）与内边距（8）保持与 `standardNavigationRail` 一致。
class _MainNavigationRail extends StatelessWidget {
  const _MainNavigationRail({
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.settingsSelected,
    required this.onSettingsTap,
  });

  final List<NavigationRailDestination> destinations;
  final int? selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final bool settingsSelected;
  final VoidCallback onSettingsTap;

  @override
  Widget build(BuildContext context) {
    final railTheme = NavigationRailTheme.of(context);
    return Padding(
      padding: const EdgeInsets.all(8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: SizedBox(
                  width: 72,
                  child: NavigationRail(
                    backgroundColor: railTheme.backgroundColor,
                    selectedIndex: selectedIndex,
                    onDestinationSelected: onDestinationSelected,
                    destinations: destinations,
                    labelType: NavigationRailLabelType.none,
                    groupAlignment: -1,
                    trailingAtBottom: true,
                    trailing: _RailSettingsButton(
                      selected: settingsSelected,
                      onTap: onSettingsTap,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 导航轨底部的设置入口：外观对齐 NavigationRail 的普通项（无文字标签，
/// 选中时显示 56×32 胶囊指示底 + 高亮图标）。
class _RailSettingsButton extends StatelessWidget {
  const _RailSettingsButton({required this.selected, required this.onTap});

  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final railTheme = NavigationRailTheme.of(context);
    final tone = ArchiveTone.of(context);
    final iconTheme = selected
        ? (railTheme.selectedIconTheme ?? IconTheme.of(context))
        : (railTheme.unselectedIconTheme ?? IconTheme.of(context));
    final indicatorColor =
        railTheme.indicatorColor ?? theme.colorScheme.secondaryContainer;

    return Semantics(
      button: true,
      selected: selected,
      label: 'Settings',
      child: Tooltip(
        message: 'Settings',
        child: InkWell(
          onTap: onTap,
          customBorder: const StadiumBorder(),
          child: SizedBox(
            width: 72,
            height: 44,
            child: Center(
              child: AnimatedContainer(
                duration: ArchiveMotion.contact,
                curve: ArchiveMotion.ease,
                width: 56,
                height: 32,
                decoration: ShapeDecoration(
                  shape: const StadiumBorder(),
                  color: selected ? indicatorColor : Colors.transparent,
                ),
                child: Icon(
                  Icons.settings_outlined,
                  size: iconTheme.size ?? 24,
                  color: iconTheme.color ?? tone.muted,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
