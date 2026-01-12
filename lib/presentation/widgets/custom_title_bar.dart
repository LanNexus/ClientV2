import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

class CustomTitleBar extends StatefulWidget {
  final String title;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final Widget? leading;

  const CustomTitleBar({super.key, this.title = 'LAN Nexus', this.backgroundColor, this.foregroundColor, this.leading});

  @override
  State<CustomTitleBar> createState() => _CustomTitleBarState();
}

class _CustomTitleBarState extends State<CustomTitleBar> with WindowListener {
  bool _isMaximized = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    _checkMaximized();
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  Future<void> _checkMaximized() async {
    final isMaximized = await windowManager.isMaximized();
    if (mounted) {
      setState(() {
        _isMaximized = isMaximized;
      });
    }
  }

  @override
  void onWindowMaximize() {
    setState(() {
      _isMaximized = true;
    });
  }

  @override
  void onWindowUnmaximize() {
    setState(() {
      _isMaximized = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final backgroundColor = widget.backgroundColor ?? colorScheme.surface;
    final foregroundColor = widget.foregroundColor ?? colorScheme.onSurface;

    return GestureDetector(
      onPanStart: (details) {
        windowManager.startDragging();
      },
      child: Container(
        height: 40,
        decoration: BoxDecoration(
          color: backgroundColor,
          border: Border(bottom: BorderSide(color: colorScheme.outlineVariant.withOpacity(0.2), width: 1)),
        ),
        child: Row(
          children: [
            // Leading widget (optional icon or back button)
            if (widget.leading != null) widget.leading!,

            // Title
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(left: 16),
                child: Text(
                  widget.title,
                  style: TextStyle(color: foregroundColor, fontSize: 13, fontWeight: FontWeight.w500),
                ),
              ),
            ),

            // Window control buttons
            _WindowButton(
              icon: Icons.remove,
              tooltip: 'Minimize',
              foregroundColor: foregroundColor,
              onPressed: () {
                windowManager.minimize();
              },
            ),
            _WindowButton(
              icon: _isMaximized ? Icons.filter_none : Icons.crop_square,
              tooltip: _isMaximized ? 'Restore' : 'Maximize',
              foregroundColor: foregroundColor,
              onPressed: () async {
                if (await windowManager.isMaximized()) {
                  windowManager.unmaximize();
                } else {
                  windowManager.maximize();
                }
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

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    Color hoverColor;

    if (widget.isClose) {
      hoverColor = _isHovered ? Colors.red : Colors.transparent;
    } else {
      hoverColor = _isHovered ? colorScheme.onSurface.withOpacity(0.1) : Colors.transparent;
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
