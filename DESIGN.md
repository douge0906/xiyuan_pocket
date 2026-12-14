---
version: 2.0
name: 掌上锡院 Multi-Style Design System (7 Switchable Styles + Edge Magnetic Quick-Access Island)
description: "Unified multi-style Flutter design token architecture for 掌上锡院, supporting live runtime switching across Classic (default), Native (iOS 26 / glisse GPU Liquid Glass), Stompbox Gig (Brutalist Gig Poster), Even Keel (Tie-Dye Patchwork), Bisque Drip (Ceramic Glaze Pour), Stub Club (Paper Ticket Collage), and Lilac Bento (Neo-Brutalist Bento Tiles), paired with a 60fps Edge Magnetic Quick-Access Island navigation bar."
styles:
  - classic
  - native
  - stompbox-gig
  - even-keel
  - bisque-drip
  - stub-club
  - lilac-bento
navigation:
  default: edge-magnetic-quick-island
  fallback: style-bottom-dock
---

## Project overrides

- **7-style live switching**: Users can switch freely in **设置 → 外观与个性化 → 界面设计风格** between `默认经典 (Classic)`, `Native 原生 (iOS 26 液态玻璃)`, `Stompbox Gig (报刊海报 / 效果器)`, `Even Keel (扎染拼接)`, `Bisque Drip (粗陶釉滴)`, `Stub Club (纸拼票根)`, and `Lilac Bento (丁香便当)`. Default stays `classic` so existing users and regression tests keep exact factory behavior until they pick a new style.
- **Edge Magnetic Quick-Access Island Navigation**: Default top-level navigation uses the 60fps **侧边磁吸快捷灵动条** (`lib/widgets/edge_magnetic_nav_island.dart`), ported from `edge-magnetic-quick-island.tsx` with exact 240Hz sub-stepped spring physics (`isl: k=290 c=17`, `mag: k=320 c=26`, `sheet: k=170 c=22`, `btn: k=260 c=21`, `selGlow: k=300 c=30`), concave-convex screen-edge fillets (`rc=min(depth*0.4, 26)`, `rv=min(depth*0.6, 40)`), Gaussian magnetic bulge toward the finger (`σ=50pt`), neighbor repulsion (`σ=80pt`), focus magnification (`σ=36pt`), haptic feedback, Reduce Motion support, and style-aware theming across all 7 styles. Users can toggle between **侧边磁吸灵动条** and **底部导航栏** anytime in **设置 → 外观与个性化 → 底部导航**.
- **Full product preservation**: All 5 customizable tabs (首页 / 消息 / 课表 / 服务 / 我的), custom tab order & visibility (`NavPrefs`), Riverpod/local storage state, desktop widgets, school CAS/WebVPN/Chaoxing/cPrint integrations, dialogs, and accessibility preferences remain intact.
- **CJK typography & dark mode resilience**: Chinese text uses the system CJK font with `tabular-nums` (`FontFeature.tabularFigures()`) on live numbers, times, and balances. Every style ships dedicated Light and Dark token palettes in `DesignTokens.of(style, isDark: ...)`.

## Seven Design Styles Overview

1. **Classic（默认经典）** — Original 掌上锡院 minimalist style with user-customizable primary/background colors and corner radius scaling.
2. **Native 原生（液态铬金属胶囊相位仪 · Liquid Chrome Phase Pill · `shaders/liquid_chrome.frag`）** — Real-time Impeller GLSL liquid-chrome shader preserving the 5s seamless reflection harmonics (`pearl #E6E2DE`, `cream #CCC4BE`, `peach #E0967A`, `steel #8599B8`, `slate #4D596E`, obsidian `void #030406`), Fresnel bright hairline rim, frosted micro-grain, horizontal drag phase-scrubbing with `exp(-dt * 2.6)` inertia, press dimple, and tap ripples.
3. **Ink Drop Circular Theme Flip（墨滴破屏切换 · `lib/widgets/ink_drop_theme_flip.dart`）** — Every UI style, Light/Dark mode, primary color, and background switch pours from the exact finger tap coordinate (`POUR_DUR = 1.02s`, 140-point 4-harmonic wobbling ink frontier, 11 crown droplets + 11 satellite droplets with gravity arc, metaball `blur σ=5` + steep alpha threshold `SL=20`, and soft contact shadow).
3. **Stompbox Gig（报刊海报 · [docs/design/styles/stompbox-gig.md](docs/design/styles/stompbox-gig.md)）** — Cream newsprint `#F4F0E4`, locked `0px` square boxes, `2.5pt` `#111111` ink borders, hard zero-blur offset shadows, cobalt/tomato/yellow/green flat poster palette, tilted stickers.
4. **Even Keel（扎染拼接 · [docs/design/styles/even-keel.md](docs/design/styles/even-keel.md)）** — Full-viewport quilted Tie-Dye Patchwork canvas, shibori blooms, stitched seams, multi-block spliced cards, dual-tone course tiles.
5. **Bisque Drip（粗陶釉滴 · [docs/design/styles/bisque-drip.md](docs/design/styles/bisque-drip.md)）** — Speckled unglazed bisque-clay canvas `#E7DCCB` (dark `#1F1915`), raw slip tiles `#F4EDE1` (`24pt` radius, `0.75pt` `#C9B9A2` hairline, `#5B4632 16% / r12 / y7` warm shadow), top-edge concave-fillet ceramic glaze pours (`Cobalt`, `Tenmoku`, `Celadon`, `Persimmon`, `Plum`, `Honey`, `Matcha`) with specular gloss streaks, debossed clay circular stamps with white lower lip, and espresso ink `#2A211B` primary capsules.
6. **Stub Club（纸拼票根 · [docs/design/styles/stub-club.md](docs/design/styles/stub-club.md)）** — Warm newsprint `#F3ECDD` (dark `#1A1714`), `1.5pt` `#1D1A16` ink outlines, strictly **zero shadows / zero gradients**, signature notched ticket-stub cards (`14pt` corners, `9pt` semicircular punches, dashed tear line, right-side `ADMIT` numeral & barcode), tomato `#E4472B` / mustard `#F2B632` / cobalt `#2947C8` / moss `#2F6B4F` / pink `#F4A9B8` flat fills, dotted section leaders, and solid ink floating slab dock with mustard active capsule.
7. **Lilac Bento（丁香便当 · [docs/design/styles/lilac-bento.md](docs/design/styles/lilac-bento.md)）** — Pale lilac canvas `#EEE8FF` (dark `#141022`), chunky `26pt` / `22pt` flat bento bricks in Tomato `#FF5A3C`, Lime `#D7F25A`, Lilac `#B79CFF`, Sky `#8FD3FF`, Cream `#FFFDF8`, uniform `2.5pt` `#161320` ink borders and hard zero-blur `(4, 5)` ink shadows, press-into-shadow tactile depress, `2pt` ink-outlined capsule pills, and floating solid-ink tab capsule with `46pt` lime disc.

## Centralized Token & Chrome Files

- `lib/theme/design_tokens.dart` — `AppDesignStyle` (7 styles), `DesignNavStyle`, immutable `DesignTokens` (14 light/dark tables).
- `lib/theme/app_theme.dart` — Reactive `AppTheme.styleNotifier`, `ThemeData` builders, and `AppThemeContext`.
- `lib/widgets/edge_magnetic_nav_island.dart` — 60fps Edge Magnetic Quick-Access Island navigation widget with exact 240Hz spring & magnetic bulge physics.
- `lib/widgets/bisque_drip_chrome.dart` — Speckled clay backdrop, concave-fillet ceramic glaze pour painter, debossed stamps, and Bisque Drip dock.
- `lib/widgets/stub_club_chrome.dart` — Notched ticket-stub cards with dashed tear line & barcode, dashed stamps, dotted section rules, and Stub Club ink dock.
- `lib/widgets/lilac_bento_chrome.dart` — Tactile `(4, 5)` hard-shadow bento bricks, ink-outlined pills, progress rings, and Lilac Bento ink capsule dock.
- `lib/widgets/liquid_glass.dart`, `lib/widgets/liquid_glass_tab_bar.dart`, `lib/widgets/tie_dye_patchwork.dart`, `lib/widgets/style_chrome.dart`, `lib/widgets/app_card.dart`.
