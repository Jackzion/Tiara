import 'dart:async';
import 'dart:collection';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as iaw;
import 'package:movies/services/video_source/video_source.dart';
import 'package:webview_windows/webview_windows.dart';

/// WebView 取流服务
///
/// 职责：输入「分集页 URL」→ 输出「m3u8/mp4 直链」。
///
/// 并发模型（对齐 Kazumi，故意做简）：
/// - 应用内只保留 **一个** 无头 WebView 实例；
/// - 同一时刻只为 **一次** resolve 服务：新的 parseVideoSource 会取消上一次；
/// - 任务按调用顺序串行执行（新任务排队等旧任务让出 WebView）。
///
/// 平台实现：
/// - Windows：`webview_windows` 的无头 WebView2（原生媒体事件）
/// - Android：`flutter_inappwebview` 的 HeadlessInAppWebView（请求拦截 + JS 钩子）
class WebviewVideoSourceService{
  /// 无头 WebView 本体（Windows）。null = 还没创建（懒初始化）
  HeadlessWebview? _webview;
  /// 无头 WebView 本体（Android）。null = 还没创建（懒初始化）
  iaw.HeadlessInAppWebView? _androidWebview;

  /// JS 钩子上报媒体地址用的 handler 名
  static const _mediaHandlerName = 'tiaraMedia';

  /// 本次 loadUrl 产生的流订阅；unload 时全部取消，防止旧监听重复触发
  final List<StreamSubscription> _subscriptions  = [];
  /// 「解析事件」广播喇叭：内部实现往里 add，resolve 侧 .first 等第一个
  final StreamController<VideoSource> _resolvedController  = StreamController<VideoSource>.broadcast();
  /// 当前进行中的请求；新请求会把它标为取消
  _ParseRequest? _activeRequest;
  /// 串行队列的队尾：等上一个任务彻底结束才跑下一个
  Future<void> _queueTail = Future.value();
  /// 默认超时
  static const Duration defaultTimeout = Duration(seconds: 10);
  /// 服务是否已销毁；销毁后拒绝新的 parse
  bool _disposed = false;

  /// 空闲回收：WebView2 常驻几十上百 MB，一段时间不用就释放
  Timer? _idleTimer;

  static const _idleRelease = Duration(seconds: 60);


  /// 解析分集页，返回可直接播放的直链。
  /// [pageUrl] 分集 HTML 页地址（不是 m3u8 本身）。
  /// [timeout] 等待媒体事件的最长时间。
  Future<VideoSource> parseVideoSource(String pageUrl, {Duration timeout = defaultTimeout}){
    if(_disposed){
      throw const VideoSourceCanceledException();
    }
    // 作废上次请求
    _activeRequest?.cancel();

    // 登记本次请求
    final request = _ParseRequest();
    _activeRequest = request;

    // 排队到队尾：等 _queueTail 完成后再跑 request，避免资源没清除
    // runParse list
    final result = _queueTail.then((value) => _runParse(request,pageUrl,timeout));

    // 更新链尾。注意：链尾吞掉错误，避免「未被 listen 的 Future」报警；
    // Future 的规则：上游以错误完成时，【onValue 根本不会被调用】，错误直接顺延下去
    // 显示定义空 onError，吃掉报错，使后续 future 顺利执行
    _queueTail = result.then<void>((value){},onError:(_){});

    return result;
  }

  /// 取消当前进行中的解析任务。
  void cancel() {
    _activeRequest?.cancel();
  }

  /// 销毁：不再接受新任务 → 取消进行中的 → 等队列排空 → 销毁 WebView。
  /// 一般只在 provider dispose 或 App 退出时调用。
  Future<void> dispose() async{
    _disposed = true;
    _activeRequest?.cancel();
    final tail = _queueTail;
    try{
      await tail;
    } catch(_){// 在途任务可能因取消抛错，这里忽略
    }
    await _unloadPage();
    final wv = _webview;
    _webview = null;
    try {
      await wv?.dispose();
    } catch (e) {
      debugPrint('[VideoSource] dispose webview error: $e');
    }
    final awv = _androidWebview;
    _androidWebview = null;
    try {
      await awv?.dispose();
    } catch (e) {
      debugPrint('[VideoSource] dispose android webview error: $e');
    }
  }

  Future<VideoSource> _runParse(_ParseRequest request, String pageUrl, Duration timeout) async {
    if (Platform.isAndroid) {
      return _runParseAndroid(request, pageUrl, timeout);
    }
    request.throwIfNotCurrent(_activeRequest);
    
    // 懒初始化
    await _ensureWebview();
    request.throwIfNotCurrent(_activeRequest);

    // 清除上一页的监听和页面
    await _unloadPage();
    
    // 注册监听 - streamController listen 返回 StreamSubscription
    // 监听 m3u8 事件
    _subscriptions.add(_webview!.onM3USourceLoaded.listen((data) {
      // onData
      final url = (data['url'] ?? '');
      if(url.isEmpty){
        return;
      }
      debugPrint('[VideoSource] m3u8: $url');
      _notifyResolved(VideoSource(url, format: VideoSourceFormat.hls));
    }));
    // 监听 video 事件
    _subscriptions.add(_webview!.onVideoSourceLoaded.listen((data) {
      // onData
      final url = (data['url'] ?? '');
      if(url.isEmpty){
        return;
      }
      debugPrint('[VideoSource] video: $url');
      _notifyResolved(VideoSource(url)); // format 默认 auto
    }));

    // 加载分集页
    await _webview!.loadUrl(pageUrl);
    request.throwIfNotCurrent(_activeRequest);

    // ---- 三方竞争：媒体事件 / 取消 / 超时 ----
    // first 也是监听 ， 用 onData 触发到第一个事件，作为解析结果
    final mediaFuture = _resolvedController.stream.first.timeout(
      timeout,
      // 超时处理：取消请求
      onTimeout: (){
        request.throwIfNotCurrent(_activeRequest);
        throw VideoSourceTimeoutException(timeout);
      }
    );

    final cancelFuture = request.cancelled.then<VideoSource>((value) => throw VideoSourceCanceledException());
    try{
      final source =  await Future.any([mediaFuture, cancelFuture]);
      request.throwIfNotCurrent(_activeRequest);
      return source;
    } finally {
      // 无论成功失败，都释放页面和监听
      await _unloadPage();
      if (identical(_activeRequest, request)) {
        _activeRequest = null;
      }
      _scheduleIdleRelease();
    }
  }

  /// 解析结束后延迟释放 WebView：不销毁服务本身，只释放 WebView 资源。
  /// 有在途任务时跳过，等它自己结束时再排一次。
  void _scheduleIdleRelease() {
    _idleTimer?.cancel();
    _idleTimer = Timer(_idleRelease, () {
      if (_activeRequest != null) {
        _scheduleIdleRelease();
        return;
      }
      unawaited(_releaseWebview());
    });
  }

  Future<void> _releaseWebview() async {
    final wv = _webview;
    final awv = _androidWebview;
    if (wv == null && awv == null) return;
    _webview = null;
    _androidWebview = null;
    await _unloadPage();
    try {
      await wv?.dispose();
      if (wv != null) debugPrint('[VideoSource] idle release webview');
    } catch (e) {
      debugPrint('[VideoSource] idle release error: ');
    }
    try {
      await awv?.dispose();
      if (awv != null) debugPrint('[VideoSource] idle release android webview');
    } catch (e) {
      debugPrint('[VideoSource] idle release android error: $e');
    }
  }

  // ── Android：flutter_inappwebview 无头 WebView ─────────────────────────

  /// 注入到页面 document-start 的钩子：拦截 XHR / fetch / video[src] / source[src]，
  /// 把候选媒体地址回传给 Flutter 侧（HLS 站点常把 m3u8 藏在 XHR/fetch 里）。
  static const _mediaHookScript = r'''
(function () {
  if (window.__tiaraMediaHooked) return;
  window.__tiaraMediaHooked = true;
  function report(url) {
    try {
      if (!url) return;
      var text = String(url);
      if (text.indexOf('.m3u8') === -1 && text.indexOf('.mp4') === -1 &&
          text.indexOf('.flv') === -1 && text.indexOf('.mkv') === -1) return;
      window.flutter_inappwebview.callHandler('tiaraMedia', text);
    } catch (e) {}
  }
  try {
    var _open = XMLHttpRequest.prototype.open;
    XMLHttpRequest.prototype.open = function (method, url) {
      report(url);
      return _open.apply(this, arguments);
    };
  } catch (e) {}
  try {
    var _fetch = window.fetch;
    if (_fetch) {
      window.fetch = function (input) {
        try { report(typeof input === 'string' ? input : (input && input.url)); } catch (e) {}
        return _fetch.apply(this, arguments);
      };
    }
  } catch (e) {}
  try {
    var _setAttribute = Element.prototype.setAttribute;
    Element.prototype.setAttribute = function (name, value) {
      if (name === 'src' && this && (this.tagName === 'VIDEO' || this.tagName === 'SOURCE')) {
        report(value);
      }
      return _setAttribute.apply(this, arguments);
    };
  } catch (e) {}
  try {
    var _play = HTMLMediaElement.prototype.play;
    HTMLMediaElement.prototype.play = function () {
      try {
        if (this.currentSrc) report(this.currentSrc);
        if (this.src) report(this.src);
        var sources = this.querySelectorAll ? this.querySelectorAll('source') : [];
        for (var i = 0; i < sources.length; i++) report(sources[i].src);
      } catch (e) {}
      return _play.apply(this, arguments);
    };
  } catch (e) {}
})();
''';

  Future<void> _ensureAndroidWebview() async {
    if (_androidWebview != null) return;
    final wv = iaw.HeadlessInAppWebView(
      initialSettings: iaw.InAppWebViewSettings(
        javaScriptEnabled: true,
        mediaPlaybackRequiresUserGesture: false,
        transparentBackground: true,
        useShouldInterceptRequest: true,
        useOnLoadResource: true,
        supportMultipleWindows: false,
      ),
      initialUserScripts: UnmodifiableListView([
        iaw.UserScript(
          source: _mediaHookScript,
          injectionTime: iaw.UserScriptInjectionTime.AT_DOCUMENT_START,
        ),
      ]),
      onWebViewCreated: (controller) {
        controller.addJavaScriptHandler(
          handlerName: _mediaHandlerName,
          callback: (args) {
            if (args.isNotEmpty && args.first is String) {
              _onAndroidMediaCandidate(args.first as String);
            }
            return null;
          },
        );
      },
      shouldInterceptRequest: (controller, request) async {
        _onAndroidMediaCandidate(request.url.toString());
        return null;
      },
      onLoadResource: (controller, resource) {
        _onAndroidMediaCandidate(resource.url?.toString() ?? '');
      },
      onReceivedError: (controller, request, error) {
        debugPrint('[VideoSource] android load error: ${request.url} ${error.description}');
      },
    );
    await wv.run();
    _androidWebview = wv;
    debugPrint('[VideoSource] Android HeadlessInAppWebView ready');
  }

  Future<void> _unloadAndroidPage() async {
    final controller = _androidWebview?.webViewController;
    if (controller == null) return;
    try {
      await controller.stopLoading();
    } catch (_) {}
    try {
      await controller.loadUrl(
        urlRequest: iaw.URLRequest(url: iaw.WebUri('about:blank')),
      );
    } catch (_) {}
  }

  /// 过滤出真正的媒体直链（m3u8 / mp4 / flv / mkv），命中即通知 resolve 侧。
  void _onAndroidMediaCandidate(String raw) {
    final url = raw.trim();
    if (url.isEmpty) return;
    final lower = url.toLowerCase();
    if (lower.startsWith('about:') ||
        lower.startsWith('data:') ||
        lower.startsWith('blob:')) {
      return;
    }
    final VideoSourceFormat format;
    if (lower.contains('.m3u8')) {
      format = VideoSourceFormat.hls;
    } else if (lower.contains('.mp4') ||
        lower.contains('.flv') ||
        lower.contains('.mkv')) {
      format = VideoSourceFormat.auto;
    } else {
      return;
    }
    debugPrint('[VideoSource] android media: $url');
    _notifyResolved(VideoSource(url, format: format));
  }

  Future<VideoSource> _runParseAndroid(
    _ParseRequest request,
    String pageUrl,
    Duration timeout,
  ) async {
    request.throwIfNotCurrent(_activeRequest);
    await _ensureAndroidWebview();
    request.throwIfNotCurrent(_activeRequest);
    final controller = _androidWebview?.webViewController;
    if (controller == null) {
      throw Exception('WebView 初始化失败');
    }

    // 先挂结果监听，避免 loadUrl 期间命中的媒体地址被丢弃
    final completer = Completer<VideoSource>();
    final sub = _resolvedController.stream.listen((source) {
      if (!completer.isCompleted) completer.complete(source);
    });

    try {
      await _unloadAndroidPage();
      request.throwIfNotCurrent(_activeRequest);
      await controller.loadUrl(
        urlRequest: iaw.URLRequest(url: iaw.WebUri(pageUrl)),
      );
      request.throwIfNotCurrent(_activeRequest);

      final mediaFuture = completer.future.timeout(
        timeout,
        onTimeout: () {
          request.throwIfNotCurrent(_activeRequest);
          throw VideoSourceTimeoutException(timeout);
        },
      );
      final cancelFuture = request.cancelled.then<VideoSource>(
        (_) => throw const VideoSourceCanceledException(),
      );
      final source = await Future.any<VideoSource>([mediaFuture, cancelFuture]);
      request.throwIfNotCurrent(_activeRequest);
      return source;
    } finally {
      await sub.cancel();
      await _unloadAndroidPage();
      if (identical(_activeRequest, request)) {
        _activeRequest = null;
      }
      _scheduleIdleRelease();
    }
  }

  /// 确保 WebView 已初始化，
  /// 已存在则直接返回，不存在则创建并初始化。
  Future<void> _ensureWebview() async{
    if(_webview != null){
      return;
    }
    final wv = HeadlessWebview();
    await wv.run();
    // 不允许页面弹新窗口，保持无头模式
    await wv.setPopupWindowPolicy(WebviewPopupWindowPolicy.deny);
    _webview = wv;
    debugPrint('[VideoSource] HeadlessWebview ready');
  }

  /// 取消全部旧订阅，并把当前页跳到 about:blank。
  /// （webview_windows 没有 unload API，Kazumi 也是用跳空白页代替。）
  ///
  /// 可重入：媒体事件命中时的 `_notifyResolved` 和 `_runParse` 的 finally
  /// 可能几乎同时调用本方法。必须「先摘下列表再清空」，否则一边 for-in、
  /// 一边 clear() 会抛 Concurrent modification during iteration。
  Future<void> _unloadPage() async {
    // 先把当前订阅拷贝出来，并立刻清空原列表
    // 之后并发再进来时看到的是空列表，不会和本次迭代打架 
    // 避免 _notifyResolved 里 unawaited(_unloadPage()) and _runParse 的 finally 里 await _unloadPage() 触发并发问题
    final subs = List<StreamSubscription>.from(_subscriptions);
    _subscriptions.clear();

    // ② 对拷贝出来的快照逐个 cancel（对齐 Kazumi：不 await cancel，
    //    避免在 await 空隙里再被插入修改）
    for (final s in subs) {
      try {
        s.cancel();
      } catch (_) {}
    }

    // ③ 页面跳空白页释放资源
    final wv = _webview;
    if (wv == null) return;
    try {
      await wv.executeScript('window.location.href = "about:blank";');
    } catch (_) {}
  }

  /// 通知 resolve 侧解析结果
  void _notifyResolved(VideoSource videoSource) {
    if(_resolvedController.isClosed){
      return;
    }
    // 通知 resolve 侧
    _resolvedController.add(videoSource);
    // 命中后尽快释放页面和监听（监听已由 _resolvedController 消费一次）
    unawaited(_unloadPage());
  }
}

/// 单次解析请求的 [取消开关]
class _ParseRequest{
  final Completer<void> _cancelled = Completer<void>();

  /// 取消信号：cancel 后该 Future 立刻完成
  Future<void> get cancelled => _cancelled.future;

  void cancel(){
    if(!_cancelled.isCompleted){
      _cancelled.complete();
    }
  }

  /// 在每个 await 前后检查：我是否仍是「当前有效请求」？
  /// 不是 → 抛 Cancelled，让过期任务闭嘴，避免污染 UI。
  void throwIfNotCurrent(_ParseRequest? current){
    if(_cancelled.isCompleted || !identical(current, this)){
      throw const VideoSourceCanceledException();
    }
  }
}