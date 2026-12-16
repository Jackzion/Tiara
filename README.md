# Tiara（Movies / Anime）

Flutter 跨端动漫 / 漫画 / 轻小说档案与阅读应用：新番周历、追更、规则源看番与看图、wenku8 读小说、按作品归档的图库。数据主源为 **Bangumi**，宽幅横幅 / PV 由 **AniList** 按需补充；漫画走 Kazumi 规则（QuickJS），小说走轻小说文库（wenku8）。

![首页演示](docs/screenshot-home.png)

## 功能概览

### 首页 · 新番周历 + 追更
- **新番周历**：`/calendar` 一次请求按周一分组；**今天默认展开**成 Wrap 卡片架（封面 + 评分角标，按可用宽度换行、全部展示），其他天折叠成「星期 + 日期 + 三张叠放小封面 + N 部」，点一天切换展开
- **追更三列**：`TV / 番剧`、`COMIC / 漫画`、`NOVEL / 小说`，显示全部追更条目（有更新的排前 + 苔绿标记），点条目进详情（漫画 / 小说也可直接读最新）
- 首页只发 **1 个请求**（`/calendar`）

### 收藏 · 继续观看 + 收藏与追更
- 顶部 `01 / RESUME` 继续观看（Wrap 卡片，带进度条，全部展示）
- 下面是一条「收藏与追更」合并列表：**有更新的排最前**，其余按最近阅读；每页 12 条 + 底部 `archive_pager`
- 行内动作随状态变：有更新 → 「读最新」（直接进最新一话 / 一集），否则「阅读」（回上次位置）；收藏中可「取消收藏」，读过未收藏显示「未收藏」

### 详情
- 海报与信息栏、章节 / 标签、角色与声优、角色详情（含吐槽页签）、条目短评、预告
- 「LAST / 第 N 集」右侧的 **UPDATE 批注**：检查过且确有新内容时才出现（苔绿），发现更新时弹一条 toast
- 收藏按钮（本地持久化）

### 追更（点开即检查 + 活性窗口轮询）
- **点开即检查**（优先）：漫画 / 小说阅读器**复用已加载的章节表**（零额外请求）；番剧详情页首屏后 300ms 打一次 `GET /v0/episodes`，**数 `airdate <= 今天` 的条数**（`eps` / `total_episodes` 是预定总集数，季度内不变，不能用来判更新）；同一部 5 分钟内不重复
- **后台轮询**（兜底）：每 12 分钟查一部（约 6 小时 30 个请求）；活性窗口 番 30 天 / 漫画 180 天 / 小说 365 天，**窗口外降到 7 天一次探活**；连续失败 3 次冷却 1 小时；首轮延后 45 秒
- 判定：首次只建基线不报更新；番剧比「已播话数 > 看到第几集」；漫画 / 小说比「最新单元 id」；总数变少（源删章 / 重排）只更新基线

### 图库（第 4 个导航 tab）
- 左栏是磁盘路径的镜像：`TIARA / COMIC|NOVEL → 作品 → 话`（作品可折叠）+ 搜索框
- 搜索：作品名 / 文件名 / bangumi id（250ms 防抖）；无搜索时显示全部
- 主区：面包屑 + 标题 + 网格 / 列表切换 + 分页（24 条 / 页，网格内滚动）；列数随宽度自适应 1–4
- 卡片悬停浮出「显示位置 / 删除」；删除需确认，删后 toast，文件与索引行一起删
- **大图查看器**：`showGeneralDialog` 全屏，翻页 + 缩放（1–5x）+ 整页 / 宽适应 + 键盘 Esc / ← / →
- 保存图片时直接把索引写进 `gallery_image`（`ImageSaver`），进入图库时扫盘补齐历史文件

### 漫画 / 小说阅读器
- 漫画：Kazumi 规则（QuickJS 引擎）搜索 / 章节 / 图片加载与预取、双档缩放、保存图片
- 小说：轻小说文库（wenku8），滚动阅读与分页阅读、字号 / 行距 / 纸张设置、段落高亮、保存插图
- 阅读器打开时顺手更新追更基线（漫画 / 小说零额外请求）

### 播放与取流
- **正片（规则源）**
  - 支持导入 Kazumi 规则（单条 JSON / JSON 数组 / 多行 / `kazumi://` 链接）
  - 选源面板：多规则并行搜索，展示各源状态与结果
  - 线路 / 分集解析，跨集切换
  - 无头 WebView（Windows）钩页面里的 m3u8 / mp4 直链，交给 `media_kit` 播放
  - 按规则携带 UA / Referer 请求头
- **预告片 / PV（YouTube）**
  - `youtube_explode_dart` 解析 YouTube 直链并播放（下载 / 取流支持）
  - 与正片播放闭环同一套 `VideoPage`
- 系统代理：WebView2 走系统代理；`youtube_explode` / mpv 可按需接管

### 平台与界面
- 5 个导航槽位：**Home / Genre / Favorites / Gallery / Settings**；小屏底部栏，中大屏 NavigationRail（固定标准形态，不随窗宽变 extended）
- 桌面窗口最小 700×600；主题「纸与档案（Paper & Archive）」（纸底 / 墨字 / 发丝线）；设置页可切换 **浅色 / 深色**（prefs 持久化，启动时预读避免首帧闪烁）
- 设置页：外观（浅 / 深主题）+ 规则管理（Kazumi 规则导入 / 启停 / 删除）
- 全局搜索（悬浮唤起层，Ctrl+K）、Toast 队列、`Archive*` 档案风组件
- 可执行文件名：Windows 为 **`tiara.exe`**（见下方「Windows 注意」）
- Web：`sqlite3.wasm` + `drift_worker.js`，收藏可跨刷新保留

## 历史与致谢

开发过程中借鉴 / 依赖了以下项目，在此致谢：

> **Mastering Flutter: Learn to develop Flutter apps for iOS, Android, desktop and web**  
> — Kevin Moore

书中以 TMDB 电影应用为例的工程实践（数据库分层、自适应布局、桌面窗口限制、Web + Drift 等），在本项目里改编为 Bangumi / AniList 动漫场景。

> **[flutter-webview-windows](https://github.com/jnschulze/flutter-webview-windows)**  
> Windows 无头 WebView 能力。本项目用它在页面内拦截 / 提取正片 m3u8、mp4 直链，再交给 `media_kit` 播放。

> **[youtube_explode_dart](https://github.com/Hexer10/youtube_explode_dart)**  
> YouTube 流解析。预告片 / PV 的下载与取流支持基于该库，绕过 blob/MSE，拿到可播放直链。

## 技术栈

- **Flutter**（Dart SDK `^3.13.2`）
- 状态与路由：`flutter_riverpod` 3（含 codegen）、`auto_route` 11
- 网络：`dio`、`http`（Bangumi REST + Next + AniList GraphQL + wenku8 App API）
- 规则引擎：自研 Rule Engine（搜索 / 线路 / 分集），兼容 Kazumi 规则 JSON；`flutter_qjs` 执行漫画图源 JS
- 取流与播放：`webview_windows`（无头取正片直链）、`youtube_explode_dart`、`media_kit` / `media_kit_video`
- 本地存储：`drift` 2.x + `drift_flutter`（`library_entry` / `subject_cache` / `gallery_image`）；`shared_preferences`
- UI：`material_symbols_icons`、`cached_network_image`、`flutter_adaptive_scaffold`、`desktop_window` / `window_manager`；主题令牌见 `lib/ui/theme/archive_tokens.dart`
- 图标：`flutter_launcher_icons`

## 项目结构

```text
lib/
├── main.dart                    # 入口（窗口尺寸、日志、代理、启动追更调度）
├── providers.dart               # Riverpod：API / Repository / animeDatabase（codegen）
├── data/
│   ├── api/                     # bangumi / bangumi_next / anilist / wenku8 + 拦截器
│   ├── database/
│   │   ├── drift/               # anime_database.dart（表与迁移）
│   │   │                        # gallery_dao / library_entry_dao / subject_cache_dao
│   │   │                        # dao_providers（DAO 的普通 Provider）
│   │   └── models/              # 值对象：DBFavorite、LibraryResume、GalleryWork…
│   ├── models/                  # Anime、AnimeDetails、CalendarDay、PlayContext…
│   ├── parsing/                 # 搜索结果 / 分集解析
│   └── repositories/            # anime / favorite / library / gallery / comic / novel / anime_cache
├── services/
│   ├── follow/                  # FollowTracker / FollowScheduler / AnimeEpisodeSource
│   ├── gallery/                 # GalleryIndexer + providers
│   ├── image_saver/             # 保存图片 + 写图库索引 + 图库根目录
│   ├── comic_source/、js/       # 漫画图源规则（QuickJS）
│   ├── novel/                   # 小说取文 / 分页
│   ├── commic/                  # 漫画图片加载器
│   └── video_source/            # 无头 WebView 取流、YouTube 取流
├── state/                       # Riverpod 控制器（阅读器 / 详情 / 搜索 / 收藏…）
├── router/                      # auto_route 路由
└── ui/
    ├── theme/                   # archive_tokens（纸与档案）+ theme
    ├── main_screen.dart         # 4 个导航槽位：Home / Genre / Favorites / Gallery
    ├── screens/                 # home / genres / favorites / gallery / anime_detail
    │                            #   / comic_reader / novel_reader / videos / source_sheet …
    └── widgets/                 # 档案组件、toast、阅读器组件
```

### 数据层

三张表，三个 DAO（全部 typed drift，不写裸 SQL）：

| DAO | 表 | 负责 |
|---|---|---|
| `LibraryEntryDao` | `library_entry` | 收藏、续看 / 续读指针、追更五列（`latest_*` / `follow_*`） |
| `SubjectCacheDao` | `subject_cache` | 详情快照缓存 + 按天滚动清理（保留 library 条目） |
| `GalleryDao` | `gallery_image` | 图库索引（聚合 / 分页 / upsert / 批删） |

唯一持有连接的是 `providers.dart` 的 `animeDatabase`；DAO 由 `dao_providers.dart` 的普通 `Provider` 提供，仓库直接依赖 DAO。

## 跑起来

环境：Flutter SDK（Dart `^3.13.2`），目标平台任选（Windows / Android / Web；macOS / Linux 未维护）。

```bash
flutter pub get
dart run tool/sync_web_assets.dart   # 同步 Web 端 Drift 资源到 web/

flutter run                 # 默认设备
flutter run -d chrome       # Web
flutter run -d windows      # 桌面（正片 WebView 取流主要在 Windows 验证）
flutter run -d android
```

**改了下面这些要重跑 codegen**（生成的 `*.g.dart` 不入库）：

```bash
dart run build_runner build --delete-conflicting-outputs
```
- `lib/data/database/drift/anime_database.dart`（表定义）
- `lib/providers.dart` / `lib/state/*.dart`（`@Riverpod` provider）
- `lib/router/**`（`@RoutePage` 页面）

生成各平台启动图标（可选）：

```bash
dart run flutter_launcher_icons
```

### Web 说明

Web 端 Drift 依赖两个静态资源：

- `web/sqlite3.wasm` — 浏览器里的 SQLite（WASM）
- `web/drift_worker.js` — Drift 后台 worker

从 pub 缓存同步（`pub get` 后执行一次，升级 `drift` 后建议再跑）：

```bash
dart run tool/sync_web_assets.dart
```

`AnimeDatabase` 通过 `drift_flutter` 的 `driftDatabase()` + `DriftWebOptions` 自动切换原生 / Web。

### Windows 注意 ⚠️

**可执行文件名是 `tiara.exe`**（`windows/CMakeLists.txt` 的 `BINARY_NAME`）；`tool/kill-stale-app.ps1`、`tool/prepare-run.ps1` 里的 exe 名需与它一致（换名时两处一起改）。

使用插件时需开启「开发人员模式」，否则可能报 symlink 相关错误：

`Win + I` → 搜索「开发者设置」→ 打开「开发人员模式」。

无头 WebView 取流依赖 WebView2 运行时（Windows 10/11 一般自带）。

**构建脚本**：

- `tool/prepare-run.ps1` — F5 / 启动前准备：结束残留的 `tiara.exe`（否则它锁着 WebView2Loader.dll，MSBuild 覆盖失败 MSB3021 或 MSB3027），并准备 `.tmp` 作为低完整性终端下的 TEMP
- `tool/restore-webview-nuget.ps1` — 预置 `webview_windows` 的两个 NuGet 包（见下）

**WebView2 / NuGet 依赖**：`webview_windows` 默认在 CMake 构建时用 `nuget.exe` 下载 `Microsoft.Windows.ImplementationLibrary` 和 `Microsoft.Web.WebView2`。如果本机 `nuget` CLI 故障（例如报 `Unable to obtain lock file access on ...\NuGetScratch\lock`，连 `nuget sources list` 都失败），构建会停在 `webview_windows_DEPENDENCIES_DOWNLOAD` 的 **MSB3073**。

插件只检查 `build\windows\x64\packages\` 下两个 `.targets` 是否存在，存在就**完全跳过 nuget**。所以：

```powershell
# 正常直接构建（build\ 里已有包时无需任何额外步骤）
flutter build windows

# flutter clean 之后（build\ 被删掉），先补包再构建
flutter clean
powershell -NoProfile -ExecutionPolicy Bypass -File tool\restore-webview-nuget.ps1
flutter build windows
```

`restore-webview-nuget.ps1` 是幂等的：优先用本地缓存 `%LOCALAPPDATA%\TiaraBuildCache\nupkgs` 里的 `.nupkg`，没有才从 nuget.org 下载；解压到 `build\windows\x64\packages\<包名>\`（等价于 `nuget install -ExcludeVersion` 的布局）。包版本与插件 `windows\CMakeLists.txt` 里的 `WIL_VERSION` / `WEBVIEW_VERSION` 对应。

## 规则源播放（简要）

1. 详情页或源面板 **Import**，粘贴 Kazumi 规则（JSON / 数组 / 多行 / `kazumi://`）
2. 打开选源面板：对已导入规则并行 `search`
3. 点结果 → `queryChapters` 拿线路与分集 → 生成 `PlayContext`
4. 播放页：无头 WebView 打开分集页，钩 m3u8/mp4，交给 `media_kit`
5. 可切换线路 / 分集；UA、Referer 按规则附带

更细的教程见 `docs/Phase1` … `Phase5` 与《规则源播放改造方案》。

## 已实现 / 待实现

- [x] 主框架（自适应导航：Home / Genre / Favorites / Gallery / Settings）
- [x] 首页：新番周历（今天展开卡片架）+ 追更三列
- [x] Bangumi 搜索 / 日历 / 详情 / 角色 / 条目短评
- [x] AniList 横幅与 PV 补充
- [x] Drift 收藏 / 续看 / 追更（`library_entry`）与详情快照缓存（`subject_cache`）
- [x] 追更：点开即检查（阅读器零额外请求）+ 活性窗口轮询 + 详情批注 / toast
- [x] 收藏页：继续观看 + 收藏与追更合并 feed + `archive_pager`
- [x] 图库：sources 树、搜索、网格 / 列表、分页、大图查看器（翻页 / 缩放 / 键盘）、删除确认 + toast
- [x] 详情页（信息布局、预告、收藏按钮）
- [x] 规则导入与管理（Kazumi JSON / 链接，入口：设置 → 规则管理）
- [x] 选源面板多源并行搜索
- [x] 线路 / 分集解析与跨集切换
- [x] 无头 WebView 取正片直链 → media_kit 播放
- [x] YouTube 预告 / PV：youtube_explode 取流播放
- [x] 系统代理读取与 mpv http-proxy 透出
- [x] 漫画阅读器（Kazumi 规则 / QuickJS）+ 小说阅读器（wenku8）
- [x] 「纸与档案（Paper & Archive）」主题（浅 / 深）+ 设置页切换（prefs 持久化）
- [x] 应用名 Tiara、Windows exe `tiara.exe`、launcher icons 流水线
- [x] Web / 桌面基础适配
- [ ] 正片流下载 / 离线缓存
- [ ] 评论 BBCode 富文本（可参考 Kazumi 的 ANTLR 方案）
- [ ] 图片按分辨率动态取图
- [ ] 搜索页体验完善
- [ ] 图库：外部删文件后的自动感知（目前靠进图库时扫盘 / 手动刷新）

## License

MIT
