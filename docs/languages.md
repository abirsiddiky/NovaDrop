# Languages & Internationalization

NovaDrop supports multiple interface languages out of the box using Flutter's standard ARB (`gen-l10n`) pipeline, with automatic right-to-left (RTL) layout mirroring and bundled Bangla glyph support.

## Supported Languages

| Locale | Native Name | Direction | Translation Status |
| :--- | :--- | :---: | :--- |
| `en` | English | LTR | Source catalog (`app/lib/l10n/app_en.arb`) |
| `bn` | বাংলা (Bangla) | LTR | Machine-assisted — **needs native speaker review** |
| `ar` | العربية (Arabic) | RTL | Machine-assisted — **needs native speaker review** |
| `hi` | हिन्दी (Hindi) | LTR | Machine-assisted — **needs native speaker review** |
| `ur` | اردو (Urdu) | RTL | Machine-assisted — **needs native speaker review** |

> **Important note on translations:** All non-English catalogs (`app_bn.arb`, `app_ar.arb`, `app_hi.arb`, and `app_ur.arb`) were drafted with machine assistance to provide full coverage from day one. Native speakers are warmly encouraged to review phrasing, idioms, and plural forms and submit improvements via pull requests.

## Selecting a Language

1. **First start:** The first time NovaDrop launches, a language picker dialog lists all available languages using their native names. Selecting a language applies it immediately without restarting.
2. **Any time later:** Open **View -> Language** from the menu bar, or **Options -> Appearance -> Language**. Changes are saved to daemon settings and take effect immediately.
3. **Windows installer:** The Inno Setup installer offers its own language selection dialog (English and Bangla) before installation begins.

## Right-to-Left (RTL) Support

When Arabic (`ar`) or Urdu (`ur`) is active:
- Flutter's `Directionality` automatically mirrors the menu bar, toolbar, sidebar placement, column layout, dialogs, and the multi-segment progress bar.
- URLs, magnet links, and file system paths keep left-to-right text direction inside translated labels and fields so technical strings remain readable.

## Bangla Font Support

To ensure clean Bangla script rendering on every Windows installation without relying on system font availability, NovaDrop bundles **Noto Sans Bengali** (Regular and Medium weights) under the SIL Open Font License 1.1:
- Font files and license: `app/assets/fonts/NotoSansBengali-Regular.ttf`, `app/assets/fonts/NotoSansBengali-Medium.ttf`, and `app/assets/fonts/OFL.txt`.
- Configured as a fallback font family (`NotoSansBengali`) across NovaDrop's Material 3 `TextTheme`.

## Adding or Reviewing a Translation

1. Copy `app/lib/l10n/app_en.arb` to `app/lib/l10n/app_<locale>.arb` and update `"@@locale"`.
2. Translate the string values while preserving every `{placeholder}` name and ICU `plural` / `select` variable exactly as written.
3. Add the language entry to `kSupportedLanguages` in `app/lib/features/language/language_picker_dialog.dart`.
4. Run the validation script and regenerate Dart bindings:

```powershell
dart run tools/i18n-check.dart
cd app
flutter gen-l10n
flutter test
```

`tools/i18n-check.dart` fails CI if any ARB file is missing a key, contains an unknown key, or has a placeholder mismatch against `app_en.arb`.
