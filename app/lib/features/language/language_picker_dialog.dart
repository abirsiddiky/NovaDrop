/// Supported UI language definitions and the first-run language picker dialog.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/theme.dart';
import '../../core/widgets/nova_dialog.dart';
import '../../l10n/app_localizations.dart';
import '../downloads/downloads_provider.dart';

/// Metadata describing a supported NovaDrop UI locale.
class SupportedLanguage {
  const SupportedLanguage({
    required this.code,
    required this.nativeName,
    required this.englishName,
    this.isRtl = false,
  });

  final String code;
  final String nativeName;
  final String englishName;
  final bool isRtl;

  /// Label displayed in dropdowns and pickers.
  String get displayLabel =>
      nativeName == englishName ? nativeName : '$nativeName ($englishName)';
}

/// Ordered list of all interface languages bundled with NovaDrop.
const List<SupportedLanguage> kSupportedLanguages = <SupportedLanguage>[
  SupportedLanguage(code: 'en', nativeName: 'English', englishName: 'English'),
  SupportedLanguage(code: 'bn', nativeName: 'বাংলা', englishName: 'Bangla'),
  SupportedLanguage(
    code: 'ar',
    nativeName: 'العربية',
    englishName: 'Arabic',
    isRtl: true,
  ),
  SupportedLanguage(code: 'hi', nativeName: 'हिन्दी', englishName: 'Hindi'),
  SupportedLanguage(
    code: 'ur',
    nativeName: 'اردو',
    englishName: 'Urdu',
    isRtl: true,
  ),
];

/// Returns a valid supported language code, falling back to `'en'`.
String normalizeLanguageCode(String code) {
  final lower = code.trim().toLowerCase();
  for (final lang in kSupportedLanguages) {
    if (lang.code == lower) return lang.code;
  }
  return 'en';
}

/// Modal dialog displayed on first launch so the user can choose their
/// preferred language with instant live preview.
class LanguagePickerDialog extends ConsumerStatefulWidget {
  const LanguagePickerDialog({
    super.key,
    required this.initialLanguage,
  });

  final String initialLanguage;

  @override
  ConsumerState<LanguagePickerDialog> createState() =>
      _LanguagePickerDialogState();
}

class _LanguagePickerDialogState extends ConsumerState<LanguagePickerDialog> {
  late String _selected;

  @override
  void initState() {
    super.initState();
    _selected = normalizeLanguageCode(widget.initialLanguage);
  }

  Future<void> _selectLanguage(String code) async {
    setState(() => _selected = code);
    await ref
        .read(downloadsProvider.notifier)
        .updateSettings(<String, dynamic>{'language': code});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final nova = context.novaColors;
    final scheme = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;

    return NovaDialogShell(
      width: 480,
      title: l10n.dialogLanguagePickerTitle,
      showCloseButton: false,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Image.asset(
              novaHorizontalLogoAsset(brightness),
              height: 36,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.medium,
            ),
          ),
          const SizedBox(height: NovaSpace.s12),
          Text(
            l10n.dialogLanguagePickerSubtitle,
            style: NovaType.style(
              size: NovaType.tableBody,
              color: nova.textSecondary,
            ),
          ),
          const SizedBox(height: NovaSpace.s16),
          for (final lang in kSupportedLanguages)
            Padding(
              padding: const EdgeInsets.only(bottom: NovaSpace.s8),
              child: InkWell(
                borderRadius: NovaRadius.cardBorder,
                onTap: () => _selectLanguage(lang.code),
                child: AnimatedContainer(
                  duration: NovaMotion.fast,
                  curve: NovaMotion.curve,
                  padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: NovaSpace.s12,
                    vertical: NovaSpace.s12,
                  ),
                  decoration: BoxDecoration(
                    color: _selected == lang.code
                        ? scheme.secondaryContainer
                        : scheme.surfaceContainerLow,
                    borderRadius: NovaRadius.cardBorder,
                    border: Border.all(
                      color: _selected == lang.code
                          ? scheme.primary
                          : scheme.outlineVariant,
                    ),
                  ),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        _selected == lang.code
                            ? Symbols.radio_button_checked_rounded
                            : Symbols.radio_button_unchecked_rounded,
                        size: NovaDimens.iconTable,
                        color: _selected == lang.code
                            ? scheme.primary
                            : nova.textMuted,
                      ),
                      const SizedBox(width: NovaSpace.s12),
                      Expanded(
                        child: Text(
                          lang.nativeName,
                          style: NovaType.style(
                            size: NovaType.body,
                            weight: NovaType.medium,
                            color: nova.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        lang.englishName,
                        style: NovaType.style(
                          size: NovaType.caption,
                          color: nova.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: NovaSpace.s4),
          Text(
            l10n.langMachineNote,
            style: NovaType.style(
              size: NovaType.caption,
              color: nova.textMuted,
            ),
          ),
        ],
      ),
      actions: <Widget>[
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_selected),
          child: Text(l10n.btnContinue),
        ),
      ],
    );
  }
}
