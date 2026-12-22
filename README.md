# Tiara

一个跨端（Windows / Android / Web）的动漫、漫画、轻小说档案与阅读应用：追新番、看漫画、读小说、管理图库、用规则源看番，全部收在同一个「纸与档案」风格的界面里。

数据主源为 **Bangumi**，横幅与 PV 由 **AniList** 按需补充；漫画走 Kazumi 规则（QuickJS），小说来自轻小说文库（wenku8）。

![首页演示](docs/screenshot-home.png)

## 能做什么

**追番与收藏**
- 新番周历按周一分组，今天自动展开成卡片架，其余天折叠，一眼看完本周更新
- 追更覆盖番剧 / 漫画 / 小说：有更新的排前面，点开即检查（阅读器复用已加载章节表，番剧按已播话数判定），后台低频轮询兜底
- 详情页聚合海报、章节、角色与声优、短评、预告；收藏与续看进度本地持久化
- 收藏页顶部是「继续观看」，下面是「收藏与追更」合并列表，一行内直接读最新或回到上次位置

**看漫画 / 读小说**
- 漫画：导入 Kazumi 规则即可搜索、看章节、预取图片，支持双档缩放与保存图片
- 小说：滚动 / 分页两种阅读方式，字号、行距、纸张可调，支持段落高亮与保存插图
- 打开阅读器时自动更新追更基线，不产生额外请求

**用规则源看番**
- 导入 Kazumi 规则（单条 JSON / 数组 / 多行 / `kazumi://` 链接），设置页统一管理
- 选源面板多规则并行搜索，展示各源状态；解析线路与分集，可跨集切换
- 播放时用无头 WebView 钩出页面里的 m3u8 / mp4 直链交给 `media_kit`，按规则附带 UA / Referer
- YouTube 预告片 / PV 同样在播放页内完成解析与播放

**图库**
- 按 `作品 → 话` 镜像磁盘目录，支持搜索作品名 / 文件名 / Bangumi id
- 网格与列表切换、分页、自适应列数；大图查看器支持翻页、缩放（1–5x）、整页 / 宽适应与键盘操作
- 保存图片时自动写入索引，进图库时扫盘补齐历史文件；删除需确认

**外观与交互**
- 主题「纸与档案」：纸底、墨字、发丝线，支持浅色 / 深色切换并持久化
- 小屏底部导航，中大屏侧边导航（设置固定在底部）；桌面窗口最小 700×600
- 全局搜索（`Ctrl+K`）、Toast 队列、统一的档案风组件

## 运行

环境：Flutter SDK（Dart `^3.13.2`）。macOS / Linux 未维护。

```bash
flutter pub get
dart run tool/sync_web_assets.dart   # 同步 Web 端 Drift 资源到 web/

flutter run                 # 默认设备
flutter run -d chrome       # Web
flutter run -d windows      # 桌面
flutter run -d android
```

改动了数据库表、`@Riverpod` provider 或 `@RoutePage` 页面后需重跑生成代码（生成的 `*.g.dart` 不入库）：

```bash
dart run build_runner build --delete-conflicting-outputs
```

### 平台备忘

- **Windows**：可执行文件名为 `tiara.exe`；首次使用插件需在系统设置中开启「开发人员模式」；正片取流依赖 WebView2 运行时（Win10/11 一般自带）。`flutter clean` 之后构建前需执行一次 `powershell -NoProfile -ExecutionPolicy Bypass -File tool\restore-webview-nuget.ps1` 预置 WebView 的 NuGet 包。
- **Web**：Drift 需要 `web/sqlite3.wasm` 与 `web/drift_worker.js`，由上面的 `sync_web_assets.dart` 同步，升级 `drift` 后建议再跑一次。
- **Android**：取流使用无头 WebView，需要网络权限与明文流量（已配置）。

## 参考与致谢

开发过程中借鉴 / 依赖了以下项目，在此致谢：

> **Mastering Flutter: Learn to develop Flutter apps for iOS, Android, desktop and web**  
> — Kevin Moore

书中以 TMDB 电影应用为例的工程实践（数据库分层、自适应布局、桌面窗口限制、Web + Drift 等），在本项目里改编为 Bangumi / AniList 动漫场景。

> **[flutter-webview-windows](https://github.com/jnschulze/flutter-webview-windows)**  
> Windows 无头 WebView 能力。本项目用它在页面内拦截 / 提取正片 m3u8、mp4 直链，再交给 `media_kit` 播放。

> **[youtube_explode_dart](https://github.com/Hexer10/youtube_explode_dart)**  
> YouTube 流解析。预告片 / PV 的下载与取流支持基于该库，绕过 blob/MSE，拿到可播放直链。

其他参考与依赖：[Bangumi](https://bgm.tv)（数据主源）、[AniList](https://anilist.co)（横幅 / PV 补充）、[Kazumi](https://github.com/Predidit/Kazumi)（规则格式）、[media_kit](https://github.com/media-kit/media-kit)（播放器）、[wenku8](https://www.wenku8.net)（小说来源）。

## License

MIT
