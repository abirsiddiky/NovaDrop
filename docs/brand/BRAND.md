# NovaDrop Brand Guidelines

## Concept — Converging Streams Drop

NovaDrop's mark expresses the core of a multi-segment download manager in just three geometric shapes (rounded-square container + seamless converging streams + four-point spark): **three parallel download streams** descend and merge cleanly at 45° into **one sharp downward drop point**, crowned by a **four-point Nova spark**.

- **Parallel vertical streams:** Multi-connection segmented speed and resumable reliability.
- **45° convergence into a single point:** Seamless unification into one verified file.
- **Amber four-point star:** The "Nova" spark — clarity, energy, and instant recognition at 16 px.

No clouds, no stock arrows, no text inside the icon mark, and no resemblance to other download managers.

> **GitHub Social Preview:** Upload `docs/images/social-preview.png` (1280×640) in **Repository Settings -> General -> Social preview**.

---

## Color Palette

Anchored to NovaDrop's Material 3 seed color (`kNovaSeedColor = #1D5FD6` in `app/lib/core/theme.dart`):

| Role | Name | Hex | Usage |
| :--- | :--- | :--- | :--- |
| **Primary** | Steel Cobalt | `#1D5FD6` | Material 3 seed color, app icon top stop, primary CTAs, `"Drop"` wordmark on light |
| **Primary Dark** | Deep Cobalt | `#133E94` | Subtle two-stop gradient base on full-size app icon and installer sidebar |
| **Primary Light (Dark UI)** | Sky Cobalt | `#5A95F8` | `"Drop"` wordmark accent and active transfer highlights on dark surfaces |
| **Accent** | Nova Amber | `#F59E0B` | Four-point Nova spark and subtle brand highlights |
| **Background Light** | Soft Paper | `#FAFAFB` | Light theme window canvas (`NovaColors.light.canvas`) |
| **Background Dark** | Deep Slate | `#14161A` | Dark theme window canvas (`NovaColors.dark.canvas`) |
| **Text Light** | Cool Mist | `#EEF1F6` | Primary text and `"Nova"` wordmark on dark backgrounds |
| **Text Dark** | Ink Slate | `#14171F` | Primary text and `"Nova"` wordmark on light backgrounds |

---

## Master SVG Files (`docs/brand/svg/`)

All master SVGs use plain attributes, basic shapes/paths, zero `<text>` elements, zero external fonts, zero filters, and zero embedded rasters:

- `novadrop-mark.svg` — Full-color 1024×1024 app icon (`rx=225`, ~22% corner radius, >=12.9% safe padding).
- `novadrop-mark-small.svg` — Simplified, bolder 1024×1024 mark tuned for 16, 20, 24, and 32 px.
- `novadrop-mark-mono.svg` — Single-color symbol only (`fill="#000000"`, no tile) for recolored system tray icons.
- `novadrop-logo-horizontal-light.svg` / `novadrop-logo-horizontal-dark.svg` — Full-color mark + outlined `"NovaDrop"` wordmark for light and dark pages.
- `novadrop-logo-stacked.svg` — Full-color mark stacked above outlined `"NovaDrop"` wordmark (used for installer artwork).

---

## Clear-Space & Minimum Sizes

- **Clear space:** Maintain empty margin equal to at least **1× the width of one stream bar** (~12% of the mark width) on all four sides around the mark or lockup.
- **Minimum icon size:** **16 × 16 px** (always use `novadrop-mark-small.svg` at <= 32 px, or `novadrop-mark-mono.svg` for monochrome system tray icons).
- **Minimum horizontal lockup height:** **28 px** on screen (so `"NovaDrop"` remains crisp).
- **Minimum stacked lockup width:** **96 px**.

---

## Do / Don't

**Do:**
- Use `novadrop-mark-small.svg` for sizes 16–32 px and `novadrop-mark.svg` for 40 px and up.
- Pair `novadrop-logo-horizontal-light` with light backgrounds (`#FAFAFB` / `#FFFFFF`) and `novadrop-logo-horizontal-dark` with dark backgrounds (`#14161A` / `#1B1E24`).
- Keep the 22% rounded-square container intact when displaying the app icon.

**Don't:**
- Do not stretch, skew, rotate, or recolor the spark away from `#F59E0B` (except in strict 1-color monochrome contexts).
- Do not add drop shadows, outer glows, bevels, or busy photo backgrounds behind the mark.
- Do not recreate the wordmark using live `<text>` or unapproved system fonts.
- Do not place the light-background lockup on dark surfaces or vice versa.
