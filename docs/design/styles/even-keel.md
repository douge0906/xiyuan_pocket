---
version: alpha
name: Even Keel
description: "A friendly, numerate iOS style for shared money: warm oat canvas, soft white cards with big continuous corners, rounded numerals that carry every figure, and one aubergine-ink hero card where a tilting balance beam shows which way the money leans. People are flat colour discs with a single initial; the same five colours draw every split bar, so a person and their share are always the same hue. Mint means money coming to you, coral means money you owe, electric iris is the only action colour."
colors:
  primary: "#5B4BFF"
  accent: "#0FA968"
  light:
    canvas: "#F5F3EE"
    surface: "#FFFFFF"
    well: "#ECE9E1"
    hairline: "#E4E0D6"
    ink: "#17152B"
    secondary: "#6B6878"
    tertiary: "#A29FAD"
    iris: "#5B4BFF"
    iris-wash: "#ECEAFF"
    mint: "#0FA968"
    mint-wash: "#DDF5EA"
    mint-glow: "#4BE3A4"
    coral: "#F0503C"
    coral-wash: "#FDE6E1"
    coral-glow: "#FF8B7A"
    member-sun: "#FFBE2E"
    member-sky: "#36B5F2"
    member-pink: "#FF86B3"
    member-lime: "#B5DD3C"
  dark:
    canvas: "#100F1C"
    surface: "#1C1A30"
    well: "#26233D"
    hairline: "#322F4A"
    ink: "#F4F2FA"
    secondary: "#A5A2B8"
    tertiary: "#6F6C85"
    iris: "#8274FF"
    iris-wash: "#2A2658"
    mint: "#4BE3A4"
    mint-wash: "#15372B"
    mint-glow: "#4BE3A4"
    coral: "#FF8B7A"
    coral-wash: "#3F1F1B"
    coral-glow: "#FF8B7A"
    member-sun: "#FFBE2E"
    member-sky: "#36B5F2"
    member-pink: "#FF86B3"
    member-lime: "#B5DD3C"
typography:
  hero-figure: { fontFamily: SF Pro Rounded, fontSize: 58px, fontWeight: 700, lineHeight: 1.0, letterSpacing: -1.4px }
  balance-figure: { fontFamily: SF Pro Rounded, fontSize: 54px, fontWeight: 700, lineHeight: 1.0, letterSpacing: -1.3px }
  greeting: { fontFamily: SF Pro Rounded, fontSize: 32px, fontWeight: 700, lineHeight: 1.1, letterSpacing: -0.6px }
  headline: { fontFamily: SF Pro Rounded, fontSize: 30px, fontWeight: 700, lineHeight: 1.1, letterSpacing: -0.6px }
  section: { fontFamily: SF Pro Rounded, fontSize: 20px, fontWeight: 700, lineHeight: 1.2 }
  nav-title: { fontFamily: SF Pro Rounded, fontSize: 17px, fontWeight: 700, lineHeight: 1.2 }
  row-title: { fontFamily: SF Pro, fontSize: 16px, fontWeight: 600, lineHeight: 1.25 }
  row-amount: { fontFamily: SF Pro Rounded, fontSize: 16px, fontWeight: 600, lineHeight: 1.2 }
  button: { fontFamily: SF Pro Rounded, fontSize: 17px, fontWeight: 600, lineHeight: 1.0 }
  body: { fontFamily: SF Pro, fontSize: 15px, fontWeight: 400, lineHeight: 1.35 }
  meta: { fontFamily: SF Pro, fontSize: 13px, fontWeight: 400, lineHeight: 1.3 }
  caption: { fontFamily: SF Pro, fontSize: 12px, fontWeight: 500, lineHeight: 1.2 }
  tab: { fontFamily: SF Pro, fontSize: 11px, fontWeight: 600, lineHeight: 1.0 }
rounded:
  hero: 34px
  card: 30px
  list-card: 28px
  art: 22px
  icon-tile: 15px
  bar: 9999px
  pill: 9999px
  avatar: 9999px
spacing:
  margin: 20px
  card-padding: 18px
  list-inset: 6px
  row-padding: 12px
  card-gap: 12px
  section-gap: 26px
  pill-height: 56px
  tab-height: 64px
  touch-min: 44px
---

# Design System: Even Keel (iOS)

All dimensions are iOS points (front matter writes `px`; 1px = 1pt). Reference device: iPhone 17 Pro, 402pt wide.

## 1. Visual Theme & Atmosphere

Even Keel treats shared money as something light, legible and a little playful — never an accounting ledger. The canvas is a warm oat (`#F5F3EE`). On it sit soft white cards with very large continuous corners (28–30pt) and a shadow so diffuse it only separates the card from the page. There are no borders on cards; hairlines appear only between rows.

The signature is **the tilt**: one aubergine-ink card (`#17152B`) with a blurred iris glow in its top-right corner. Inside, a thin translucent beam rests on a small fulcrum and leans 4.5° toward the heavier side. A small coral weight sits on the "you owe" end, a larger mint weight on the "owed to you" end. One glance answers the only question the home screen exists for: *which way does it lean, and by how much?*

The second idea is **people are colours**. Every member is a flat colour disc with a single rounded initial — iris for you, then sun, sky, pink, lime. Those same hues draw the split bar on an expense, so a segment and its owner match without a legend. Categories borrow the same palette as 18% tints behind ink glyphs.

Figures are always SF Pro Rounded, bold, with cents set at 56% size and 55% opacity so the dollars read first.

**Key Characteristics:**
- Warm oat canvas `#F5F3EE`; borderless white cards, 28–30pt continuous radius, shadow `ink 4.5% / r18 / y8`
- One ink hero card per app (home only) with the tilting beam and an iris glow
- SF Pro Rounded for every number, headline and button; SF Pro for labels and meta
- Split cents: `.40` at 56% size, 55% opacity
- Flat member discs with one initial; the same hue colours that person's share
- Mint `#0FA968` = you get money, coral `#F0503C` = you owe; always with a `+` / `−` sign and a word label
- Iris `#5B4BFF` only on actions: Settle up, Nudge, the add button
- Floating bottom dock that fades out of the canvas — a white tab capsule plus a 64pt iris add button, or one ink action pill

## 2. Color Palette & Roles

### Ink & neutrals
- **Ink** `#17152B`: titles, figures, glyphs, the hero card and the primary pill fill.
- **Secondary** `#6B6878`: meta lines, section trailing text, labels above figures.
- **Tertiary** `#A29FAD`: timestamps, unselected tabs, "you lent / you owe" micro-labels.
- **Well** `#ECE9E1`: segmented control track, bar tracks, inactive day bars, "All square" chip.
- **Hairline** `#E4E0D6` (0.5pt): row separators inset to the text edge; ticket perforation dots.

### Meaning
- **Mint** `#0FA968` / wash `#DDF5EA`: money owed to you, "gets back" bars, the paid-by chip.
- **Coral** `#F0503C` / wash `#FDE6E1`: money you owe, "owes" bars and status words.
- **Glow variants** (`#4BE3A4`, `#FF8B7A`) replace mint and coral on the ink hero card only.

### Action
- **Iris** `#5B4BFF`: filled action pills and the add button. **Iris wash** `#ECEAFF` with iris text for secondary actions (Nudge).

### Member & category hues
Iris (you / stay), sun `#FFBE2E` (food), sky `#36B5F2` (transport), pink `#FF86B3` (activities), lime `#B5DD3C` (drinks). Solid for discs and bar segments, 18% opacity for icon tiles. Initials are ink on every hue except iris, which takes white.

Contrast: Ink on Canvas 15.9:1; Secondary on Surface 5.4:1; Mint and Coral are never used below 13pt semibold and never carry meaning alone.

## 3. Typography & Hierarchy

| Role | Font | Size | Weight | Tracking | Use |
|---|---|---|---|---|---|
| Hero Figure | SF Pro Rounded | 58pt | 700 | −1.4 | Expense total on detail |
| Balance Figure | SF Pro Rounded | 54pt | 700 | −1.3 | Overall balance on the ink card |
| Card Figure | SF Pro Rounded | 40pt | 700 | −1.0 | Trip balance |
| Greeting / Headline | SF Pro Rounded | 32 / 30pt | 700 | −0.6 | Screen opener, two lines max |
| Section | SF Pro Rounded | 20pt | 700 | 0 | Group heads, with a 14pt secondary trailing value |
| Nav Title | SF Pro Rounded | 17pt | 700 | 0 | Centred title over a 13pt subtitle |
| Row Title | SF Pro | 16pt | 600 | 0 | Expense, group and person names |
| Row Amount | SF Pro Rounded | 16pt | 600 | 0 | Signed amounts, tabular digits |
| Button | SF Pro Rounded | 17 / 15.5pt | 600 | 0 | Dock pill / in-card pills |
| Meta | SF Pro | 13pt | 400 | 0 | "Theo paid $88.00 · 5 ways" — kept short enough to never truncate |
| Caption | SF Pro | 12pt | 500 | 0 | Micro-labels above amounts |
| Tab | SF Pro | 11pt | 600 | 0 | Tab capsule labels |

Principles: rounded for anything you would say out loud as a number or a verb; plain SF for everything descriptive. Sentence case only. All amounts in rows use `.monospacedDigit()`.

## 4. Component & Surface Craft

- **Tilt hero**: ink fill, 34pt radius, 22pt padding, 240pt iris blur (55%) clipped top-right, shadow `ink 22% / r24 / y14`. Beam is a 5pt white-28% capsule rotated 4.5°; weights 20pt coral-glow and 42pt mint-glow; fulcrum is a 20×13 white-55% triangle.
- **List card**: white, 28pt radius, 6pt outer inset, rows padded 12pt. Each row: 46pt icon tile (radius ≈ 15pt, 18% tint) → title + meta → right-aligned micro-label over a signed amount.
- **Payer badge**: a 20pt member disc with a 2pt white ring overlapping the icon tile's bottom-right corner.
- **Split ticket**: white 30pt card; header with the member-coloured stacked bar (16pt tall, 4pt gaps), then a perforation — dotted hairline with two 22pt canvas-coloured notches biting the edges (clipped to the card so nothing spills onto the canvas) — then one row per person.
- **Segmented control**: Well capsule, 4pt inset, 38pt segments; selected is a white capsule with a faint shadow.
- **Circle buttons**: 44pt white discs with a 16pt semibold glyph.
- **Bottom dock**: 36pt canvas fade above a canvas strip. Home = white 64pt tab capsule (glyphs in a fixed 24pt box so labels share a baseline) + 64pt iris add circle. Inner screens = one 56pt pill (ink, or iris for Settle up) and an optional 56pt white circle.
- **Trip art**: 112pt, 22pt radius, apricot-to-rose gradient with a pale sun and two layered hill curves (iris 55%, ink 85%), drawn in code.

## 5. Layout, Spacing & Rhythm

- Screen margin 20pt; section heads indent a further 4pt to align optically with rounded card corners.
- Card gap 12pt; section gap 26pt; headline to first card 16pt.
- Row separators start at the text edge (72–74pt), never under the icon tile.
- Row and strip copy is written to fit on one line each (e.g. nudge strip: "3 friends owe you" / "Lisbon ends today"); no ellipses in the first viewport.
- Bottom content inset 130pt so the last row clears the dock.
- One ink surface per screen at most; everything else is white on oat.

## 6. Data, Media & Interactive States

- **Diverging balance bars**: 34pt Well capsule per person, split by a 2pt white spine. Mint grows right, coral grows left, scaled to the largest balance; each bar is fully rounded on its outer end and nearly square (4pt) where it meets the spine; name and signed amount sit in the empty half.
- **Stacked bars**: fully rounded segments, 3–4pt gaps, 10pt (summary), 16pt (split) or 18pt (breakdown) tall. Order follows the legend below.
- **Day bars**: 12pt-radius columns, Well fill; today's column and its label are iris.
- **Settle rows**: payer disc → arrow → receiver disc. Rows that involve you get an iris-wash Nudge pill; others read "Between them" in tertiary.
- **Settled state**: a Well chip with a check and "All square" — no colour.
- **Pressed**: scale 0.97 and 8% ink overlay; pills never change hue.
- **Empty group**: a single white card with a 60pt icon tile, a rounded 20pt line and one iris pill.

## 7. Do's & Don'ts

**Do**
- Always pair mint or coral with a sign and a word ("you owe −$17.60").
- Keep a person's hue identical across avatar, split segment and settle row.
- Split every large figure into dollars and dimmed cents.
- Let the dock float; content scrolls under the fade.

**Don't**
- Don't use iris for data or mint/coral for buttons.
- Don't put borders on cards or add a second ink card to a screen.
- Don't use photos or faces for members — discs and initials only.
- Don't use all-caps eyebrows, system `List` styling or a standard navigation bar.
- Don't show a balance without saying whose favour it is in.
