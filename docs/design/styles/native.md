---
version: alpha
name: Native
description: "The phone's own design language, current generation: a warm-white canvas with a breath of sky at the top, content grouped on floating frosted-glass panels with large continuous corners, the system font, very large medium-weight figures with small grey units, and exactly one soft amber tint. Navigation floats as glass capsules and circles. Calm, bright, trustworthy."
colors:
  light:
    canvas: "#F6F6F4"
    well: "#ECECE9"
    hairline: "#DCDCD8"
    ink: "#111113"
    ink-2: "#6E6E73"
    ink-3: "#B4B4B9"
    tint: "#B4791F"
    glow: "#F2C97A"
    mist: "#DCE5EB"
    glass: "rgba(255,255,255,0.72)"
    glass-clear: "rgba(255,255,255,0.50)"
    rim: "#FFFFFF"
  dark:
    canvas: "#0B0B0D"
    well: "#2A2A2E"
    hairline: "#303034"
    ink: "#F5F5F7"
    ink-2: "#98989F"
    ink-3: "#4A4A50"
    tint: "#E9B45C"
    glow: "#F3CB84"
    mist: "#141A20"
    glass: "rgba(44,44,48,0.60)"
    glass-clear: "rgba(44,44,48,0.40)"
    rim: "rgba(255,255,255,0.18)"
rounded:
  ribbon: 8px
  tile: 24px
  panel: 26px
  hero-panel: 28px
  full: 9999px
spacing:
  page-hero: 20px
  page-list: 16px
  panel-gap: 14px
  panel-pad: 18px
  row: 54px
  row-two-line: 66px
---

# Design System: Native (iOS)

## 1. Visual Theme & Atmosphere

Native is the look of an app that could have shipped with the phone — the current generation of that look, where chrome is glass and content sits on air. The canvas is a warm white (`#F6F6F4`), never a flat grey sheet: the top third of every screen carries a breath of sky, a cool mist (`#DCE5EB`) that fades into the canvas, plus one soft warm glow (`#F2C97A` at low alpha) near the top-right corner. Everything on top of that is grouped into **floating glass panels**: frosted, almost-white, 24–28pt continuous corners, a half-point white rim lit from above, a very soft wide shadow. There are no outlined cards, no coloured cards, no grey grouped-table sheets.

Type is the system font and nothing else. The loudest thing on any screen is a **figure**: one number set very large in *medium* weight, near-black, with its unit at about 40% size in grey on the same baseline — `6h 37m`, `25 days`. Under it sits one 20pt semibold sentence that says what the number means, then one grey 15pt line of context.

Colour is rationed. One soft amber (`#B4791F`) is the tint: the selected tab, the icon of the one row that is "now / next", the travelled part of a chart line, the current-point dot. Its lighter sibling (`#F2C97A`) is used only as light — glows behind the current point, the fill under a curve, and the fill of the single primary capsule button, which carries *ink* text, not white. Everything else is ink and two greys.

Navigation chrome floats: toolbar actions are 44pt glass circles, a context switcher is a glass capsule, the tab bar is a glass capsule hovering above the bottom edge. Nothing is docked edge to edge with a hard line.

**Key Characteristics:**
- Warm-white canvas `#F6F6F4` with a cool mist + one warm glow fading out over the top of the screen — never flat, never a photo
- Content on frosted glass panels: radius 28 / 26 / 24, 0.5pt white top-lit rim, one soft wide shadow
- One tint, soft amber `#B4791F`, in 2–4 small places per screen; its light sibling `#F2C97A` only as glow, area fill and the one primary button
- Figures 96 / 64 / 36pt in medium weight with a grey unit at ~40% size; system font only (PingFang SC for Chinese)
- Rows inside panels (54 / 66pt, bare 18pt icons, hairlines inset 60pt); at most one "current" row in amber
- Charts: solid amber for what has happened, grey dots for what is to come, a white-ringed amber dot with a glow for *now*
- Floating glass chrome: 44pt circles, capsule pills, a capsule tab bar with a grey selection pill

### Hard rules vs. reference habits

Two kinds of statement appear in this document. **Hard rules** define the style (canvas, ink, how much amber, the font, the radius family, the glass treatment); break one and the result is a different style. **Reference habits** describe what the reference screens happened to do (a hero screen with no large title, three tabs, one button). Follow those by default, but they are not prohibitions: when the product needs something the reference did not show, build it from the components below. Section 4 says how for each.

## 2. Color Palette & Roles

### Tint (hard rule: one hue, small doses)
- **Amber** (`#B4791F` light / `#E9B45C` dark): selected tab icon + label, the current row's icon and sub-line, the travelled segment of a chart line, the now marker, a small glyph in a context pill. Never body text, never a figure, never a panel fill.
- **Glow** (`#F2C97A` light / `#F3CB84` dark): the same hue, lighter. Only as light: radial glows (alpha 0.34–0.8 → 0), area fill under a curve (0.42 → 0.04), highlighted band in a ribbon, and the fill of the primary capsule button. Label on glow is ink `#111113` in both appearances.
- Budget per screen: 2–4 amber marks plus at most one glow-filled button. A chart's amber line and its now marker count as one mark; the selected tab counts as one. If a screen needs more emphasis, use weight and size, not more amber.

### Canvas & Surfaces (Light)
- **Canvas** (`#F6F6F4`): the page. Warm white, not `#FFFFFF`, not the cool grey `#F2F2F7`.
- **Glass** (`rgba(255,255,255,0.72)` over a 20–30pt background blur): every panel, tile, toolbar circle, tab bar. Reads as `#FBFBFA` over the canvas.
- **Clear glass** (`rgba(255,255,255,0.50)` + blur): the panel that overlaps scenery on a hero screen, so the sky shows through its top edge.
- **Well** (`#ECECE9`): recessed fills — segmented-control track, the selected-tab pill, progress tracks, resting bars, chips.
- **Hairline** (`#DCDCD8`): 0.5pt row separators, 1pt chart baselines.
- **Rim** (`#FFFFFF`): 0.5pt panel edge, vertical gradient from 95% alpha at the top to 25% at the bottom.

### Canvas & Surfaces (Dark)
- **Canvas** `#0B0B0D` · **Glass** `rgba(44,44,48,0.60)` · **Well** `#2A2A2E` · **Hairline** `#303034` · **Rim** white at 18% → 4%.
- Mist becomes `#141A20`; the glow stays amber at roughly half the alpha.

### Text
- **Ink** (`#111113` / `#F5F5F7`): figures, titles, row titles, the current row's value, toolbar glyphs, unselected tab icons.
- **Ink 2** (`#6E6E73` / `#98989F`): eyebrows, units, sub-lines, trailing values, row icons, captions, axis labels.
- **Ink 3** (`#B4B4B9` / `#4A4A50`): chevrons, icons of past rows, dotted "future" strokes, minor ticks.

### Atmosphere (only behind glass)
- **Mist** (`#DCE5EB`): cool top gradient. **Haze** (`#F7EAD7`) and **Dusk** (`#F4E2C8`): warm variants for a screen whose subject is warm/evening/celebratory. Low saturation always; these never fill a component.

### Semantic
- Prefer words and weight. Where colour is unavoidable: error `#C2452D`, success `#3F7D58`, as 15pt text or an 18pt glyph only. Money and deltas stay ink with a `+` / `−` sign, not red/green.

## 3. Typography Rules

### Font Family
- **Everything**: the system font — SF Pro (`-apple-system, system-ui`). No rounded, mono, serif or expanded variants.
- **Chinese**: PingFang SC (SF Pro has no Chinese glyphs). Semibold where the table says 600/700, Regular for 400, Medium for 500. Stack: `-apple-system, "SF Pro Text", "PingFang SC", system-ui, sans-serif`.
- **Numerals**: tabular (`tabular-nums` / monospaced digits) for every value in a row, stamp or chart label. Figures at 36pt and up use proportional digits.

### Hierarchy

| Role | Size | Weight | Tracking | Colour |
|------|------|--------|----------|--------|
| Hero figure (one per hero screen) | 96pt | 500 | -2.4pt | Ink |
| Hero unit (same baseline) | 38pt | 500 | 0 | Ink 2 |
| Panel figure (unit 26pt) | 64pt | 500 | -1.6pt | Ink |
| Tile figure (unit 17pt) | 36pt | 500 | -0.9pt | Ink |
| Large title | 34pt | 700 | 0 | Ink |
| Key word (one-word answer in a panel) | 26pt | 600 | -0.4pt | Ink |
| Statement (sentence under a hero figure) | 20pt | 600 | 0 | Ink |
| Row title / Body (600 on the current row) | 17pt | 400 | 0 | Ink |
| Row value, tabular | 17pt | 400 | 0 | Ink 2 |
| Eyebrow above a hero figure | 17pt | 600 | 0 | Ink 2 |
| Label (panel / tile eyebrow, section label) | 15pt | 600 | 0 | Ink 2 |
| Panel title | 15–17pt | 600 | 0 | Ink |
| Sub-line / Note | 15pt | 400 | 0 | Ink 2 |
| Stamp label / value | 13pt / 17pt | 400 / 600 | 0 | Ink 2 / Ink |
| Chart callout / caption | 13pt / 12pt | 600 / 400 | 0 | Ink / Ink 2 |
| Axis (current period 700 Ink) | 12pt | 400 | 0 | Ink 2 |
| Tab label | 10pt | 600 | 0 | Ink / Amber |

### Principles
- **Figures are medium, not bold.** 500 at 96pt is what makes this read as the system rather than as a dashboard. Do not use 700+ for figures and do not use light/thin.
- **Split number and unit.** `6h 37m`, `25 days`, `¥ 2,480`: digits large in ink; unit or currency mark at 40–47% size in Ink 2 on the baseline. A 96pt figure fits about 6 glyphs at 393pt width; for longer values step down to 80 or 72pt rather than letting it wrap, keeping the ratios (unit 40%, tracking -2.5% of the size). Chinese units (`天`, `元`, `小时`) are PingFang SC Medium at unit size.
- **Grey semibold labels, ink regular content.** Emphasis in a list is weight (400 → 600), never a size change.
- **Sentence case** everywhere; no all-caps or letter-spaced labels.
- Negative tracking applies to digits and Latin only; Chinese stays at 0.

## 4. Component Stylings

### Glass Panel (the container for everything)
- Fill: system glass material; where no material exists, `rgba(255,255,255,0.72)` with `backdrop-filter: blur(24px)`; with no blur at all, `rgba(255,255,255,0.78)`.
- Rim: 0.5pt, white, 95% alpha at top → 25% at bottom (a flat `rgba(255,255,255,0.8)` hairline is an acceptable fallback).
- Shadow: `0 10pt 30pt rgba(17,17,19,0.07)` — wide and faint. This is the only shadow in the system.
- Radius: 28pt for a hero or chart panel, 26pt for list panels, 24pt for tiles and single-row panels. Continuous (squircle) corners where available.
- Padding: 18–20pt horizontal, 16–20pt vertical; list panels use 4pt vertical padding and let rows supply their own height.
- Gap between panels: 14pt (12pt between a hero panel and the single-row panel directly under it).
- **Good for**: one idea each — a chart with its title, a list of 3–7 rows, one statistic, one shortcut. **Not for**: a whole screen's content in one giant panel, nesting a panel inside a panel, or wrapping the hero figure (on a hero screen the figure sits on the atmosphere).

### Atmosphere Backdrop
Painted once behind the whole screen, in this order; everything is a smooth gradient with no visible edge.
- **Quiet** (list, chart, settings, form screens — the default): canvas `#F6F6F4`; a vertical gradient over the top 330pt, mist `#DCE5EB` at 90% → 0%; a radial glow, `#F2C97A` 34% → 0%, radius 250pt, centred at 92% across / 85pt down.
- **Scenic** (hero and detail screens): over the top 580pt a vertical gradient mist `#DCE5EB` (0%) → `#F3EFE8` (56%) → canvas (82%). Then one radial glow centred about 80% across / 175pt down, radius half the screen width: `#F2C97A` at 55% in the centre, 16% at a third of the radius, 0% at the edge. In its centre a 30pt disc `#FFFBF0`, slightly blurred. Keep the glow and disc clear of the figure's digits — to the right of or above them.
- **Warm scenic** (a screen whose subject is evening, reward, celebration): same, but the top colour is dusk `#F4E2C8`, and the glow is larger (radius 78% of the width, 85% → 36% → 0) and sits lower, around 300pt down.
- The cool mist must stay visible: the upper-left of the screen reads pale blue-grey, the warmth is a local pool on the right. A screen washed yellow from edge to edge is wrong.
- Optional, scenic only: two or three hazy bands (`#AEBDBC` at 40–70% alpha) near 60–70% of the scenic height, each with an irregular top edge and fading to 0 within 120pt below. Only draw them if they can be that soft; a straight hard-edged stripe is worse than nothing, so with plain views skip them.
- The scenery is abstract light — never a photograph, illustration or pattern. Without a gradient API, stack 6–8 full-width strips of falling alpha for the mist and 4–5 concentric circles of low alpha for the glow. A flat canvas with no atmosphere is the most common way to lose this style.

### Figure
- Digits + unit pairs on one baseline; gap between pairs 13% of the figure size; 3pt between digits and their unit.
- Sizes 96 / 64 / 36 as in the table. Colour ink; unit Ink 2. Line height 1.05 — give the figure its full line box so commas and descenders never touch the line below.
- A currency mark is a unit: Ink 2 at 40% size, on the baseline *before* the digits, 3pt gap. Decimals stay at digit size. Only figures are split this way; amounts in rows, stamps and sentences are plain text at one size (`¥86.50`).
- **Good for**: the one quantity the screen is about — time left, balance, total, count, streak. **Not for**: several competing numbers (use stat tiles), or labels and names.

### Hero Block (reference: the two hero screens)
- Directly on the scenic backdrop, 20pt side margins, 28pt below the toolbar: eyebrow 17pt/600 Ink 2 → hero figure (2pt below) → statement 20pt/600 (6pt below the figure's line box) → note 15pt Ink 2 (3pt below). The first panel starts 46pt below the note, and is the one panel that uses clear glass; every other panel on the screen is regular glass.
- **Good for**: a home or detail screen led by one number. A screen without a natural number uses a large title (34pt bold) on the quiet backdrop instead.

### List Row (inside a list panel)
- Height 54pt single-line, 66pt with a sub-line. Horizontal padding 18pt.
- Leading icon: 18pt glyph, medium stroke, centred in a 30pt column, Ink 2. 12pt gap to the text. No coloured icon tiles or circles behind icons.
- Title 17pt/400 ink; optional sub-line 15pt Ink 2, 2pt below.
- Trailing value 17pt/400 Ink 2, tabular, right-aligned; optional 13pt/600 chevron in Ink 3, 8pt after the value.
- Separator: 0.5pt hairline, inset 60pt from the panel's left edge, flush right; none after the last row.
- **Current row** (at most one per list, and only when a row truly is *now / next / in progress / needs action* — the next event, today's task, a pending payment): icon amber, title 600, sub-line amber, value 600 ink. A plain history list (past transactions, logs, messages) has no current row: every row is normal weight with Ink 2 icons, and that is correct.
- **Past / inactive rows**: icon Ink 3, title Ink 2, value Ink 2.
- **Good for**: schedules, transactions, settings, facts with a value. Five to seven rows per panel; split longer lists into panels with a 15pt/600 Ink 2 label above each (18pt left inset, 8pt below). **Not for**: paragraphs, thumbnails larger than the 30pt icon column, or multiple trailing controls.
- Rows that need a leading picture (avatar, merchant, cover): a 30pt circle or 8pt-radius square in the icon column, greyscale or the image itself; no tinted backgrounds.

### Single-Row Panel (shortcut / next-up)
- One row on its own 24pt-radius glass panel, 72pt tall, 18pt padding: 22pt amber glyph in the 30pt column, 14pt gap, title 17pt/600, sub 15pt Ink 2, trailing chevron.
- **Good for**: the one thing coming up next, a resume/continue entry, a notice. Use at most two per screen.

### Stat Tiles
- Two equal glass tiles side by side, 14pt gap, radius 24pt, padding 18pt × 16pt: label 15pt/600 Ink 2 → tile figure 36pt (6pt below) → note 15pt Ink 2 (1pt below). Left-aligned.
- **Good for**: two or four secondary numbers under a main panel. Three in a row is too narrow at 393pt; use two rows of two. **Not for**: icons, sparklines, coloured backgrounds.

### Stamps
- A row of three label/value columns at the bottom of a panel: label 13pt Ink 2, value 17pt/600 ink tabular, 2pt apart; first column left-aligned, middle centred, last right-aligned.
- **Good for**: start / middle / end, min / avg / max, budget / spent / left.

### Charts
All charts live inside a glass panel, under a header line (title 15–17pt/600 ink at left, a 15pt Ink 2 summary at right). No gridlines, no boxed axes, no legends; print one or two values directly on the chart instead.
- **Line / curve**: travelled part 2.5–3pt solid amber, round caps; the part still to come 2pt dotted (0.1 on / 6 off, round caps) in Ink 3 or 50% amber. Baseline 1pt hairline. Optional area fill: glow 42% → 4% top to bottom. End points: 9pt hollow circles, canvas fill, 1.5pt stroke.
- **Now marker**: a 12–14pt amber dot inside an 18–22pt white disc, over a radial glow (glow 80% → 0, radius 26–38pt). This marker is the signature of the style; use one per chart.
- **Ribbon** (a period shown as a bar): 16pt tall, radius 8pt, well or soft gradient fill, highlighted span in glow; *now* is a 3pt × 22pt ink tick with a canvas outline. 12pt Ink 2 labels beneath at the ends and quarter points.
- **Progress** (not in the reference; drawn as a ribbon): track 8pt tall, radius 4pt, well; fill amber; optional now marker at the fill's end for a hero progress (centre it on the track in an 18pt-tall row; its glow may spill over the panel). Label and value sit above as a header line, or below as stamps.
- **Bars** (not in the reference): 5–12 bars, well-coloured, 6pt top radius, gap ≥ 6pt; the current bar amber, with its value printed above it in 13pt/600 ink; 12pt Ink 2 axis letters, the current one 700 ink.
- **Dial / ring**: 1pt ticks in Ink 3 / Ink 2 / ink by rank, a 4pt amber arc with the now marker at its end; a progress ring is a 6pt well track with an amber arc and the figure centred.
- **Good for**: one series, one story. **Not for**: multi-series comparisons with a legend, pie charts, or anything needing a second hue — use opacity steps of amber, or ink vs. Ink 3.

### Buttons
- **Primary**: full-width capsule, 50pt tall, fill glow `#F2C97A`, label 17pt/600 ink `#111113`, optional 17pt leading glyph; faint glass rim. Pinned 20pt from the sides and 28pt above the bottom edge (6pt above the home-indicator inset), on detail and form screens. One per screen.
- **Secondary**: same capsule in glass with ink label; or a text button 17pt/400 ink with an Ink 3 chevron. Never an amber outline.
- **Toolbar circle**: 44pt glass circle, 20pt ink glyph (back, share, calendar, bell, more). Leading and trailing, on the page margin (20pt on hero screens, 16pt on list screens) so the leading control shares the content's left edge.
- **Toolbar pill**: 44pt-tall glass capsule, 13pt amber glyph + 16pt/600 ink label, 14pt horizontal padding — a context switcher (place, account, month).
- **Quick actions** (not in the reference): a row of 3–4 equal glass tiles, radius 24pt, about 76pt tall, each a 22pt Ink 2 glyph over a 13pt/500 ink label; or 44pt glass circles with a 12pt Ink 2 caption beneath. The glyph of at most one may be amber. Do not fill them with colour. An optional 15pt/600 Ink 2 label may sit above the row, as for lists.
- Pressed state: opacity 0.7, scale 0.97. Disabled: label Ink 3, fill well.

### Segmented Control, Chips, Inputs
- **Segmented control**: full-width capsule track, 32pt tall, well fill; selected segment a white capsule inset 2pt with shadow `0 1pt 3pt rgba(0,0,0,0.08)`; labels 13pt, 600 selected / 500 others, ink. Sits directly under the large title, above the first panel. For 2–4 peer views of the same screen.
- **Chips / tags** (not in the reference): capsule 28pt tall, 12pt horizontal padding, well fill, 13pt/500 Ink 2. Selected: white fill with the segment shadow and ink text, or amber text on glow at 22%. Status tags in rows are plain 15pt Ink 2 text, not pills.
- **Search field**: glass capsule 44pt tall, 16pt magnifier in Ink 2, placeholder 17pt Ink 3.
- **Form fields**: rows in a list panel — title at left, the value or placeholder right-aligned in Ink 2; the active field's value ink with an amber caret. No boxed inputs.

### Navigation

**Top bar.** Transparent over the atmosphere — no bar background, no hairline. Hero and detail screens: only floating toolbar circles / a pill, no title (the eyebrow names the screen). List and chart screens: toolbar circles on the first line, then the 34pt bold large title, left-aligned, 16pt margin, 12pt above the first control.

**Tab bar.** A floating glass capsule, 62pt tall, 20pt from the screen sides and 20pt above the bottom edge (inside the safe area), with the same rim and shadow as panels. Each tab: 24pt glyph over a 10pt/600 label. Selected tab: a well-coloured (`#ECECE9`) capsule behind it, inset 4pt from the bar's edge, glyph and label amber. Unselected: ink glyph and label, no background.
- The reference has three tabs in a capsule about 210pt wide plus a **detached 62pt glass circle** to its right (10pt gap) holding one ink glyph — search there. With four or five tabs, let the capsule span the full width between the margins and divide it equally; keep the detached circle only if a global action is needed, and shrink the capsule to make room.
- **Floating action** (add, compose, scan): use that detached circle — 62pt glass with a 24pt ink glyph, bottom-right, level with the tab bar. If it is the product's main action, fill it with glow `#F2C97A` and keep the glyph ink. Do not add a second coloured round button elsewhere.
- Content scrolls under the tab bar; leave 100pt of bottom padding. Detail screens pushed from a tab hide the tab bar and may show the primary capsule button in its place.

**Sheets** (not in the reference): glass, top radius 28pt, a 36 × 5pt Ink 3 grabber, the same rows and buttons inside.

### A Typical Home Screen, Top to Bottom
For the common request — a summary number, a small chart, quick actions, a recent list, a bottom tab bar:
1. **Scenic backdrop**, then toolbar: context pill at left (amber glyph + name), one glass circle at right.
2. **Hero block** on the atmosphere: eyebrow → 96pt figure with grey unit → 20pt statement → 15pt note.
3. **Chart panel** (clear glass, radius 28), 30–46pt below: header line, then the small chart (progress ribbon, 7 bars, or a curve with a now marker), then stamps.
4. **Quick actions**: a row of four glass tiles, 12–14pt below.
5. **Recent list**: a 15pt/600 Ink 2 label, then a list panel of 3–5 rows with icons, sub-lines and tabular values; the newest or pending row may be the current row.
6. **Floating tab bar** over the bottom, the list scrolling beneath it.
Normally this scrolls, with the list passing under the tab bar. If everything must fit one viewport, give up space in this order: figure 96 → 72pt; an 8pt progress ribbon instead of a tall chart; toolbar → eyebrow 28 → 16pt; note → first panel 46 → 24pt; quick-action tiles 76 → 64pt; three list rows, the last allowed to end 12pt above the tab bar. Keep 12pt between panels and 16–18pt inside them; if it still does not fit, drop the chart panel's header line, then let the list scroll under the tab bar; do not shrink type below the table sizes or drop the atmosphere.

## 5. Layout Principles

### Spacing System
- Page margin: 20pt on hero / detail screens, 16pt on large-title screens.
- Panel gap 14pt; related pair 12pt; hero block → first panel 46pt (30pt when space is tight).
- Inside panels: 18–20pt sides; header → chart 8–14pt; chart → stamps 10pt.

### Screen Types
- **Hero** (home, detail): scenic backdrop, no title, hero block, then 1–3 panels. Fits one viewport when it can.
- **List / chart** (browse, history, statistics): quiet backdrop, large title, optional segmented control, then panels at 16pt margins, scrolling.
- Map other screens to the nearer one: settings and forms are list screens; a receipt, order or profile summary is a hero screen.

### Whitespace Philosophy
- **Air above, substance below**: the top of the screen is atmosphere and one figure; panels gather in the lower two thirds. One idea per panel. Everything left-aligned on the page margin; only stamps and tab items centre.

### Border Radius Scale
- 4pt: progress track · 8pt: ribbon, picture in a row · 24pt: tiles, single-row panels, quick-action tiles · 26pt: list panels · 28pt: hero and chart panels, sheets · capsule: buttons, pills, segmented control, chips, tab bar · circle: toolbar buttons, markers.
- Nothing between 8pt and 24pt: no 12pt or 16pt cards. Big soft corners are a hard rule.

## 6. Depth & Elevation

- **Atmosphere**: gradients only — canvas, mist, glow.
- **Glass**: blur + 72% white + 0.5pt rim + `0 10 30 rgba(17,17,19,0.07)` — panels, tiles, toolbar, tab bar. Clear glass is the same at 50% white.
- **Raised chip**: `0 1 3 rgba(0,0,0,0.08)` — the selected segment only.

Depth comes from translucency and the lit rim, not from dark shadows. In dark appearance the shadow disappears and the rim (white 18%) does the work.

### Motion
- System springs. Panels fade and rise 8pt over 300ms; figures count up over 400ms; the now marker's glow breathes slowly (scale 1 → 1.08, 2s); the tab's well pill slides between tabs in 250ms. Press: scale 0.97 + opacity 0.7.

## 7. Do's and Don'ts

### Do
- Keep the canvas warm white `#F6F6F4` and always paint the mist + glow at the top
- Put content on glass panels with 24 / 26 / 28pt corners, a white rim and the one soft shadow
- Lead with one medium-weight figure and its small grey unit; explain it with a 20pt semibold sentence
- Keep amber to 2–4 small marks; fill the single primary capsule with glow `#F2C97A` and label it in ink
- Use tabular numerals for every value in rows, stamps and charts
- Mark *now* on charts with the white-ringed amber dot and glow; draw the future dotted
- Float the chrome: glass circles, pills, a capsule tab bar with a well-coloured selection pill

### Don't
- Don't use a flat grey grouped background with opaque white cells — that is the previous generation of this look
- Don't introduce a second hue, system blue, or red/green deltas; don't set figures or body text in amber
- Don't put white text on amber, or use bold / black weights or rounded / mono / serif faces for figures
- Don't draw grey or coloured borders around panels, stack heavy shadows, or use 12–16pt card corners
- Don't put icons in coloured tiles or circles; icons are bare glyphs in Ink 2
- Don't dock an opaque tab bar or header with a hard hairline to the screen edge
- Don't use gridlines, legends, multi-colour charts, photographs or illustrations

## 8. Responsive Behavior

### Device Sizes
- 375pt wide: hero figure 80pt, page margins 16pt. 390–402pt: the reference metrics. 430pt+: same metrics, panels widen. Tablet: panels cap at 560pt, centred or in two columns; the tab bar stays a floating capsule.

### Dynamic Type, Touch, Safe Area
- Titles, rows, statements and notes scale; figures, tab labels, axis labels and stamps stay fixed. Two-line rows grow in height rather than truncating.
- Touch targets: rows 54 / 66pt full-width; toolbar circles 44pt; tabs ≥ 60 × 54pt; primary button 50pt.
- Atmosphere runs under the status bar; toolbar circles sit just below it. The tab bar and primary button float inside the bottom safe area; scrolling content passes beneath them.

### Implementation Without System Materials
- **Glass**: `backgroundColor: rgba(255,255,255,0.72)` + `backdropFilter: blur(24px)` where supported, otherwise raise alpha to 0.78; border 0.5–1pt `rgba(255,255,255,0.8)`; shadow colour `#111113`, opacity 0.07, radius 30, offset y 10.
- **Icons**: the system symbol set on iOS; elsewhere a line icon set at 2pt stroke, 18pt in rows, 20pt in toolbar circles, 24pt in tabs, with `currentColor` set to the role colour.

## 9. Agent Prompt Guide

### Quick Color Reference
- Canvas `#F6F6F4` · Well `#ECECE9` · Hairline `#DCDCD8`
- Ink `#111113` · Ink 2 `#6E6E73` · Ink 3 `#B4B4B9`
- Tint amber `#B4791F` · Glow `#F2C97A` · Mist `#DCE5EB`
- Glass `rgba(255,255,255,0.72)` + blur 24 · rim white 0.5pt · shadow `0 10 30 rgba(17,17,19,0.07)`
- Dark: canvas `#0B0B0D`, glass `rgba(44,44,48,0.60)`, ink `#F5F5F7`, Ink 2 `#98989F`, amber `#E9B45C`

### Example Component Prompts
- "Build a home screen: canvas `#F6F6F4`; behind everything the scenic backdrop — a 580pt top gradient `#DCE5EB` → `#F3EFE8` → canvas, and a radial glow `#F2C97A` 55% → 0 with a 30pt cream disc at 80% across, clear of the digits. Toolbar: a 44pt-tall glass capsule at left (13pt amber glyph + 16pt semibold ink label) and a 44pt glass circle at right. Then, on the background with 20pt margins: a 17pt semibold `#6E6E73` eyebrow, a 96pt medium `#111113` figure with -2.4pt tracking whose unit is 38pt `#6E6E73` on the same baseline, a 20pt semibold sentence, a 15pt `#6E6E73` note."
### Iteration Guide
1. Canvas is warm white `#F6F6F4` with cool mist and one warm glow at the top — if the background looks flat or all yellow, fix the atmosphere first
2. Every group of content is a glass panel: translucent white, radius 24 / 26 / 28, white rim, one faint wide shadow
3. One figure leads: 96 / 64 / 36pt, weight 500, grey unit at ~40% size, room to breathe below it
4. Amber `#B4791F` appears 2–4 times in small marks; glow `#F2C97A` is light and the one button fill, labelled in ink
5. Text is ink and two greys in the system font; labels grey semibold, values tabular; Chinese in PingFang SC
6. Chrome floats: 44pt glass circles, capsule pills, a capsule tab bar with a `#ECECE9` selection pill
7. When the product needs something not shown here, build it from panel + row + figure + capsule — never from a new colour or a new corner radius
8. If the screen feels empty, add a panel or a row, not decoration; if it feels crowded, split into panels and let it scroll
