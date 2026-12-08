# Contributing to NovaDrop

Thank you for helping improve NovaDrop! Contributions of bug reports, fixes, features, tests, and native-speaker translation reviews are welcome.

## Clean-Room & Licensing Policy

NovaDrop is original MIT-licensed software written from scratch. By submitting a pull request, you confirm that your contribution is your own original work (or properly attributed under a compatible permissive license) and does not copy code, text, images, or assets from GPL or proprietary download managers.

## Development Setup

1. Install **Go 1.23+**, **Flutter (stable)** with Windows desktop support, and **Node.js 20+**.
2. Clone the repository and verify the baseline test suite passes:

```powershell
$env:CGO_ENABLED = '0'
go vet ./...
go test -count=1 ./...
node tools/extension-unit.test.mjs
dart run tools/i18n-check.dart

cd app
flutter pub get
flutter gen-l10n
flutter analyze
flutter test
```

## Coding Standards

- **Pure Go only (`CGO_ENABLED=0`):** Do not introduce CGO dependencies. Always use `path/filepath` rather than hard-coded path separators.
- **No external dependency sprawl:** Discuss any new Go or Flutter dependency in an issue before adding it to `go.mod` or `app/pubspec.yaml`.
- **Internationalization & RTL:** Put all user-visible Flutter strings into `app/lib/l10n/app_en.arb` and update all locale ARB files (`app_bn.arb`, `app_ar.arb`, `app_hi.arb`, `app_ur.arb`). Use directional widgets (`EdgeInsetsDirectional`, `AlignmentDirectional`, `TextAlign.start/end`) so Arabic and Urdu mirror properly. Run `dart run tools/i18n-check.dart`.
- **Logging hygiene:** Never log URL query strings, `Cookie` headers, `Authorization` headers, or the daemon `X-Auth-Token`.

## Brand Assets & Repository Social Preview

- Master SVGs live in `docs/brand/svg/` and guidelines live in `docs/brand/BRAND.md`.
- Regenerate all icons, tray variants, installer BMPs, and web graphics with one command: `node tools/brand/build-brand.mjs`.
- **GitHub Social Preview:** Upload `docs/images/social-preview.png` (1280×640) under **Repository Settings -> General -> Social preview**.

## Improving Translations

See [docs/languages.md](docs/languages.md) for instructions on reviewing machine-assisted translations (`bn`, `ar`, `hi`, `ur`) or adding a new locale.
