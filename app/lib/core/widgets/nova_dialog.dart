/// Shared desktop dialog shell and 180 ms ease-out modal presentation helper.
library;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../theme.dart';
import '../../l10n/app_localizations.dart';

/// Displays a modal dialog with a crisp 180 ms ease-out fade + slight scale.
Future<T?> showNovaDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: NovaMotion.standard,
    pageBuilder: (ctx, animation, secondaryAnimation) => builder(ctx),
    transitionBuilder: (ctx, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: NovaMotion.curve,
        reverseCurve: NovaMotion.curve,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.97, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Consistent NovaDrop modal shell:
/// - Width 560 (configurable only where a two-pane rail needs slightly more)
/// - `surfaceContainerHigh` background, 1 px `outlineVariant` border, radius 14
/// - Header with 16 px SemiBold title, optional leading/trailing widgets, and close button
/// - 24 px content padding and 16 px section rhythm
/// - 1 px divider above right-aligned footer actions
class NovaDialogShell extends StatelessWidget {
  const NovaDialogShell({
    super.key,
    required this.title,
    required this.body,
    required this.actions,
    this.width = NovaDimens.dialogWidth,
    this.height,
    this.leading,
    this.headerTrailing,
    this.bodyPadding = const EdgeInsets.all(NovaSpace.s24),
    this.showCloseButton = true,
    this.onClose,
    this.errorText,
  });

  final String title;
  final Widget body;
  final List<Widget> actions;
  final double width;
  final double? height;
  final Widget? leading;
  final Widget? headerTrailing;
  final EdgeInsetsGeometry bodyPadding;
  final bool showCloseButton;
  final VoidCallback? onClose;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final nova = context.novaColors;
    final l10n = AppLocalizations.of(context);

    return Dialog(
      backgroundColor: scheme.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(NovaSpace.s16),
      shape: RoundedRectangleBorder(
        borderRadius: NovaRadius.dialogBorder,
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: width,
          minWidth: width,
          maxHeight: height ?? 680,
        ),
        child: SizedBox(
          width: width,
          height: height,
          child: Column(
            mainAxisSize: height != null ? MainAxisSize.max : MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Header
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(
                  NovaSpace.s24,
                  NovaSpace.s16,
                  NovaSpace.s16,
                  NovaSpace.s16,
                ),
                child: Row(
                  children: <Widget>[
                    if (leading != null) ...<Widget>[
                      leading!,
                      const SizedBox(width: NovaSpace.s12),
                    ],
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NovaType.style(
                          size: NovaType.dialogTitle,
                          weight: NovaType.semiBold,
                          color: nova.textPrimary,
                        ),
                      ),
                    ),
                    if (headerTrailing != null) ...<Widget>[
                      const SizedBox(width: NovaSpace.s12),
                      headerTrailing!,
                    ],
                    if (showCloseButton) ...<Widget>[
                      const SizedBox(width: NovaSpace.s8),
                      IconButton(
                        tooltip: l10n?.btnClose ?? 'Close',
                        visualDensity: VisualDensity.compact,
                        style: IconButton.styleFrom(
                          minimumSize: const Size(32, 32),
                          padding: EdgeInsets.zero,
                          shape: RoundedRectangleBorder(
                            borderRadius: NovaRadius.smallBorder,
                          ),
                        ),
                        onPressed:
                            onClose ?? () => Navigator.of(context).maybePop(),
                        icon: Icon(
                          Symbols.close_rounded,
                          size: NovaDimens.iconTable,
                          color: nova.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const Divider(height: 1),
              // Body
              if (height != null)
                Expanded(
                  child: Padding(padding: bodyPadding, child: body),
                )
              else
                Flexible(
                  child: SingleChildScrollView(
                    padding: bodyPadding,
                    child: body,
                  ),
                ),
              if (errorText != null && errorText!.isNotEmpty)
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(
                    NovaSpace.s24,
                    0,
                    NovaSpace.s24,
                    NovaSpace.s12,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: NovaSpace.s12,
                      vertical: NovaSpace.s8,
                    ),
                    decoration: BoxDecoration(
                      color: nova.statusError.withValues(alpha: 0.10),
                      borderRadius: NovaRadius.smallBorder,
                      border: Border.all(
                        color: nova.statusError.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Symbols.error_rounded,
                          size: NovaDimens.iconTable,
                          color: nova.statusError,
                        ),
                        const SizedBox(width: NovaSpace.s8),
                        Expanded(
                          child: Text(
                            errorText!,
                            style: NovaType.style(
                              size: NovaType.caption,
                              color: nova.statusError,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const Divider(height: 1),
              // Right-aligned footer
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(
                  NovaSpace.s24,
                  NovaSpace.s12,
                  NovaSpace.s24,
                  NovaSpace.s16,
                ),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: NovaSpace.s8,
                  runSpacing: NovaSpace.s8,
                  children: actions,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Reusable `surfaceContainerLow` settings/info card with 10 px radius and
/// 1 px `outlineVariant` border.
class NovaSectionCard extends StatelessWidget {
  const NovaSectionCard({
    super.key,
    required this.child,
    this.title,
    this.subtitle,
    this.padding = const EdgeInsets.all(NovaSpace.s16),
  });

  final String? title;
  final String? subtitle;
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final nova = context.novaColors;

    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: NovaRadius.cardBorder,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (title != null) ...<Widget>[
            Text(
              title!,
              style: NovaType.style(
                size: NovaType.body,
                weight: NovaType.semiBold,
                color: nova.textPrimary,
              ),
            ),
            if (subtitle != null) ...<Widget>[
              const SizedBox(height: NovaSpace.s4),
              Text(
                subtitle!,
                style: NovaType.style(
                  size: NovaType.caption,
                  color: nova.textMuted,
                ),
              ),
            ],
            const SizedBox(height: NovaSpace.s12),
          ],
          child,
        ],
      ),
    );
  }
}

/// Rounded 32 px colored category tile holding an 18 px Material Symbol.
class CategoryIconTile extends StatelessWidget {
  const CategoryIconTile({
    super.key,
    required this.category,
    required this.icon,
    this.size = NovaDimens.categoryTileSize,
    this.iconSize = NovaDimens.iconTable,
  });

  final String category;
  final IconData icon;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final tile = BrandColors.categoryTile(
      category,
      Theme.of(context).brightness,
    );
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tile.bg,
        borderRadius: NovaRadius.smallBorder,
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: iconSize, color: tile.fg),
    );
  }
}
