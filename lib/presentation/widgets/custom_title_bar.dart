import 'dart:io' show File, Platform;

import 'package:flutter/material.dart';
import 'package:libadwaita/libadwaita.dart';
import 'package:snap_layouts/snap_layouts.dart';
import 'package:window_manager/window_manager.dart';
import 'package:yaru/yaru.dart';
import '../providers/download_state_provider.dart';

class CustomTitleBar extends StatefulWidget {
  final String title;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final Widget? leading;

  const CustomTitleBar({super.key, this.title = 'LAN Nexus', this.backgroundColor, this.foregroundColor, this.leading});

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
        final value = parts.sublist(1).join('=').replaceAll('"', '').toLowerCase();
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

    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: backgroundColor,
        border: Border(bottom: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.2), width: 1)),
      ),
      child: Row(
        children: [
          // Leading widget (optional icon or back button)
          if (widget.leading != null) widget.leading!,

          // Title - draggable area with double-tap to maximize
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
                      widget.title,
                      style: TextStyle(color: foregroundColor, fontSize: 13, fontWeight: FontWeight.w500),
                    ),
                    // Download indicator
                    ListenableBuilder(
                      listenable: DownloadStateProvider(),
                      builder: (context, child) {
                        final downloadState = DownloadStateProvider();
                        if (!downloadState.hasActiveDownloads) return const SizedBox.shrink();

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
                                  valueColor: AlwaysStoppedAnimation<Color>(colorScheme.primary),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${downloadState.activeDownloadCount} downloading',
                                style: TextStyle(color: foregroundColor.withValues(alpha: 0.7), fontSize: 11),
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

          // Window control buttons
          if (isLinux)
            FutureBuilder<bool>(
              future: _isUbuntuFuture,
              builder: (context, snapshot) {
                final isUbuntu = snapshot.data ?? false;
                if (isUbuntu) {
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      YaruWindowControl(type: YaruWindowControlType.minimize, onTap: windowManager.minimize),
                      SizedBox.fromSize(size: Size(4, 4)),
                      FutureBuilder(
                        future: windowManager.isMaximized(),
                        builder: (context, maximizeSnapshot) {
                          final isMaximized = maximizeSnapshot.data ?? false;
                          return YaruWindowControl(
                            type: isMaximized ? YaruWindowControlType.restore : YaruWindowControlType.maximize,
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
                      YaruWindowControl(type: YaruWindowControlType.close, onTap: windowManager.close),
                      SizedBox.fromSize(size: Size(4, 4)),
                    ],
                  );
                }
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AdwWindowButton(
                      buttonType: WindowButtonType.minimize,
                      onPressed: windowManager.minimize,
                      nativeControls: false,
                    ),
                    FutureBuilder(
                      future: windowManager.isMaximized(),
                      builder: (context, maximizeSnapshot) {
                        return AdwWindowButton(
                          buttonType: WindowButtonType.maximize,
                          onPressed: () async {
                            if (await windowManager.isMaximized()) {
                              windowManager.unmaximize();
                            } else {
                              windowManager.maximize();
                            }
                          },
                          nativeControls: false,
                        );
                      },
                    ),
                    AdwWindowButton(
                      buttonType: WindowButtonType.close,
                      onPressed: windowManager.close,
                      nativeControls: false,
                    ),
                  ],
                );
              },
            )
          else ...[
            _WindowButton(
              icon: Icons.remove,
              tooltip: 'Minimize',
              foregroundColor: foregroundColor,
              onPressed: () {
                windowManager.minimize();
              },
            ),
            FutureBuilder(
              future: windowManager.isMaximized(),
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return SnapLayoutsButton.maximize(
                    brightness: Theme.of(context).brightness,
                    onPressed: () async {
                      windowManager.maximize();
                    },
                  );
                }
                final isMaximized = snapshot.data ?? false;
                if (isMaximized) {
                  return SnapLayoutsButton.unmaximize(
                    brightness: Theme.of(context).brightness,
                    onPressed: () async {
                      windowManager.unmaximize();
                    },
                  );
                }
                return SnapLayoutsButton.maximize(
                  brightness: Theme.of(context).brightness,
                  onPressed: () async {
                    windowManager.maximize();
                  },
                );
              },
            ),
            _WindowButton(
              icon: Icons.close,
              tooltip: 'Close',
              foregroundColor: foregroundColor,
              isClose: true,
              onPressed: () {
                windowManager.close();
              },
            ),
          ],
        ],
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

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    Color hoverColor;
    final isLinux = Platform.isLinux;

    if (widget.isClose) {
      hoverColor = _isHovered ? (isLinux ? colorScheme.errorContainer : Colors.red) : Colors.transparent;
    } else {
      hoverColor = _isHovered ? colorScheme.onSurface.withValues(alpha: 0.05) : Colors.transparent;
    }

    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          onTap: widget.onPressed,
          child: Container(
            width: 46,
            height: 40,
            color: hoverColor,
            child: Icon(
              widget.icon,
              size: 16,
              color: widget.isClose && _isHovered ? Colors.white : widget.foregroundColor,
            ),
          ),
        ),
      ),
    );
  }
}
