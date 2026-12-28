import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';
import 'package:window_manager/window_manager.dart';

import '../../state/git_controller.dart';
import 'app_menu_bar.dart';
import 'branch_chip.dart';
import 'hosting_status_chip.dart';
import 'top_toolbar.dart';

/// Client-Side Decorated (CSD) window title bar with OS/DE-aware controls and
/// optional inline or below-titlebar menu bar (IntelliJ IDEA style).
class WindowTitleBar extends StatelessWidget {
  const WindowTitleBar({
    super.key,
    required this.controller,
    required this.windowService,
    required this.menuActions,
    required this.toolbarActions,
    required this.onSettings,
  });

  final GitController controller;
  final WindowControlService windowService;
  final AppMenuActions menuActions;
  final ToolbarActions toolbarActions;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final caps = windowService.capabilities;
    final layout = DecorationLayout.resolve(
      capabilities: caps,
      positionOverride: controller.windowControlsPosition,
      textDirection: Directionality.of(context),
    );

    if (caps.platform == DesktopHostPlatform.macos) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        windowService.setNativeTrafficLightsVisible(
          layout.useNativeMacOsTrafficLights,
        );
      });
    }

    final isMacGlobalMenu =
        caps.platform == DesktopHostPlatform.macos &&
        controller.useMacOsGlobalMenuBar;
    final showInlineMenu =
        !isMacGlobalMenu &&
        controller.menuBarPlacement == MenuBarPlacement.insideTitleBar;
    final showBelowMenu =
        !isMacGlobalMenu &&
        controller.menuBarPlacement == MenuBarPlacement.belowTitleBar;

    // Toolbar buttons placed "in the menu bar" go wherever the menus are; with
    // the macOS global menu bar (no in-window menus) they go in the title bar.
    final toolbarInMenuBar = controller.toolbarInMenuBar;
    final stripInTitleBar =
        toolbarInMenuBar && (showInlineMenu || isMacGlobalMenu);
    final stripInBelowMenu = toolbarInMenuBar && showBelowMenu;

    final activeTab = controller.activeTab;
    // With the toolbar row gone (hidden, or folded into the menu bar), the
    // branch chip moves to the title bar.
    final showBranchInTitle = activeTab != null && !controller.toolbarOnOwnRow;

    final titleBarBg = caps.isFocused
        ? theme.cardColor
        : Color.alphaBlend(
            theme.scaffoldBackgroundColor.withValues(alpha: 0.45),
            theme.cardColor,
          );

    final tabName =
        activeTab?.displayName ??
        controller.activeEditor?.displayName ??
        controller.activeDiffTab?.title;
    final titleLabel = tabName != null
        ? '$tabName — Smart Git Client'
        : 'Smart Git Client';

    Widget drag(Widget child) =>
        WindowDragArea(windowService: windowService, child: child);

    final compactTitle = showInlineMenu || stripInTitleBar;
    final Widget titleText = compactTitle
        ? Text(
            tabName ?? 'Smart Git Client',
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: theme.textTheme.bodySmall?.color?.withValues(
                alpha: caps.isFocused ? 0.8 : 0.5,
              ),
            ),
          )
        : Text(
            titleLabel,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onSurface.withValues(
                alpha: caps.isFocused ? 0.92 : 0.55,
              ),
            ),
          );

    final Widget titleArea = drag(
      Container(
        height: double.infinity,
        alignment: compactTitle
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        padding: EdgeInsetsDirectional.only(
          start: compactTitle ? 10 : 0,
          end: 8,
        ),
        child: titleText,
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          height: showInlineMenu || stripInTitleBar ? 38 : 34,
          decoration: BoxDecoration(
            color: titleBarBg,
            border: Border(bottom: BorderSide(color: theme.dividerColor)),
          ),
          child: _DragByControls(
            windowService: windowService,
            child: Row(
              children: [
                if (layout.hasLeadingNativeSpacer)
                  drag(const SizedBox(width: 76, height: double.infinity))
                else if (layout.leadingButtons.isNotEmpty)
                  WindowControlStrip(
                    buttons: layout.leadingButtons,
                    platform: caps.platform,
                    isMaximized: caps.isMaximized,
                    isFocused: caps.isFocused,
                    isLeading: true,
                    windowService: windowService,
                  ),
                drag(
                  Padding(
                    padding: const EdgeInsets.only(left: 10, right: 8),
                    child: Center(
                      child: AppLogoMark(size: showInlineMenu ? 20 : 18),
                    ),
                  ),
                ),
                if (showInlineMenu)
                  Flexible(
                    flex: 0,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: AppMenuBar(
                        controller: controller,
                        windowService: windowService,
                        actions: menuActions,
                        compact: true,
                      ),
                    ),
                  ),
                Expanded(
                  child: stripInTitleBar
                      ? _ToolbarStripAndTitle(
                          controller: controller,
                          actions: toolbarActions,
                          title: titleArea,
                        )
                      : titleArea,
                ),
                if (activeTab != null && activeTab.hostingProvider != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: HostingStatusChip(
                      controller: controller,
                      tab: activeTab,
                    ),
                  ),
                if (showBranchInTitle)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: BranchChip(controller: controller, tab: activeTab),
                  ),
                _TitleBarIconButton(
                  key: const Key('titlebar_settings_button'),
                  icon: Icons.settings_outlined,
                  spinOnHover: true,
                  tooltip: caps.platform == DesktopHostPlatform.macos
                      ? 'Settings (⌘,)'
                      : 'Settings (Ctrl+,)',
                  onPressed: onSettings,
                ),
                if (layout.trailingButtons.isNotEmpty)
                  WindowControlStrip(
                    buttons: layout.trailingButtons,
                    platform: caps.platform,
                    isMaximized: caps.isMaximized,
                    isFocused: caps.isFocused,
                    isLeading: false,
                    windowService: windowService,
                  )
                else
                  const SizedBox(width: 6),
              ],
            ),
          ),
        ),
        if (showBelowMenu)
          Container(
            height: stripInBelowMenu ? 34 : 30,
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: theme.cardColor,
              border: Border(bottom: BorderSide(color: theme.dividerColor)),
            ),
            child: Row(
              children: [
                Flexible(
                  flex: 0,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: AppMenuBar(
                      controller: controller,
                      windowService: windowService,
                      actions: menuActions,
                      compact: false,
                    ),
                  ),
                ),
                if (stripInBelowMenu)
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: MenuBarToolbarStrip(
                        controller: controller,
                        actions: toolbarActions,
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The toolbar strip followed by the (draggable) title. The strip gets the
/// room it needs first while the title keeps a minimum width to grab the
/// window by; the strip folds extra buttons into an overflow menu.
class _ToolbarStripAndTitle extends StatelessWidget {
  const _ToolbarStripAndTitle({
    required this.controller,
    required this.actions,
    required this.title,
  });

  final GitController controller;
  final ToolbarActions actions;
  final Widget title;

  static const double _minTitleWidth = 72;
  static const double _buttonSize = 28;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final need = MenuBarToolbarStrip.fullWidthFor(controller, _buttonSize);
        // The overflow button must always stay reachable, even if that eats
        // into the title's minimum width.
        final minStrip = need == 0
            ? 0.0
            : MenuBarToolbarStrip.minWidthFor(_buttonSize).clamp(0.0, need);
        final stripWidth = (maxWidth - _minTitleWidth)
            .clamp(minStrip, need)
            .clamp(0.0, maxWidth)
            .toDouble();
        return Row(
          children: [
            SizedBox(
              width: stripWidth,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: MenuBarToolbarStrip(
                  controller: controller,
                  actions: actions,
                  buttonSize: _buttonSize,
                ),
              ),
            ),
            Expanded(child: title),
          ],
        );
      },
    );
  }
}

/// Flat icon button in the title bar, sized and rounded like a GNOME header
/// bar button.
class _TitleBarIconButton extends StatefulWidget {
  const _TitleBarIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.spinOnHover = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  /// Turns the icon while hovered (the settings gear), finishing the turn
  /// when the mouse leaves so it comes to rest upright.
  final bool spinOnHover;

  @override
  State<_TitleBarIconButton> createState() => _TitleBarIconButtonState();
}

class _TitleBarIconButtonState extends State<_TitleBarIconButton>
    with SingleTickerProviderStateMixin {
  /// One full turn per cycle; repeats while hovered.
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  bool _hovered = false;

  void _onHover(bool hovered) {
    _hovered = hovered;
    if (!widget.spinOnHover) return;
    if (hovered) {
      if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return;
      _spin.repeat();
    } else if (_spin.isAnimating) {
      // Finish the current turn at the same speed, then rest at 0.
      _spin.forward().whenCompleteOrCancel(() {
        if (mounted && !_hovered) _spin.value = 0;
      });
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    Widget icon = Icon(
      widget.icon,
      size: 17,
      color: onSurface.withValues(alpha: 0.85),
    );
    if (widget.spinOnHover) {
      icon = RotationTransition(turns: _spin, child: icon);
    }
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: HoverSurface(
        onTap: widget.onPressed,
        onHoverChanged: _onHover,
        child: SizedBox(width: 30, height: 28, child: Center(child: icon)),
      ),
    );
  }
}

/// Title-bar region that moves the window when dragged, toggles maximize on
/// double-click and opens the window manager menu on right-click.
class WindowDragArea extends StatelessWidget {
  const WindowDragArea({
    super.key,
    required this.windowService,
    required this.child,
  });

  final WindowControlService windowService;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final nativeWindow = windowService.nativeWindow;
    if (nativeWindow != null) {
      return DragToMoveArea(window: nativeWindow, child: child);
    }
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: (_) => windowService.startDrag(),
      onDoubleTap: windowService.toggleMaximize,
      onSecondaryTapDown: (_) => windowService.showWindowMenu(),
      child: child,
    );
  }
}

/// Lets the window also be moved by dragging the title bar's menus, buttons
/// and the gaps between them. Clicks still reach the controls.
class _DragByControls extends StatelessWidget {
  const _DragByControls({required this.windowService, required this.child});

  final WindowControlService windowService;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      gestures: {
        _ControlDragRecognizer:
            GestureRecognizerFactoryWithHandlers<_ControlDragRecognizer>(
              _ControlDragRecognizer.new,
              (recognizer) => recognizer.onStart = (_) {
                final nativeWindow = windowService.nativeWindow;
                if (nativeWindow != null) {
                  nativeWindow.startDragging();
                } else {
                  windowService.startDrag();
                }
              },
            ),
      },
      child: child,
    );
  }
}

/// A mouse normally starts a drag after 2px, which would turn a slightly
/// unsteady click on a button into a drag. This waits for GTK's distance.
class _ControlDragRecognizer extends PanGestureRecognizer {
  static const double _threshold = 8;

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) => globalDistanceMoved.abs() > _threshold;
}

/// Minimize / maximize / close buttons styled after the host platform.
class WindowControlStrip extends StatefulWidget {
  const WindowControlStrip({
    super.key,
    required this.buttons,
    required this.platform,
    required this.isMaximized,
    required this.isFocused,
    required this.isLeading,
    required this.windowService,
    this.onClose,
  });

  final List<WindowControlButton> buttons;
  final DesktopHostPlatform platform;
  final bool isMaximized;
  final bool isFocused;
  final bool isLeading;
  final WindowControlService windowService;

  /// Overrides the close action (defaults to closing the window).
  final VoidCallback? onClose;

  @override
  State<WindowControlStrip> createState() => _WindowControlStripState();
}

class _WindowControlStripState extends State<WindowControlStrip> {
  bool _groupHovered = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.platform == DesktopHostPlatform.linux) {
      final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
      widget.windowService.ensureWindowButtonIcons(dpr.ceil().clamp(1, 4));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.platform == DesktopHostPlatform.macos) {
      return MouseRegion(
        onEnter: (_) => setState(() => _groupHovered = true),
        onExit: (_) => setState(() => _groupHovered = false),
        child: Padding(
          padding: EdgeInsets.only(
            left: widget.isLeading ? 12 : 8,
            right: widget.isLeading ? 4 : 12,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (int i = 0; i < widget.buttons.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                _MacOsTrafficLightButton(
                  kind: widget.buttons[i],
                  groupHovered: _groupHovered,
                  isFocused: widget.isFocused,
                  onPressed: () => _trigger(widget.buttons[i]),
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (widget.platform == DesktopHostPlatform.windows) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: widget.buttons.map((b) {
          final btn = _WindowsCaptionButton(
            kind: b,
            isMaximized: widget.isMaximized,
            isFocused: widget.isFocused,
            onPressed: () => _trigger(b),
          );
          final nativeWindow = widget.windowService.nativeWindow;
          return b == WindowControlButton.maximize && nativeWindow != null
              ? MaximizeButtonArea(window: nativeWindow, child: btn)
              : btn;
        }).toList(),
      );
    }

    // Linux / GTK CSD buttons (GNOME/libadwaita metrics: 24px round buttons,
    // 16px symbolic icons from the desktop icon theme).
    return ValueListenableBuilder<Map<String, Uint8List>>(
      valueListenable: widget.windowService.windowButtonIcons,
      builder: (context, icons, _) => Padding(
        padding: EdgeInsets.only(
          left: widget.isLeading ? 7 : 4,
          right: widget.isLeading ? 4 : 7,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (int i = 0; i < widget.buttons.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              _LinuxCsdButton(
                kind: widget.buttons[i],
                isMaximized: widget.isMaximized,
                isFocused: widget.isFocused,
                themeIcons: icons,
                onPressed: () => _trigger(widget.buttons[i]),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _trigger(WindowControlButton button) {
    switch (button) {
      case WindowControlButton.minimize:
        widget.windowService.minimize();
      case WindowControlButton.maximize:
        widget.windowService.toggleMaximize();
      case WindowControlButton.close:
        (widget.onClose ?? widget.windowService.close)();
    }
  }
}

class _WindowsCaptionButton extends StatefulWidget {
  const _WindowsCaptionButton({
    required this.kind,
    required this.isMaximized,
    required this.isFocused,
    required this.onPressed,
  });

  final WindowControlButton kind;
  final bool isMaximized;
  final bool isFocused;
  final VoidCallback onPressed;

  @override
  State<_WindowsCaptionButton> createState() => _WindowsCaptionButtonState();
}

class _WindowsCaptionButtonState extends State<_WindowsCaptionButton> {
  bool _hovered = false;
  bool _pressed = false;

  /// Segoe Fluent Icons (Windows 11) / Segoe MDL2 Assets (Windows 10) caption
  /// glyphs, the same ones the system title bar uses.
  static const _fonts = ['Segoe Fluent Icons', 'Segoe MDL2 Assets'];

  int get _codePoint => switch (widget.kind) {
    WindowControlButton.minimize => 0xE921,
    WindowControlButton.maximize => widget.isMaximized ? 0xE923 : 0xE922,
    WindowControlButton.close => 0xE8BB,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isClose = widget.kind == WindowControlButton.close;
    final onSurface = theme.colorScheme.onSurface;
    final bg = !_hovered
        ? Colors.transparent
        : isClose
        ? (_pressed ? const Color(0xFFC84031) : const Color(0xFFC42B1C))
        : onSurface.withValues(alpha: _pressed ? 0.06 : 0.09);
    final fg = (_hovered && isClose)
        ? Colors.white
        : onSurface.withValues(alpha: widget.isFocused ? 0.9 : 0.45);

    return Tooltip(
      message: _tooltip(widget.kind, widget.isMaximized),
      waitDuration: const Duration(milliseconds: 600),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapCancel: () => setState(() => _pressed = false),
          onTapUp: (_) => setState(() => _pressed = false),
          onTap: widget.onPressed,
          child: Container(
            width: 46,
            alignment: Alignment.center,
            color: bg,
            child: Text(
              String.fromCharCode(_codePoint),
              style: TextStyle(
                fontFamily: _fonts.first,
                fontFamilyFallback: _fonts.sublist(1),
                fontSize: 10,
                color: fg,
                height: 1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LinuxCsdButton extends StatefulWidget {
  const _LinuxCsdButton({
    required this.kind,
    required this.isMaximized,
    required this.isFocused,
    required this.themeIcons,
    required this.onPressed,
  });

  final WindowControlButton kind;
  final bool isMaximized;
  final bool isFocused;
  final Map<String, Uint8List> themeIcons;
  final VoidCallback onPressed;

  @override
  State<_LinuxCsdButton> createState() => _LinuxCsdButtonState();
}

class _LinuxCsdButtonState extends State<_LinuxCsdButton> {
  bool _hovered = false;
  bool _pressed = false;

  String get _iconName => switch (widget.kind) {
    WindowControlButton.close => 'window-close-symbolic',
    WindowControlButton.minimize => 'window-minimize-symbolic',
    WindowControlButton.maximize =>
      widget.isMaximized
          ? 'window-restore-symbolic'
          : 'window-maximize-symbolic',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;

    // libadwaita: circular button with a faint currentColor fill that
    // strengthens on hover/press.
    final fillAlpha = _pressed ? 0.22 : (_hovered ? 0.15 : 0.08);
    final fg = onSurface.withValues(alpha: widget.isFocused ? 0.9 : 0.5);
    final bytes = widget.themeIcons[_iconName];

    final Widget glyph = bytes != null
        ? Image.memory(
            bytes,
            width: 16,
            height: 16,
            color: fg,
            colorBlendMode: BlendMode.srcIn,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
            excludeFromSemantics: true,
          )
        : CustomPaint(
            size: const Size(16, 16),
            painter: _CaptionGlyphPainter(
              kind: widget.kind,
              isMaximized: widget.isMaximized,
              color: fg,
            ),
          );

    return Tooltip(
      message: _tooltip(widget.kind, widget.isMaximized),
      waitDuration: const Duration(milliseconds: 600),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapCancel: () => setState(() => _pressed = false),
          onTapUp: (_) => setState(() => _pressed = false),
          onTap: widget.onPressed,
          child: Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: onSurface.withValues(alpha: fillAlpha),
            ),
            alignment: Alignment.center,
            child: glyph,
          ),
        ),
      ),
    );
  }
}

class _MacOsTrafficLightButton extends StatelessWidget {
  const _MacOsTrafficLightButton({
    required this.kind,
    required this.groupHovered,
    required this.isFocused,
    required this.onPressed,
  });

  final WindowControlButton kind;
  final bool groupHovered;
  final bool isFocused;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeColor = switch (kind) {
      WindowControlButton.close => const Color(0xFFFF5F57),
      WindowControlButton.minimize => const Color(0xFFFEBC2E),
      WindowControlButton.maximize => const Color(0xFF28C840),
    };
    final inactiveColor = isDark
        ? const Color(0xFF4A4A4A)
        : const Color(0xFFD0D4DB);
    final fill = (isFocused || groupHovered) ? activeColor : inactiveColor;

    return Tooltip(
      message: _tooltip(kind, false),
      waitDuration: const Duration(milliseconds: 600),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: fill,
            border: Border.all(
              color: Colors.black.withValues(alpha: 0.16),
              width: 0.5,
            ),
          ),
          alignment: Alignment.center,
          child: groupHovered
              ? CustomPaint(
                  size: const Size(6, 6),
                  painter: _MacTrafficGlyphPainter(kind: kind),
                )
              : null,
        ),
      ),
    );
  }
}

class _MacTrafficGlyphPainter extends CustomPainter {
  const _MacTrafficGlyphPainter({required this.kind});

  final WindowControlButton kind;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF4D0000).withValues(alpha: 0.78)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;

    switch (kind) {
      case WindowControlButton.close:
        canvas.drawLine(Offset.zero, Offset(size.width, size.height), paint);
        canvas.drawLine(Offset(size.width, 0), Offset(0, size.height), paint);
      case WindowControlButton.minimize:
        final y = size.height / 2;
        canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
      case WindowControlButton.maximize:
        // Zoom: two opposing corner triangles, as in the system glyph.
        final fill = Paint()
          ..color = paint.color
          ..style = PaintingStyle.fill;
        canvas.drawPath(
          Path()
            ..moveTo(0, 0)
            ..lineTo(size.width * 0.72, 0)
            ..lineTo(0, size.height * 0.72)
            ..close(),
          fill,
        );
        canvas.drawPath(
          Path()
            ..moveTo(size.width, size.height)
            ..lineTo(size.width * 0.28, size.height)
            ..lineTo(size.width, size.height * 0.28)
            ..close(),
          fill,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _MacTrafficGlyphPainter oldDelegate) =>
      oldDelegate.kind != kind;
}

/// Pixel-aligned fallback glyphs modelled on the Adwaita `window-*-symbolic`
/// icons (16x16 grid), used until/unless the icon theme provides them.
class _CaptionGlyphPainter extends CustomPainter {
  const _CaptionGlyphPainter({
    required this.kind,
    required this.isMaximized,
    required this.color,
  });

  final WindowControlButton kind;
  final bool isMaximized;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 16.0;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 * s
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    switch (kind) {
      case WindowControlButton.minimize:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(4 * s, 10 * s, 8 * s, 2 * s),
            Radius.circular(1 * s),
          ),
          fill,
        );
      case WindowControlButton.maximize:
        if (isMaximized) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(4.75 * s, 4.75 * s, 6.5 * s, 6.5 * s),
              Radius.circular(1 * s),
            ),
            stroke,
          );
        } else {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(3.75 * s, 3.75 * s, 8.5 * s, 8.5 * s),
              Radius.circular(1.5 * s),
            ),
            stroke,
          );
        }
      case WindowControlButton.close:
        canvas.drawLine(
          Offset(4.5 * s, 4.5 * s),
          Offset(11.5 * s, 11.5 * s),
          stroke,
        );
        canvas.drawLine(
          Offset(11.5 * s, 4.5 * s),
          Offset(4.5 * s, 11.5 * s),
          stroke,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _CaptionGlyphPainter oldDelegate) =>
      oldDelegate.kind != kind ||
      oldDelegate.isMaximized != isMaximized ||
      oldDelegate.color != color;
}

String _tooltip(WindowControlButton kind, bool isMaximized) {
  switch (kind) {
    case WindowControlButton.minimize:
      return 'Minimize';
    case WindowControlButton.maximize:
      return isMaximized ? 'Restore' : 'Maximize';
    case WindowControlButton.close:
      return 'Close';
  }
}
