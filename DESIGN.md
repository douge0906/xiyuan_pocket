---
version: 1.0
name: 掌上锡院 Multi-Style Design System (Classic + Native + Stompbox Gig + Even Keel)
description: "Unified multi-style Flutter design token architecture for 掌上锡院, supporting live runtime switching across Classic (default), Native (iOS 26 / glisse GPU Liquid Glass), Stompbox Gig (Brutalist Gig Poster), and Even Keel (Tie-Dye Patchwork) while preserving 100% of existing campus features."
styles:
  - classic
  - native
  - stompbox-gig
  - even-keel
---

## Project overrides

- **Multi-style live switching**: Users can switch freely in **设置 → 外观与个性化 → 界面设计风格** between `默认经典 (Classic)`, `Native 原生 (iOS 26 液态玻璃)`, `Stompbox Gig (报刊海报 / 效果器)`, and `Even Keel (扎染拼接)`. Default stays `classic` so existing users and regression tests keep exact factory behavior until they pick a new style.
- **Full product preservation**: All 5 customizable tabs (首页 / 消息 / 课表 / 服务 / 我的), Riverpod/local storage state, desktop widgets, school CAS/WebVPN/Chaoxing/cPrint integrations, dialogs, and accessibility preferences remain intact.
- **CJK typography adaptation**: Chinese text uses the system CJK font (`PingFang SC` / system sans fallback) with clear weight & size contrast and `tabular-nums` (`FontFeature.tabularFigures()`) on live numbers, times, and balances, while Latin/numeral roles express each style's display voice.
- **Dark mode resilience**: All four styles ship dedicated Light and Dark palettes in `DesignTokens.of(style, isDark: ...)`, keeping legible contrast ratios across cards, badges, course blocks, and floating docks.
- **GPU & scroll performance hygiene**:
  - `Native` runs a single-pass Impeller GLSL fragment shader (`shaders/liquid_glass.frag`) via a custom `RenderProxyBox` pushing `BackdropFilterLayer` with frame-accurate global `u_rect` and automatic `dFdy(fragPx.y)` OpenGLES/Vulkan orientation detection; dense grids (`CourseCardWidget`) use a zero-offscreen-pass `LiquidGlassOpticalSheen` painter for locked 60–120fps scrolling, and Skia / `flutter test` gracefully fall back to `ImageFilter.blur` + specular rim painting.
  - `Even Keel` paints vector Tie-Dye Patchwork backdrops, shibori blooms, and hand-stitched seams inside `RepaintBoundary` layers for crisp, fast rendering across all screens.

## Four Design Styles Overview

1. **Classic（默认经典）**
   - Original 掌上锡院 minimalist style: crisp white / dark-surface canvas, subtle 1px hairline stroke + soft dual-layer shadows, user-customizable primary color, background color, and corner radius scaling, docked bottom bar.
2. **Native 原生（iOS 26 Liquid Glass · inspired by [0kzh/glisse](https://github.com/0kzh/glisse) & [docs/design/styles/native.md](docs/design/styles/native.md)）**
   - Glacial sky-aurora canvas (`#EEF3FA` light / `#080C15` dark) with layered sky-blue, periwinkle, and warm sunlit apricot atmospheric blooms so glass edges visibly refract color across the viewport.
   - Real-time GPU Liquid Glass (`shaders/liquid_glass.frag` + `lib/widgets/liquid_glass.dart`): circular-bevel refraction `bend * (1 - sqrt((2 - x) * x))`, 5-tap chromatic dispersion along the bevel normal, dual-ring optical frost, luminance-preserving saturation lift (`1.65x–1.98x`), directional dual-angle specular rim highlights, and interactive spring press + pointer spotlight (`LiquidGlassInteractive`).
   - Floating iOS 26 Liquid Glass Tab Bar (`lib/widgets/liquid_glass_tab_bar.dart`) with `extendBody: true`: content scrolls behind the dock and refracts through it; pressing or dragging lifts a crystal-clear magnifying optical lens (`LiquidGlassVariant.lens`) out of the bar with spring physics.
3. **Stompbox Gig（报刊海报 / 效果器 · [docs/design/styles/stompbox-gig.md](docs/design/styles/stompbox-gig.md)）**
   - Cream newsprint canvas `#F4F0E4` (dark inverted `#111111`), flat surfaces, thick `#111111` `2.5pt` borders (`2.0pt` on small tags), solid hard-offset black shadows (`4pt` cards / `6pt` hero posters, zero blur, zero gradients).
   - Locked `0px` square corners on boxes, lists, posters, stickers, and tabs (`10px` on pedal cards only; ignores radius slider).
   - Flat poster palette: Cobalt `#2743E8`, Tomato `#FF5A36`, Yellow `#FFD21F`, Pink `#FF8FC7`, Green `#16C27A`, Steel `#D9D9D9`, tilted `StompboxSticker` badges, and a brutalist bottom slab dock (expanded black/yellow active block + outlined white squares).
4. **Even Keel（扎染拼接 · Tie-Dye Patchwork · evolved from [docs/design/styles/even-keel.md](docs/design/styles/even-keel.md)）**
   - Bold full-app Tie-Dye Patchwork visual engine (`lib/widgets/tie_dye_patchwork.dart`) balancing **soft pastel fabric washes** (`#FFE1F0`, `#D8F3FF`, `#FFF1C7`, `#EAE2FF`, `#D6FAED`, `#FFE5D3`) with **vibrant high-contrast pigments** (Electric Indigo `#5B3DFF`, Magenta `#FF2E88`, Cerulean `#00B8FF`, Tangerine `#FF7324`, Mint `#0EDB94`, Marigold `#FFBE1A`).
   - Full-viewport quilted tie-dye backdrop with diagonal fabric patches, concentric Shibori watercolor blooms, and dashed artisanal stitch seams across all 6 main pages.
   - Multi-block deep-indigo × magenta × cerulean × mint spliced Hero card on Home with white stitched seams + `EvenKeelTiltBeam`; varied colorway corner-spliced `TieDyePatchworkCard`s across Balance, Service, Messages, User, and Settings; alternating pastel & bold-contrast `TieDyeCourseTile` blocks in Course Table; and a color-shifting `TieDyePatchworkDock` floating bottom bar.

## Centralized Token & Chrome Files

- `shaders/liquid_glass.frag` — Impeller GPU fragment shader implementing iOS 26 / `0kzh/glisse` circular-bevel refraction, dispersion, frost, saturation boost, and specular rim lighting.
- `lib/theme/design_tokens.dart` — `AppDesignStyle` enum + immutable `DesignTokens` (light/dark palettes, radii, borders, shadows, typography weights, nav chrome).
- `lib/theme/app_theme.dart` — Reactive `AppTheme.styleNotifier`, `ThemeData` builders, and `AppThemeContext` (`context.tokens`, `context.designStyle`).
- `lib/widgets/liquid_glass.dart` — `LiquidGlassShader`, `LiquidGlassSurface`, `LiquidGlassInteractive`, and `LiquidGlassOpticalSheen`.
- `lib/widgets/liquid_glass_tab_bar.dart` — Floating iOS 26 Liquid Glass TabBar with spring-driven lifted refractive lens.
- `lib/widgets/tie_dye_patchwork.dart` — `TieDyePalette`, `TieDyeBackdropPainter`, `TieDyePatchworkCard`, `TieDyeCourseTile`, and `TieDyePatchworkDock`.
- `lib/widgets/style_chrome.dart` — `StyleAtmosphereBackdrop`, `StompboxSticker`, `EvenKeelTiltBeam`, `StyledAmountText`, and `DesignStyleMiniPreview`.
- `lib/widgets/app_card.dart` — Unified card shell adapting automatically across all 4 design styles.
