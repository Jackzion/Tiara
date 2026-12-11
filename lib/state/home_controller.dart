import 'package:movies/data/models/calendar_day.dart';
import 'package:movies/providers.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'home_controller.g.dart';

/// 首页数据：一周放送周历（7 天）
class HomeState {
  const HomeState({this.days = const []});

  /// 周一到周日，[CalendarDay.animes] 按在看人数降序
  final List<CalendarDay> days;

  /// 本周总条目数
  int get total => days.fold(0, (sum, day) => sum + day.animes.length);

  /// 今天的放送
  CalendarDay? get today => days.where((day) => day.isToday).firstOrNull;
}

/// 首页控制器
/// 一次 `/calendar` 请求拿到 7 天分组；keepAlive + 记忆化保证 rebuild 不重拉
@Riverpod(keepAlive: true)
class HomeController extends _$HomeController {
  @override
  Future<HomeState> build() async {
    final repo = ref.read(animeRepositoryProvider);
    final days = await repo.getCalendarDays();
    return HomeState(days: days);
  }
}
