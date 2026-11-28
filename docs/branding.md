> **Keep this file updated after any code change in this area — do not let it drift from actual implementation.**

# LifeChain — G70 Branding Guide (for Claude Code)

**Status (branch `branding-1`): Steps 0, 2, 4, 5, 6, 7 BUILT. Step 3 BUILT (G70 LifeChain logo, redrawn in Jost from the G70 TSE Prime mark: image set, launch screen and 1024 app icon; sources in `docs/brand/g70-lifechain-logo.*`). Step 8 partial (login light/dark only).** Defaults in use: system font (Jost not bundled), "by G70" lockup, no tagline, darkened slate dark mode. Goal: make the `LifeChain` iOS app (`~/repos/G70LifeChain`, native SwiftUI) look like it belongs to **g70.world**.

## Step 0 results (2026-11-28)

- **Source:** `scripts/brand/extract-brand.mjs` → `docs/brand/extracted.json`, `home-top.png`, `home-full.png`, `logo-original.png`. The site (a Lovable build) exposes a `:root` CSS-variable theme, so the colors are exact values, not readings off a screenshot.
- **Extracted palette:** `--brand #7A9CC0` (logo field, brand band, link text), `--secondary #547EA4` (the "Request a Meeting" button), `--accent #95C1E7`, gold `--primary #CFC0AD` (`--gradient-gold`), slate `--background #415465` / `--card #384858`, paper `#FFFFFF` / ink `#111111`, black `#000000` (LOGIN buttons, footer).
- **Font:** **Jost** (weights 300/400/500/700) is used for all site text. Google Fonts, **SIL OFL 1.1**, so it is free to bundle.
- **Radius:** 12 px cards (extracted), `--radius` 0.25rem (4 px); LOGIN buttons are square.
- **Decisions:** `docs/brand-tokens.json`, with every value tagged `extracted` / `chosen`. White on `#547EA4` is 4.29:1, so the light primary is darkened to `#476D91` (5.43:1). Dark surfaces are darkened from the site's slate (`#415465` → `#1E2832`, `#384858` → `#26313C`) so the accent and status text pass. Status colors are chosen and independent of the brand.
- **Contrast:** `docs/brand/contrast.md` (from `scripts/brand/contrast.py`). **All text and UI pairs pass AA in light and dark.** `BrandMark #7A9CC0` (2.86:1 on white) and gold (1.78:1 on white) are **decorative only**.
- **Logo:** `logo-original.png` is **768×696 RGB PNG**, which is **below the ~1024 px threshold**. Its field is not transparent. It is not good enough for the 1024² app icon, so a vector (SVG/PDF) and a one-color white version are needed (open question 1).
- **Caveat:** `home-full.png` is mostly blank below the hero because the sections lazy-load. The hero, blue band, footer and logo confirm the palette.

## As built

- Colors: `scripts/brand/make-colorsets.py` writes `Assets.xcassets/AccentColor.colorset` plus `Assets.xcassets/Brand/*.colorset` from `docs/brand-tokens.json`. `project.yml` sets `ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME: AccentColor`.
- `LifeChain/Shared/Theme.swift`: Space, Radius (card 12, control 4), Palette (every colorset), Typeface (system font; `data` is monospaced).
- `LifeChain/Shared/BrandStyles.swift`: `.brandPrimary` / `.brandSecondary` button styles, `.brandCard(tint:)` (SurfaceElevated, hairline, 4 pt status edge; fill and edge are clipped together by the card shape so the edge follows the rounded corners), `StatusPill`, `BrandHeader` (logo, "LifeChain", "by G70", gold rule).
- Logo: `Assets.xcassets/Brand/G70Logo.imageset`, the unaltered site PNG as @3x. The launch screen uses `LaunchBackground` (`#7A9CC0`, same as the logo field) plus `G70Logo`.
- `LifeChainApp.init` configures the nav and tab bar appearance (semibold Dynamic-Type titles, accent selected tab); `.tint(AccentColor)` at the root.
- `ScanButton` → `.brandPrimary`; `ScanResultCard` → `.brandCard` with StatusSuccess/StatusDanger. In a Form/List the card clears the row background and uses 4 pt row insets, so the section's larger corner clip does not cut its corners.
- `LoginView`: `BrandHeader` row, full-width brand Sign in button, error as icon + `StatusDanger`, inline title "Sign in".
- Shipments section headers use `StatusPill` (`StatusDot.color` / `StatusDot.icon`). All former `.green/.orange/.red/.gray` now use status tokens, including `MockBadge` (StatusWarning) and the camera face indicators. Error texts gained icons.
- On iOS 26 the full-width buttons inside a `Form` row are clipped to the row's capsule shape, so the 4 pt control radius only shows outside forms (e.g. `ScanButton`).

## Read this first: what is verified and what is not

**Verified (from g70.world page content and from the repo):**
- The site presents as **G70 World / G70 Global Coalition**, framed "Golden Bridge for 70 Countries". The logo file is named **"G70 TSE Prime"**: `https://g70.world/__l5e/assets-v1/4f951fb6-187a-47f5-a918-83aa8c118ec8/g70_tse_prime_logo.png`.
- Layout language: full-width video hero, large statistic callouts, **card grids** (nine sectors, each with image, heading, short blurb), **zone cards** with a LOGIN button, a contact form, a footer (corporate office in Lehi, Utah; trademark claims).
- Tone on the site is urgent and promotional ("24 Month Race for Survival").
- The app today is **entirely stock SwiftUI**: no accent color, no custom fonts, an **empty AppIcon set**, `UILaunchScreen: {}`, and system colors (`.green`, `.orange`, `.red`, `.gray`) hard-coded in a few views.

**Now verified by Step 0:** colors, font family and card radius (see above). **Still not verified:** the official logo artwork beyond the 768 px PNG, any official brand guide, and permission to use the mark.

## Principles

1. **Brand the frame, keep the instrument plain.** This is a clinical-operations app used while scanning vials and photographing patients. Brand color, logo and type go on chrome: login, tab bar, navigation bar, primary buttons, empty states, app icon, launch screen. The data screens (scan results, lists, forms) stay calm and legible.
2. **Do not carry the website's tone into the UI.** The site's urgent marketing voice is wrong for scan outcomes and patient intake. In-app copy stays plain, short and precise. The tagline or any marketing line, if used at all, goes only on login/about.
3. **Status meaning never depends on brand color.** Success, warning and error keep dedicated semantic colors (green/amber/red family), always paired with an icon and text, regardless of what the brand palette is. A brand blue or gold must never be the only signal for "received" or "rejected".
4. **Stay native.** Keep SwiftUI `Form`, `List`, `TabView`, `NavigationStack`, Dynamic Type, Dark Mode, and 44 pt touch targets. Customize through tokens and styles, not by replacing system controls.
5. **One source of truth for tokens**: `docs/brand-tokens.json`, produced by Step 0. Asset catalog colors and `Theme.swift` derive from it. No hex literals anywhere else in Swift.

## Step 0 — Extract the real brand from g70.world (do this before any UI change)

Tools live in `scripts/brand/` (own `package.json`; `node_modules/` is git-ignored). Run from the repo root. It needs network access and writes only into `docs/brand/`.

```sh
(cd scripts/brand && npm i && npx playwright install chromium)
node scripts/brand/extract-brand.mjs      # -> docs/brand/extracted.json, home-*.png, logo-original.png
python3 scripts/brand/contrast.py         # -> docs/brand/contrast.md; exits 1 if any text/UI pair fails
```

`extract-brand.mjs` tallies the computed background and text colors, fonts and radii, button styles, `:root` CSS variables, heading styles, font links and the logo URL. It falls back from `networkidle` to `load` because the video hero keeps the network busy.

Then, **before changing any code**:
1. Open `docs/brand/home-top.png` and `home-full.png` and `logo-original.png`. Confirm what the extraction found against what you can see.
2. Write `docs/brand-tokens.json` with the **decisions**: primary, secondary/accent, background and surface values for light and dark, text colors, and the font family names with their licenses. Mark each value with where it came from (`extracted` or `chosen`). Where the site has no dark mode, **choose** a dark pair and mark it `chosen`.
3. **Contrast-check every text/background pair** the app will use (WCAG AA: 4.5:1 body, 3:1 large text and UI components). Record failures. A brand color that fails on white becomes a non-text accent only, and a darker/lighter variant is used for text and buttons.
4. **Stop and report** if the logo is low-resolution (a PNG smaller than about 1024 px on its longest side), a font is not freely licensed, or the palette fails contrast across the board. Ask for the vector logo (SVG/PDF) and the official brand guide rather than upscaling or substituting.

Do not hand-copy colors from a screenshot by eye.

## Token system (SwiftUI)

### Asset catalog color sets (`LifeChain/Assets.xcassets/Brand/`)
Named colors with **Any/Dark** appearances, filled from `brand-tokens.json`:

| Name | Use |
|---|---|
| `AccentColor` | App-wide `.tint` (buttons, links, selected tab). Must meet 3:1 against `Surface` |
| `BrandPrimary` | Logo-adjacent chrome, header bands, primary button fill |
| `BrandSecondary` | Secondary highlights only (never body text) — the gold |
| `BrandMark` | Logo field color `#7A9CC0`; decorative fills only |
| `Surface` / `SurfaceElevated` | Screen and card backgrounds (keep system grouped backgrounds on `Form`/`List` unless the brand requires otherwise) |
| `LaunchBackground` | Launch screen / app-icon field |
| `TextPrimary` / `TextSecondary` | Only if the brand differs from system label colors. Prefer `.primary` / `.secondary` (not generated: the brand uses near-black/white, so system labels are used) |
| `StatusSuccess` / `StatusWarning` / `StatusDanger` / `StatusNeutral` | Semantic status colors. **Independent of brand.** Replace today's hard-coded `.green/.orange/.red/.gray` |
| `OnBrand` | Text/icons placed on `BrandPrimary` |

Generate the `.colorset/Contents.json` files from `brand-tokens.json` with a small script (`scripts/brand/make-colorsets.py`) so a palette change is one edit and one run, then `xcodegen generate`.

### `LifeChain/Shared/Theme.swift` (new)
```swift
import SwiftUI

enum Theme {
    // Spacing: 4 pt grid
    enum Space { static let xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 12, l: CGFloat = 16, xl: CGFloat = 24, xxl: CGFloat = 32 }
    // Radius: from brand-tokens.json (card 12 extracted, control 4 extracted)
    enum Radius { static let card: CGFloat = 12, control: CGFloat = 4 }

    enum Palette {
        static let primary = Color("BrandPrimary")
        static let secondary = Color("BrandSecondary")
        static let onBrand = Color("OnBrand")
        static let success = Color("StatusSuccess")
        static let warning = Color("StatusWarning")
        static let danger  = Color("StatusDanger")
        static let neutral = Color("StatusNeutral")
    }

    // Fonts: Jost (OFL) for headings/lockup; always scale with Dynamic Type.
    enum Typeface {
        static func heading(_ style: Font.TextStyle = .title2) -> Font {
            // .custom("Jost", size: <pt>, relativeTo: style) — fall back to system until bundled
            .system(style, design: .default).weight(.semibold)
        }
        static func body(_ style: Font.TextStyle = .body) -> Font { .system(style) }
        // Tag UIDs, vial ids and timestamps stay SF Mono — they are data, not brand.
        static func data(_ style: Font.TextStyle = .caption) -> Font { .system(style).monospaced() }
    }
}
```
If a custom font is adopted: add the font files, list them under `UIAppFonts` in `project.yml` (`info.properties`), run `xcodegen generate`, and verify with `UIFont.familyNames` in a debug build. Keep SF for any text the brand font cannot render (numbers, diacritics).

### Reusable styles (`LifeChain/Shared/BrandStyles.swift`, new)
- `BrandPrimaryButtonStyle`: full-width, 50 pt min height (matches the current `ScanButton`), `Theme.Palette.primary` fill, `OnBrand` text, pressed/disabled states, `Theme.Radius.control`.
- `BrandSecondaryButtonStyle`: outlined.
- `BrandCard` view modifier: `SurfaceElevated` background, `Theme.Radius.card`, 1 pt hairline border or a subtle shadow (choose one, match the site's cards).
- `StatusPill`: icon + text + semantic color, used for box status. Never color alone.

## Where each change lands in the current code

| File | Today | Change |
|---|---|---|
| `LifeChainApp.swift` (`RootView`) | stock `TabView` | Apply `.tint(Color("AccentColor"))` at the root. Configure `UITabBarAppearance` and `UINavigationBarAppearance` once in `LifeChainApp.init` (background, selected/unselected item colors, title font). Keep SF Symbols tab icons |
| `Features/Auth/LoginView.swift` | plain `Form` titled "LifeChain" | Add a branded header above the form: logo, product name "LifeChain", and a small "G70" lockup. Keep the `Form` and fields. Sign-in button uses `BrandPrimaryButtonStyle`. Keep the mock-server footer and `nurse@demo.test` helper text |
| `Shared/ScanResultCard.swift` | `.green` / `.red`, 12 pt radius | Use `StatusSuccess` / `StatusDanger` and `Theme.Radius.card`. Keep the icon + title + detail layout. `ScanButton` uses `BrandPrimaryButtonStyle` with the existing `wave.3.right` icon and progress state |
| `Features/Shipments/ShipmentsView.swift` (~line 132) | `.gray` ordered, `.orange` inTransit, `.green` received | Map to `StatusNeutral` / `StatusWarning` / `StatusSuccess`, rendered as `StatusPill` |
| `Features/Activity/ActivityView.swift` | `.red` rejected, `.accentColor` otherwise | `StatusDanger` / `AccentColor` |
| `Features/Inventory`, `Administration`, `Settings` lists | system | Inherit tint and nav appearance only. No bespoke restyle |
| `Shared/MockBadge.swift` | orange capsule | **Keep orange.** It marks an environment, not brand. Use `StatusWarning` |
| Camera screens (`Verification/*`) | black chrome, white text | **No brand styling.** Only the buttons pick up the shared styles. Face-found indicators keep `StatusSuccess` / `StatusWarning` |
| `Assets.xcassets/AppIcon.appiconset` | empty | Real 1024x1024 icon (see below) |
| `project.yml` | `UILaunchScreen: {}` | Launch screen with `UIColorName` (brand background) and `UIImageName` (logo mark) |

## Logo, app icon, launch screen

- Use the **official logo from g70.world** (the "G70 TSE Prime" mark), not a redraw. Ask for the vector (SVG/PDF) and a one-color/white version for use on dark or brand-colored backgrounds. Add as an asset-catalog image set (prefer vector, "Preserve Vector Data").
- **App icon:** 1024x1024 PNG, **no transparency, no rounded corners** (iOS applies the mask), mark centered inside the safe area on a solid brand background. Provide a dark and tinted variant if the project's Xcode version supports them. Generate from the supplied logo; do not upscale a small PNG. (The site PNG is 768×696 — too small.)
- **Logo rules:** keep clear space of at least the height of the logo's main letter on all sides, minimum on-screen height of 24 pt, no recoloring, stretching, rotating or effects, and only use the supplied one-color variant on dark backgrounds.
- **Name:** the display name stays `LifeChain` (`CFBundleDisplayName`). On login show "LifeChain" with a small "by G70" lockup. **Open question** on the exact master-brand wording ("G70", "G70 World", or "G70 TSE Prime").
- The site's **trademark claims** (footer) mean the logo should be used only as supplied and only with the coalition's permission. Confirm this for the TestFlight build.

## Imagery and motion

- The site's stock photography and video hero are **not used** in the app. They add weight, offline cost and no clinical value. If a login hero image is wanted, use one static, brand-supplied image, loaded from the asset catalog.
- No custom animation beyond system transitions. Respect Reduce Motion.

## Accessibility and Dark Mode (required, not polish)

- Every text/background pair passes WCAG AA, in **both** appearances (Step 0 records the ratios).
- All text uses Dynamic Type styles. Test at the largest accessibility size on the login and scan-result screens.
- Status always has an icon and words, not just color. Test with Increase Contrast and a color-blindness filter.
- Keep every existing `accessibilityIdentifier` and label: `LifeChainUITests` drives the Administer and Shipments flows through them.

## Implementation order (one small commit each; do not restyle everything at once)

1. ~~Step 0: extraction, `docs/brand/`, `docs/brand-tokens.json`, contrast report. **Stop and show the result.**~~ Done.
2. ~~Asset-catalog colors and `Theme.swift`; set `AccentColor`.~~ Done.
3. ~~Logo asset~~, app icon (pending vector logo), ~~launch screen~~. Run `xcodegen generate` after editing `project.yml`.
4. ~~`BrandStyles.swift`; adopt in `ScanButton` and `ScanResultCard`.~~ Done.
5. ~~`LoginView` header.~~ Done.
6. ~~Tab bar and navigation bar appearance.~~ Done.
7. ~~Done.~~ Replace remaining hard-coded `.green/.orange/.red/.gray` with status tokens (`grep -rn "\.green\|\.orange\|\.red\|\.gray" LifeChain` should show only the camera and `MockBadge` exceptions). Also covers the error/warning labels in `LoginView`, `NewPatientView`, `PatientAdministerView`, `AdministrationView`, `InventoryView` and `ShipmentsView:27`.
8. Screenshots of each tab and the scan states in light, dark and largest text size, saved to `docs/brand/screens/`.

After each step: `xcodegen generate` (if files were added), build, run `LifeChainTests` and `LifeChainUITests` (command in `README.md`). Do not change API, models, NFC or camera code in this work.

## Acceptance checklist

- [x] `docs/brand-tokens.json` exists, every value tagged `extracted` or `chosen`, contrast report attached
- [x] No hex literals in Swift; no remaining stock green/orange/red/gray outside the documented exceptions
- [ ] Light and dark both pass AA; largest Dynamic Type does not clip the login or result card
- [ ] Real app icon, no transparency; launch screen shows brand background and logo
- [ ] Logo used unaltered, from the supplied files
- [x] Unit and UI tests pass unchanged (78 unit, 2 UI on iPhone 17 Pro, 2026-11-28)
- [ ] Screens captured in `docs/brand/screens/`

## Out of scope

Rebranding the G70 **map web app** (`~/repos/g70`, currently a dark neon "tactical" theme with a boot-sequence login). The same `brand-tokens.json` could later feed it as CSS variables, but that is a separate change. Also out of scope: a full custom design system, illustration, marketing copy, localization, iPad layouts.

## Open questions

1. **Brand assets.** Is there an official G70 brand guide? Can you supply the vector logo (and a white/one-color version)? The site PNG is only 768×696. Font is answered: Jost (OFL).
2. **Master brand wording** for the app's lockup: "G70", "G70 World", or "G70 TSE Prime"? Is "Golden Bridge for 70 Countries" allowed as an in-app tagline, or login only, or not at all?
3. **Permission.** Is use of the logo in this app (TestFlight and demos) approved by the coalition?
4. **Dark mode.** The site's CSS defines a slate theme (`#415465`/`#384858`); the app uses darkened versions of it for dark mode (`chosen`). Confirm, or supply an official dark palette.
5. **Map app.** Should the G70 map web app be brought onto the same tokens next, or stay on its own look for now?

## Depends on

`README.md`, `lifechain-poc.md` (app structure and tests), `project.yml` (launch screen, fonts), `docs/brand-tokens.json`.
