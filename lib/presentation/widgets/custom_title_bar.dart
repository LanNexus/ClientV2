import 'dart:io' show File, Platform;

import 'package:material_ui/material_ui.dart';
import 'package:snap_layouts/snap_layouts.dart';
import 'package:window_manager/window_manager.dart';
import 'package:yaru/yaru.dart';

import '../providers/download_queue_provider.dart';
import '../../domain/entities/download_queue_item.dart';

class CustomTitleBar extends StatefulWidget {
  final String title;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final Widget? leading;

  const CustomTitleBar({
    super.key,
    this.title = 'LAN Nexus',
    this.backgroundColor,
    this.foregroundColor,
    this.leading,
  });

  @override
  State<CustomTitleBar> createState() => _CustomTitleBarState();
}

class _CustomTitleBarState extends State<CustomTitleBar> {
  late final Future<bool> _isUbuntuFuture = _detectUbuntu();

  Future<bool> _detectUbuntu() async {
    if (!Platform.isLinux) return false;
    try {
      final content = await File('/etc/os-release').readAsString();
      final values = <String, String>{};
      for (final line in content.split('\n')) {
        final trimmed = line.trim();
        if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
        final parts = trimmed.split('=');
        if (parts.length < 2) continue;
        final key = parts.first.toLowerCase();
        final value = parts
            .sublist(1)
            .join('=')
            .replaceAll('"', '')
            .toLowerCase();
        values[key] = value;
      }
      final id = values['id'] ?? '';
      final idLike = values['id_like'] ?? '';
      return id == 'ubuntu' || idLike.split(' ').contains('ubuntu');
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final backgroundColor = widget.backgroundColor ?? colorScheme.surface;
    final foregroundColor = widget.foregroundColor ?? colorScheme.onSurface;
    final isLinux = Platform.isLinux;
    final isMacOS = Platform.isMacOS;

    if (isMacOS) {
      return MacOSTitleBar(
        title: widget.title,
        backgroundColor: backgroundColor,
        foregroundColor: foregroundColor,
        leading: widget.leading,
      );
    } else if (isLinux) {
      return LinuxTitleBar(
        title: widget.title,
        backgroundColor: backgroundColor,
        foregroundColor: foregroundColor,
        leading: widget.leading,
        isUbuntuFuture: _isUbuntuFuture,
      );
    } else {
      return WindowsTitleBar(
        title: widget.title,
        backgroundColor: backgroundColor,
        foregroundColor: foregroundColor,
        leading: widget.leading,
      );
    }
  }
}

// Windows-specific title bar
class WindowsTitleBar extends StatefulWidget {
  final String title;
  final Color backgroundColor;
  final Color foregroundColor;
  final Widget? leading;

  const WindowsTitleBar({
    super.key,
    required this.title,
    required this.backgroundColor,
    required this.foregroundColor,
    this.leading,
  });

  @override
  State<WindowsTitleBar> createState() => _WindowsTitleBarState();
}

class _WindowsTitleBarState extends State<WindowsTitleBar>
    implements WindowListener {
  @override
  void onWindowClose() {}

  @override
  void onWindowDocked() {}

  @override
  void onWindowMoved() {}

  @override
  void onWindowResized() {}

  @override
  void onWindowUndocked() {}
  bool _isMaximized = false;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _initMaximizedState();
    windowManager.addListener(this);
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowMaximize() async {
    if (mounted) {
      setState(() {
        _isMaximized = true;
      });
    }
  }

  @override
  void onWindowUnmaximize() async {
    if (mounted) {
      setState(() {
        _isMaximized = false;
      });
    }
  }

  // Other WindowListener methods can be left empty
  @override
  void onWindowMinimize() {}
  @override
  void onWindowRestore() {}
  @override
  void onWindowResize() {}
  @override
  void onWindowMove() {}
  @override
  void onWindowEnterFullScreen() {}
  @override
  void onWindowLeaveFullScreen() {}
  @override
  void onWindowFocus() {}
  @override
  void onWindowBlur() {}
  @override
  void onWindowEvent(String eventName) {}

  Future<void> _initMaximizedState() async {
    final maximized = await windowManager.isMaximized();
    if (mounted) {
      setState(() {
        _isMaximized = maximized;
        _initialized = true;
      });
    }
  }

  Widget _wrapSnapButton(Widget child) {
    return SizedBox(
      width: 46,
      height: 40,
      child: Align(alignment: Alignment.centerLeft, child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: widget.backgroundColor,
        border: Border(
          bottom: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.2),
            width: 1,
          ),
        ),
      ),
      child: Row(
        children: [
          if (widget.leading != null) widget.leading!,
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: (details) {
                windowManager.startDragging();
              },
              onDoubleTap: () async {
                if (_isMaximized) {
                  await windowManager.unmaximize();
                } else {
                  await windowManager.maximize();
                }
                // setState will be triggered by window event listener
              },
              child: Padding(
                padding: const EdgeInsets.only(left: 16, top: 10, bottom: 10),
                child: Row(
                  children: [
                    Text(
                      widget.title,
                      style: TextStyle(
                        color: widget.foregroundColor,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    ListenableBuilder(
                      listenable: DownloadQueueProvider(),
                      builder: (context, child) {
                        final q = DownloadQueueProvider();
                        final active = q.activeItem;
                        final queued = q.queue
                            .where((i) => i.status == DownloadStatus.queued)
                            .length;
                        if (active == null && queued == 0) {
                          return const SizedBox.shrink();
                        }
                        final phase =
                            active?.status == DownloadStatus.extracting
                            ? 'Extracting'
                            : 'Downloading';
                        final label = active != null
                            ? (queued > 0 ? '$phase · $queued queued' : phase)
                            : '$queued queued';
                        return Padding(
                          padding: const EdgeInsets.only(left: 16),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    colorScheme.primary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                label,
                                style: TextStyle(
                                  color: widget.foregroundColor.withValues(
                                    alpha: 0.7,
                                  ),
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
          _WindowButton(
            icon: Icons.remove,
            tooltip: 'Minimize',
            foregroundColor: widget.foregroundColor,
            onPressed: () {
              windowManager.minimize();
            },
          ),
          if (!_initialized)
            _wrapSnapButton(
              SnapLayoutsButton.maximize(
                brightness: Theme.of(context).brightness,
                onPressed: () async {
                  await windowManager.maximize();
                },
              ),
            )
          else if (_isMaximized)
            _wrapSnapButton(
              SnapLayoutsButton.unmaximize(
                brightness: Theme.of(context).brightness,
                onPressed: () async {
                  await windowManager.unmaximize();
                },
              ),
            )
          else
            _wrapSnapButton(
              SnapLayoutsButton.maximize(
                brightness: Theme.of(context).brightness,
                onPressed: () async {
                  await windowManager.maximize();
                },
              ),
            ),
          _WindowButton(
            icon: Icons.close,
            tooltip: 'Close',
            foregroundColor: widget.foregroundColor,
            isClose: true,
            onPressed: () {
              windowManager.close();
            },
          ),
        ],
      ),
    );
  }
}

// macOS-specific title bar
class MacOSTitleBar extends StatelessWidget {
  final String title;
  final Color backgroundColor;
  final Color foregroundColor;
  final Widget? leading;

  const MacOSTitleBar({
    super.key,
    required this.title,
    required this.backgroundColor,
    required this.foregroundColor,
    this.leading,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SafeArea(
      left: true,
      minimum: const EdgeInsets.only(left: 72),
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          color: backgroundColor,
          border: Border(
            bottom: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.2),
              width: 1,
            ),
          ),
        ),
        child: Row(
          children: [
            ?leading,
            // Draggable title area
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onPanStart: (details) {
                  windowManager.startDragging();
                },
                onDoubleTap: () async {
                  final isMaximized = await windowManager.isMaximized();
                  if (isMaximized) {
                    await windowManager.unmaximize();
                  } else {
                    await windowManager.maximize();
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 0,
                    vertical: 0,
                  ),
                  child: Row(
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: foregroundColor,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      ListenableBuilder(
                        listenable: DownloadQueueProvider(),
                        builder: (context, child) {
                          final q = DownloadQueueProvider();
                          final active = q.activeItem;
                          final queued = q.queue
                              .where((i) => i.status == DownloadStatus.queued)
                              .length;
                          if (active == null && queued == 0) {
                            return const SizedBox.shrink();
                          }
                          final phase =
                              active?.status == DownloadStatus.extracting
                              ? 'Extracting'
                              : 'Downloading';
                          final label = active != null
                              ? (queued > 0 ? '$phase · $queued queued' : phase)
                              : '$queued queued';
                          return Padding(
                            padding: const EdgeInsets.only(left: 16),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      colorScheme.primary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  label,
                                  style: TextStyle(
                                    color: foregroundColor.withValues(
                                      alpha: 0.7,
                                    ),
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// macOS-style window control button
class _MacOSWindowButton extends StatefulWidget {
  final Color color;
  final IconData symbol;
  final bool showIcon;
  final VoidCallback onPressed;

  const _MacOSWindowButton({
    required this.color,
    required this.symbol,
    required this.showIcon,
    required this.onPressed,
  });

  @override
  State<_MacOSWindowButton> createState() => _MacOSWindowButtonState();
}

class _MacOSWindowButtonState extends State<_MacOSWindowButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: widget.onPressed,
        child: Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: widget.color,
            border: _isHovered
                ? Border.all(
                    color: widget.color.withValues(alpha: 0.5),
                    width: 0.5,
                  )
                : null,
          ),
          child: (widget.showIcon || _isHovered)
              ? Center(child: Icon(widget.symbol))
              : null,
        ),
      ),
    );
  }
}

// Linux-specific title bar
class LinuxTitleBar extends StatelessWidget {
  final String title;
  final Color backgroundColor;
  final Color foregroundColor;
  final Widget? leading;
  final Future<bool> isUbuntuFuture;

  const LinuxTitleBar({
    super.key,
    required this.title,
    required this.backgroundColor,
    required this.foregroundColor,
    this.leading,
    required this.isUbuntuFuture,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: backgroundColor,
        border: Border(
          bottom: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.2),
            width: 1,
          ),
        ),
      ),
      child: Row(
        children: [
          ?leading,
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: (details) {
                windowManager.startDragging();
              },
              onDoubleTap: () async {
                if (await windowManager.isMaximized()) {
                  windowManager.unmaximize();
                } else {
                  windowManager.maximize();
                }
              },
              child: Padding(
                padding: const EdgeInsets.only(left: 16, top: 10, bottom: 10),
                child: Row(
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: foregroundColor,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    ListenableBuilder(
                      listenable: DownloadQueueProvider(),
                      builder: (context, child) {
                        final q = DownloadQueueProvider();
                        final active = q.activeItem;
                        final queued = q.queue
                            .where((i) => i.status == DownloadStatus.queued)
                            .length;
                        if (active == null && queued == 0) {
                          return const SizedBox.shrink();
                        }
                        final phase =
                            active?.status == DownloadStatus.extracting
                            ? 'Extracting'
                            : 'Downloading';
                        final label = active != null
                            ? (queued > 0 ? '$phase · $queued queued' : phase)
                            : '$queued queued';
                        return Padding(
                          padding: const EdgeInsets.only(left: 16),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    colorScheme.primary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                label,
                                style: TextStyle(
                                  color: foregroundColor.withValues(alpha: 0.7),
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
          FutureBuilder<bool>(
            future: isUbuntuFuture,
            builder: (context, snapshot) {
              final isUbuntu = snapshot.data ?? false;
              if (isUbuntu) {
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    YaruWindowControl(
                      type: YaruWindowControlType.minimize,
                      onTap: windowManager.minimize,
                    ),
                    SizedBox.fromSize(size: Size(4, 4)),
                    FutureBuilder(
                      future: windowManager.isMaximized(),
                      builder: (context, maximizeSnapshot) {
                        final isMaximized = maximizeSnapshot.data ?? false;
                        return YaruWindowControl(
                          type: isMaximized
                              ? YaruWindowControlType.restore
                              : YaruWindowControlType.maximize,
                          onTap: () async {
                            if (await windowManager.isMaximized()) {
                              windowManager.unmaximize();
                            } else {
                              windowManager.maximize();
                            }
                          },
                        );
                      },
                    ),
                    SizedBox.fromSize(size: Size(4, 4)),
                    YaruWindowControl(
                      type: YaruWindowControlType.close,
                      onTap: windowManager.close,
                    ),
                    SizedBox.fromSize(size: Size(4, 4)),
                  ],
                );
              }
              return _LinuxWindowControls(foregroundColor: foregroundColor);
            },
          ),
        ],
      ),
    );
  }
}

class _LinuxWindowControls extends StatefulWidget {
  final Color foregroundColor;

  const _LinuxWindowControls({required this.foregroundColor});

  @override
  State<_LinuxWindowControls> createState() => _LinuxWindowControlsState();
}

class _LinuxWindowControlsState extends State<_LinuxWindowControls>
    with WindowListener {
  bool _isMaximized = false;
  bool _isFocused = true;
  bool _receivedFocusEvent = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    _loadWindowState();
  }

  Future<void> _loadWindowState() async {
    final isMaximized = await windowManager.isMaximized();
    if (mounted) setState(() => _isMaximized = isMaximized);
    final isFocused = await windowManager.isFocused();
    if (mounted && !_receivedFocusEvent) {
      setState(() => _isFocused = isFocused);
    }
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowMaximize() => setState(() => _isMaximized = true);

  @override
  void onWindowUnmaximize() => setState(() => _isMaximized = false);

  @override
  void onWindowFocus() {
    _receivedFocusEvent = true;
    setState(() => _isFocused = true);
  }

  @override
  void onWindowBlur() {
    _receivedFocusEvent = true;
    setState(() => _isFocused = false);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _LinuxWindowButton(
            icon: Icons.keyboard_arrow_down,
            iconSize: 20,
            tooltip: 'Minimize',
            foregroundColor: widget.foregroundColor,
            onPressed: windowManager.minimize,
          ),
          _LinuxWindowButton(
            icon: _isMaximized ? Icons.crop_square : Icons.keyboard_arrow_up,
            iconSize: _isMaximized ? 14 : 20,
            iconRotation: _isMaximized ? 0.7853981634 : 0,
            tooltip: _isMaximized ? 'Restore' : 'Maximize',
            foregroundColor: widget.foregroundColor,
            onPressed: () async {
              if (await windowManager.isMaximized()) {
                await windowManager.unmaximize();
              } else {
                await windowManager.maximize();
              }
            },
          ),
          _LinuxWindowButton(
            icon: Icons.close,
            tooltip: 'Close',
            foregroundColor: widget.foregroundColor,
            isClose: true,
            isWindowFocused: _isFocused,
            onPressed: windowManager.close,
          ),
        ],
      ),
    );
  }
}

class _LinuxWindowButton extends StatelessWidget {
  final IconData icon;
  final double iconSize;
  final double iconRotation;
  final String tooltip;
  final Color foregroundColor;
  final VoidCallback onPressed;
  final bool isClose;
  final bool isWindowFocused;

  const _LinuxWindowButton({
    required this.icon,
    this.iconSize = 14,
    this.iconRotation = 0,
    required this.tooltip,
    required this.foregroundColor,
    required this.onPressed,
    this.isClose = false,
    this.isWindowFocused = true,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isLightTheme = Theme.of(context).brightness == Brightness.light;
    final closeHoverColor = HSLColor.fromColor(colorScheme.error)
        .withLightness(isWindowFocused ? 0.78 : 0.58)
        .toColor();
    return SizedBox(
      width: 24,
      height: 32,
      child: Center(
        child: IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          icon: Transform.rotate(
            angle: iconRotation,
            child: Icon(icon, size: iconSize),
          ),
          style:
              IconButton.styleFrom(
                foregroundColor: foregroundColor,
                hoverColor: isClose
                    ? closeHoverColor
                    : (isLightTheme ? Colors.black : Colors.white),
                minimumSize: const Size(24, 24),
                fixedSize: const Size(24, 24),
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ).copyWith(
                foregroundColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.hovered)) {
                    return isLightTheme ? Colors.white : Colors.black;
                  }
                  return foregroundColor;
                }),
              ),
        ),
      ),
    );
  }
}

class _WindowButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final Color foregroundColor;
  final bool isClose;

  const _WindowButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    required this.foregroundColor,
    this.isClose = false,
  });

  @override
  State<_WindowButton> createState() => _WindowButtonState();
}

class _WindowButtonState extends State<_WindowButton> {
  bool _isHovered = false;
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isLinux = Platform.isLinux;

    // Background color
    final Color bgColor;
    if (widget.isClose && _isHovered) {
      bgColor = isLinux ? colorScheme.errorContainer : const Color(0xFFE81123);
    } else if (_isPressed) {
      bgColor = isDark
          ? Colors.white.withValues(alpha: 0.0419)
          : Colors.black.withValues(alpha: 0.0241);
    } else if (_isHovered) {
      bgColor = isDark
          ? Colors.white.withValues(alpha: 0.0605)
          : Colors.black.withValues(alpha: 0.0373);
    } else {
      bgColor = Colors.transparent;
    }

    // Icon color
    final Color iconColor;
    if (widget.isClose && _isHovered) {
      iconColor = Colors.white;
    } else if (_isPressed) {
      iconColor = isDark
          ? Colors.white.withValues(alpha: 0.786)
          : Colors.black.withValues(alpha: 0.6063);
    } else {
      iconColor = isDark
          ? Colors.white
          : Colors.black.withValues(alpha: 0.8956);
    }

    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() {
          _isHovered = false;
          _isPressed = false;
        }),
        child: GestureDetector(
          onTap: widget.onPressed,
          onTapDown: (_) => setState(() => _isPressed = true),
          onTapUp: (_) => setState(() => _isPressed = false),
          onTapCancel: () => setState(() => _isPressed = false),
          child: Container(
            width: 46,
            height: 40,
            color: bgColor,
            child: Icon(widget.icon, size: 16, color: iconColor),
          ),
        ),
      ),
    );
  }
}
