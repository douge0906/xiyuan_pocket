---
version: alpha
name: Bisque Drip
description: "A tactile taste-journal iOS style: speckled bisque-clay canvas, raw slip tiles, and glaze poured from the top edge of every surface, running down in round-tipped drips. Glaze colour is content colour, charts are drips whose length is the value, and scores are pressed into the clay as debossed stamps. A bold bookish serif speaks; a rounded sans labels."
colors:
  primary: "#2A211B"
  accent: "#CC6328"
  light:
    canvas: "#E7DCCB"
    tile: "#F4EDE1"
    clay-deep: "#D3C3AC"
    hairline: "#C9B9A2"
    speck: "#4A382A"
    ink: "#2A211B"
    secondary: "#716355"
    tertiary: "#9C8D7C"
    cream: "#FBF5E9"
    glaze-cobalt: "#2D4B88"
    glaze-tenmoku: "#57301F"
    glaze-celadon: "#86B29B"
    glaze-persimmon: "#CC6328"
    glaze-plum: "#7A2E46"
    glaze-honey: "#D9A441"
    glaze-matcha: "#8A9F45"
  dark:
    canvas: "#1F1915"
    tile: "#2A231D"
    clay-deep: "#15110E"
    hairline: "#3D332A"
    speck: "#C9B9A2"
    ink: "#F2EADC"
    secondary: "#B3A593"
    tertiary: "#7F7263"
    cream: "#FBF5E9"
typography:
  cover-display: { fontFamily: New York, fontSize: 54px, fontWeight: 700, lineHeight: 1.05, letterSpacing: -1.4px }
  figure: { fontFamily: New York, fontSize: 84px, fontWeight: 700, lineHeight: 1.0, letterSpacing: -3px }
  detail-title: { fontFamily: New York, fontSize: 44px, fontWeight: 700, lineHeight: 1.08, letterSpacing: -1.1px }
  page-title: { fontFamily: New York, fontSize: 40px, fontWeight: 700, lineHeight: 1.1, letterSpacing: -0.9px }
  card-title: { fontFamily: New York, fontSize: 21px, fontWeight: 600, lineHeight: 1.2, letterSpacing: -0.3px }
  note: { fontFamily: New York Italic, fontSize: 17px, fontWeight: 400, lineHeight: 1.45 }
  button: { fontFamily: SF Pro Rounded, fontSize: 17px, fontWeight: 700, lineHeight: 1.0 }
  label: { fontFamily: SF Pro Rounded, fontSize: 13.5px, fontWeight: 600, lineHeight: 1.2 }
  eyebrow: { fontFamily: SF Pro Rounded, fontSize: 11.5px, fontWeight: 700, lineHeight: 1.0, letterSpacing: 1.6px }
rounded:
  chip: 9999px
  param-tile: 18px
  card: 24px
  drip-fillet: 7px
  stamp: 9999px
  pill: 9999px
spacing:
  margin: 20px
  card-padding: 18px
  card-gap: 16px
  glaze-band: 30px
  section-gap: 22px
  button-height: 58px
---

# Design System: Bisque Drip (iOS)

All dimensions are iOS points (front matter writes `px`; 1px = 1pt). Reference device: iPhone 17 Pro, 402pt wide.

## 1. Visual Theme & Atmosphere

Bisque Drip looks like a potter's shelf of test tiles. The canvas is unglazed **bisque clay** (`#E7DCCB`) scattered with fine iron specks — hundreds of seeded dark-brown dots drawn once in a `Canvas`. On it sit lighter, also speckled **slip tiles** (`#F4EDE1`) with a clay hairline and a warm, low shadow.

The signature move is **the pour**: glaze enters every surface from its top edge as a solid band, then runs down in **round-tipped drips** of uneven width and length, each joined to the band by a concave fillet so it reads as liquid, not as a bar. Glaze is lighter where thin, deepest where it pools at the tips, and each drip carries one white gloss streak. The cover is drenched in cobalt; a card wears a band of its drink's glaze; the detail page is poured in the entry's own colour.

The second signature is **the stamp**: scores are circles *pressed into* the clay — darker fill, inner top shadow, white lip below — holding a bold serif number.

Voice: New York Bold for everything said aloud; SF Pro Rounded for labels, soft like thumbed clay. Ink is iron-oxide brown-black, never pure black.

**Key Characteristics:**
- Speckled bisque canvas `#E7DCCB`; slip tiles `#F4EDE1`, 24pt radius, 0.75pt `#C9B9A2` hairline, shadow `#5B4632 16% / r12 / y7`
- Glaze poured from the top edge: band + 5–8 drips, round tips, 6–10pt fillets, short over text, long over bare clay
- Glaze colour = content colour; charts are drips whose length is the value
- Debossed circular stamps for every score
- Bold serif display, italic serif notes, rounded caps eyebrows tracked +1.6
- Ink capsule for the primary action; one persimmon glaze disc for "add"

## 2. Color Palette & Roles

### Clay & ink
- **Canvas** `#E7DCCB` — the only page background, always speckled (speck `#4A382A`).
- **Tile** `#F4EDE1` — cards, dock, secondary round buttons.
- **Clay deep** `#D3C3AC` — stamps, meter grooves, chips and unselected filters.
- **Ink** `#2A211B` — titles, figures, primary capsule, selected states.
- **Secondary** `#716355` / **Tertiary** `#9C8D7C` — metadata / axis letters.
- **Cream** `#FBF5E9` — text on dark glazes and on Ink.

### Glazes (lite → base → deep, top to bottom)
- **Cobalt** `#4668AE → #2D4B88 → #1A2F5E` — the brand pour, "mineral".
- **Tenmoku** `#7B4530 → #57301F → #2E170D` — roasted teas, coffee.
- **Celadon** `#A9CDB8 → #86B29B → #5C8C76` — floral; default chart glaze.
- **Persimmon** `#E5854A → #CC6328 → #A5481A` — the one warm accent: today's drip, the add disc, deltas.
- **Plum** `#9A4861 → #7A2E46 → #521A2D` — wine. **Honey** `#EBC267 → #D9A441 → #B07C22` — kitchen. **Matcha** `#A9BC62 → #8A9F45 → #62752A` — grassy.

Text on glaze: Cream on cobalt, tenmoku, plum, persimmon; Ink on celadon, honey, matcha. Ink on Canvas 11.6:1; Secondary on Tile 5.0:1; Cream on Cobalt 7.8:1.

## 3. Typography & Hierarchy

| Role | Font | Size | Weight | Tracking | Use |
|---|---|---|---|---|---|
| Cover Display | New York | 54pt | 700 | −1.4 | Three-line statement inside the cobalt pour |
| Figure | New York | 84pt | 700 | −3 | The month's count |
| Detail Title | New York | 44pt | 700 | −1.1 | Entry name on glaze, 2 lines |
| Page Title | New York | 40pt | 700 | −0.9 | "The shelf", "Kiln log" |
| Card Title | New York | 21pt | 600 | −0.3 | Entry names, one line |
| Note | New York Italic | 17pt | 400 | 0 | Tasting notes, asides, "No. 214" at 13–15pt |
| Button | SF Pro Rounded | 17pt | 700 | 0 | Capsule labels |
| Label / Meta | SF Pro Rounded | 13.5 / 13pt | 600 / 500 | 0 | Meter labels, origins |
| Eyebrow | SF Pro Rounded | 11.5pt | 700 | +1.6 | Uppercase kickers, band labels |

Principles: serif is the voice, rounded sans is the label on the jar. Uppercase only for eyebrows and glaze-band labels. Italic serif marks anything handwritten in spirit.

## 4. Component & Surface Craft

- **Glaze pour**: one `Shape`. A band across the full width, then per drip (x-fraction, width, length): concave fillet → straight sides → semicircular tip. Keep ≥ 2 × fillet of band between neighbours. Fill lite→base→deep; shadow `deep 38% / r4 / y3`; gloss = white 34% bar, 15% of drip width, near the tip.
- **Entry card**: slip tile, 24pt radius. A 30pt glaze band carries `TEA · 08:10` left and italic `No. 214` right. Short drips (13–16pt) anywhere a title can reach (x ≤ 0.78 for long names); long ones (20–42pt) on the right, capped at 36pt directly above the stamp so the tip stays ≥ 12pt clear of it. Below: serif title, origin line, three clay chips; a 56pt stamp bottom-right.
- **Stamp**: white 65% circle offset 1.4pt down (the lip), then a clay-deep circle with inner shadow `#3A2A1C 50%`. Optional dotted ring (1pt, dash 1.5/4.5). Sizes 56 / 62–70 / 108.
- **Glazed groove meter**: 14pt clay-deep capsule with inner shadow; glaze capsule on top with a 2.5pt white sheen line.
- **Primary capsule**: Ink, 56–58pt tall, Cream rounded-bold label, shadow `ink 30% / r12 / y8`; companion is a same-height tile circle with hairline.
- **Dock**: floating tile capsule with four items; the selected one is an Ink capsule with glyph + label. A separate 60pt persimmon glaze disc carries the plus. Over scrolling content, a canvas scrim (0 → 92% → 97%, safe-bottom + 150pt tall) sits beneath the dock so cards fade out instead of colliding with it.

## 5. Layout, Spacing & Rhythm

- Screen margin 20pt (24pt on the cover); card padding 18pt; card gap 16pt; section gap 22pt.
- Glaze always starts at the physical top of its surface — the screen edge under the status bar, or the card's top edge. It never floats.
- **Cover**: pour band = safe-top + 270pt; long drips (to 196pt) on the left, short on the right so a 108pt stamp sits on bare clay beneath them.
- **Detail**: pour band = safe-top + 236pt holding nav, eyebrow, title, origin; drips short on the left above the score row, long on the right (to 84pt).
- Nav circles on glaze are 44pt (white 14%).
- Bottom content inset ≥ 110pt for the dock; leave at least a fifth of every screen as bare speckle.

## 6. Data, Media & Interactive States

- **Drip chart**: a 16pt celadon band with seven 30pt drips; length = 26 + 21 × value. The value sits inside the tip, the weekday letter on the clay below. Today's drip is re-poured in persimmon. No axes, no gridlines.
- **Flavour profile**: stacked glazed grooves, each in the glaze that suggests the flavour (tenmoku = roasted, celadon = floral, plum = tannic).
- **Pressed**: scale 0.98 and half the shadow, as if pushed into the clay. **Selected**: Ink fill. **Disabled**: clay-deep 40%.
- **Empty shelf**: one bare tile, a dotted stamp reading `0`, an italic line "Nothing fired yet today."
- Imagery is glaze and clay only — no photos, no illustrations.

## 7. Do's & Don'ts

**Do**
- Pour from the top edge and let drips vary — at least one clearly long, one clearly short.
- Route long drips over empty clay and keep them clear of text and stamps by ≥ 12pt.
- Let the content pick the glaze; one glaze per surface.
- Press scores into the clay; keep the white lip under every stamp.

**Don't**
- Don't use flat rectangular bars, square drip tips, or evenly spaced identical drips.
- Don't mix two glazes on one card (the persimmon "today" drip in the chart is the only exception).
- Don't put Cream text on celadon, honey or matcha — use Ink.
- Don't use pure black, pure white surfaces, or cool greys anywhere.
- Don't glaze buttons: actions are Ink; persimmon is reserved for the add disc and "today".
