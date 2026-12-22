import 'package:flutter/material.dart';
import 'package:movies/ui/theme/archive_tokens.dart';
import 'package:movies/ui/widgets/archive/archive_ui.dart';
import 'package:movies/ui/widgets/toast/toast_controller.dart';

/// 全局消息层挂载点（放在 `MaterialApp.builder` 里、路由子树之外）。
///
/// 不用 Overlay / 路由：消息是「非阻塞提示」，不应参与返回栈，
/// 也不该让业务页 rebuild。树形结构与 GlobalSearchScope 一致：
/// `Stack([业务内容, ToastLayer])`。
///
/// 用法：`ToastScope.of(context).show('已保存', kind: ToastKind.success)`
class ToastScope extends StatefulWidget {
  const ToastScope({super.key, required this.child});

  /// 原 App 内容（路由子树）
  final Widget child;

  /// 取消息控制器（不建立依赖：只应在回调里调用，不要在 build 里 watch）
  static ToastController of(BuildContext context) {
    final inherited = context.getInheritedWidgetOfExactType<_ToastScopeData>();
    assert(inherited != null, 'ToastScope 未挂载：请在 MaterialApp.builder 里包一层');
    return inherited!.notifier!;
  }

  @override
  State<ToastScope> createState() => _ToastScopeState();
}

class _ToastScopeState extends State<ToastScope> {
  final ToastController _controller = ToastController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _ToastScopeData(
      controller: _controller,
      child: Stack(
        children: [
          widget.child,
          ToastLayer(controller: _controller),
        ],
      ),
    );
  }
}

class _ToastScopeData extends InheritedNotifier<ToastController> {
  const _ToastScopeData({
    required ToastController controller,
    required super.child,
  }) : super(notifier: controller);
}

/// 右下角消息栈：空队列时完全不拦截鼠标。
class ToastLayer extends StatelessWidget {
  const ToastLayer({super.key, required this.controller});

  final ToastController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final messages = controller.visible;
        final mq = MediaQuery.of(context);
        // 手机竖屏：底部有系统手势条 + 底部导航栏，消息改为居中并上移
        final compact = mq.size.width < 600;
        final bottomInset = mq.padding.bottom + (compact ? 88.0 : 24.0);
        return IgnorePointer(
          ignoring: messages.isEmpty,
          child: Align(
            alignment: compact ? Alignment.bottomCenter : Alignment.bottomRight,
            child: Padding(
              padding: EdgeInsets.only(
                right: compact ? 0 : 24,
                left: compact ? 16 : 0,
                bottom: bottomInset,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: compact
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.end,
                children: [
                  for (final message in messages)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: ToastTile(
                        controller: controller,
                        message: message,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 单条消息：档案式纸卡（实心 + 发丝线），左侧 2px 状态竖条。
class ToastTile extends StatelessWidget {
  const ToastTile({super.key, required this.controller, required this.message});

  final ToastController controller;
  final ToastMessage message;

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    final accent = _accent(message.kind, tone);
    final leaving = message.leaving;

    return MouseRegion(
      // 悬停暂停倒计时：看得清之前不会自己消失
      onEnter: (_) => controller.setHovered(message.id, true),
      onExit: (_) => controller.setHovered(message.id, false),
      child: AnimatedSlide(
        offset: leaving ? const Offset(0.06, 0) : Offset.zero,
        duration: ToastController.exitDuration,
        curve: Curves.easeOut,
        child: AnimatedOpacity(
          opacity: leaving ? 0 : 1,
          duration: ToastController.exitDuration,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Material(
              color: tone.surface,
              elevation: 0,
              borderRadius: BorderRadius.circular(ArchiveGeometry.panelRadius),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => controller.dismiss(message.id),
                hoverColor: tone.raisedHigh,
                splashFactory: NoSplash.splashFactory,
                highlightColor: Colors.transparent,
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: tone.hairline,
                      width: ArchiveGeometry.hairlineWidth,
                    ),
                    borderRadius: BorderRadius.circular(
                      ArchiveGeometry.panelRadius,
                    ),
                  ),
                  child: IntrinsicHeight(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 状态竖条
                        Container(width: 2, color: accent),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 9, 12, 9),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _icon(message.kind),
                                size: 15,
                                color: accent,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      message.text,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: ArchiveType.meta.copyWith(
                                        fontSize: 12.5,
                                        color: tone.ink,
                                      ),
                                    ),
                                    if (message.detail != null &&
                                        message.detail!.isNotEmpty) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        message.detail!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: ArchiveType.code.copyWith(
                                          color: tone.muted,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              if (message.actionLabel != null) ...[
                                const SizedBox(width: 10),
                                ArchiveTextButton(
                                  onPressed: () {
                                    message.onAction?.call();
                                    controller.dismiss(message.id);
                                  },
                                  child: Text(
                                    message.actionLabel!,
                                    style: ArchiveType.micro.copyWith(
                                      fontSize: 12,
                                      color: tone.ink,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Color _accent(ToastKind kind, ArchiveTone tone) => switch (kind) {
    ToastKind.info => tone.muted,
    ToastKind.success => tone.success,
    ToastKind.warning => tone.warning,
    ToastKind.error => tone.error,
  };

  IconData _icon(ToastKind kind) => switch (kind) {
    ToastKind.info => Icons.info_outline_rounded,
    ToastKind.success => Icons.check_circle_outline_rounded,
    ToastKind.warning => Icons.error_outline_rounded,
    ToastKind.error => Icons.cancel_outlined,
  };
}
