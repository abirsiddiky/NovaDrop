/// Custom 36 px desktop title bar uniting the NovaDrop brand mark, menu bar,
/// drag-to-move handle, and custom Minimize / Maximize-Restore / Close controls.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/theme.dart';
import '../../l10n/app_localizations.dart';

/// Frameless 36 px desktop window title bar.
class NovaTitleBar extends StatefulWidget {
  const NovaTitleBar({
    super.key,
    required this.menuBar,
    this.onCloseRequested,
  });

  /// Top-level `MenuBar` (Tasks / File / Downloads / View / Help).
  final Widget menuBar;

  /// Optional custom close handler (falls back to `windowManager.close()`).
  final VoidCallback? onCloseRequested;

  @override
  State<NovaTitleBar> createState() => _NovaTitleBarState();
}

class _NovaTitleBarState extends State<NovaTitleBar> with WindowListener {
  bool _isMaximized = false;

  bool get _supportsWindowManager =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux);

  @override
  void initState() {
    super.initState();
    if (_supportsWindowManager) {
      windowManager.addListener(this);
      unawaited(_syncMaximized());
    }
  }

  Future<void> _syncMaximized() async {
    try {
      final maxed = await windowManager.isMaximized();
      if (mounted && maxed != _isMaximized) {
        setState(() => _isMaximized = maxed);
      }
    } catch (_) {}
  }

  @override
  void onWindowMaximize() {
    if (mounted) setState(() => _isMaximized = true);
  }

  @override
  void onWindowUnmaximize() {
    if (mounted) setState(() => _isMaximized = false);
  }

  @override
  void dispose() {
    if (_supportsWindowManager) {
      windowManager.removeListener(this);
    }
    super.dispose();
  }

  Future<void> _toggleMaximize() async {
    if (!_supportsWindowManager) return;
    try {
      if (await windowManager.isMaximized()) {
        await windowManager.unmaximize();
      } else {
        await windowManager.maximize();
      }
    } catch (_) {}
  }

  Future<void> _minimize() async {
    if (!_supportsWindowManager) return;
    try {
      await windowManager.minimize();
    } catch (_) {}
  }

  Future<void> _close() async {
    if (widget.onCloseRequested != null) {
      widget.onCloseRequested!();
      return;
    }
    if (!_supportsWindowManager) return;
    try {
      await windowManager.close();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final nova = context.novaColors;

    return Container(
      height: NovaDimens.titleBarHeight,
      color: scheme.surfaceContainerLow,
      child: Row(
        children: <Widget>[
          // Brand mark + app name (draggable)
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onPanStart: (_) {
              if (_supportsWindowManager) {
                unawaited(windowManager.startDragging());
              }
            },
            onDoubleTap: _toggleMaximize,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(
                start: NovaSpace.s12,
                end: NovaSpace.s12,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Image.asset(
                    kNovaLogoMarkAsset,
                    width: 20,
                    height: 20,
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.medium,
                  ),
                  const SizedBox(width: NovaSpace.s8),
                  Text(
                    l10n.appTitle,
                    style: NovaType.style(
                      size: NovaType.tableBody,
                      weight: NovaType.semiBold,
                      color: nova.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Inline menu bar
          widget.menuBar,
          // Draggable spacer
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: (_) {
                if (_supportsWindowManager) {
                  unawaited(windowManager.startDragging());
                }
              },
              onDoubleTap: _toggleMaximize,
              child: const SizedBox.expand(),
            ),
          ),
          // Window control buttons
          _WindowControlButton(
            tooltip: l10n.tooltipMinimize,
            icon: Symbols.remove_rounded,
            onPressed: _minimize,
          ),
          _WindowControlButton(
            tooltip: _isMaximized ? l10n.tooltipRestore : l10n.tooltipMaximize,
            icon: _isMaximized
                ? Symbols.filter_none_rounded
                : Symbols.crop_square_rounded,
            iconSize: 15,
            onPressed: _toggleMaximize,
          ),
          _WindowControlButton(
            tooltip: l10n.tooltipClose,
            icon: Symbols.close_rounded,
            isClose: true,
            onPressed: _close,
          ),
        ],
      ),
    );
  }
}

class _WindowControlButton extends StatefulWidget {
  const _WindowControlButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.isClose = false,
    this.iconSize = 17,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final bool isClose;
  final double iconSize;

  @override
  State<_WindowControlButton> createState() => _WindowControlButtonState();
}

class _WindowControlButtonState extends State<_WindowControlButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final nova = context.novaColors;

    final Color bg;
    final Color fg;
    if (widget.isClose) {
      bg = _pressed
          ? BrandColors.windowCloseRed.withValues(alpha: 0.85)
          : (_hovered ? BrandColors.windowCloseRed : Colors.transparent);
      fg = (_hovered || _pressed) ? Colors.white : nova.textSecondary;
    } else {
      bg = _pressed
          ? nova.rowSelected
          : (_hovered ? nova.rowHover : Colors.transparent);
      fg = (_hovered || _pressed) ? nova.textPrimary : nova.textSecondary;
    }

    return Tooltip(
      message: widget.tooltip,
      child: Semantics(
        button: true,
        label: widget.tooltip,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() {
            _hovered = false;
            _pressed = false;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) {
              setState(() => _pressed = false);
              widget.onPressed();
            },
            onTapCancel: () => setState(() => _pressed = false),
            child: AnimatedContainer(
              duration: NovaMotion.fast,
              curve: NovaMotion.curve,
              width: 44,
              height: NovaDimens.titleBarHeight,
              color: bg,
              alignment: Alignment.center,
              child: Icon(widget.icon, size: widget.iconSize, color: fg),
            ),
          ),
        ),
      ),
    );
  }
}
