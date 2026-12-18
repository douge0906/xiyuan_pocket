---
version: alpha
name: Lilac Bento
description: "A loud, friendly, light-mode iOS style for a dating app: a pale lilac canvas packed with bento tiles. Every tile is a flat block of tomato, lime, lilac, sky or cream, outlined in 2.5pt near-black ink and sitting on a hard, unblurred ink shadow pushed 4pt right and 5pt down. Heavy SF Rounded sets the voice, SF Mono caps label the tiles, and one tile holds exactly one clue about a person."
colors:
  primary: "#161320"
  accent: "#FF5A3C"
  light:
    canvas: "#EEE8FF"
    surface: "#FFFDF8"
    ink: "#161320"
    tomato: "#FF5A3C"
    peach: "#FFB199"
    lime: "#D7F25A"
    lilac: "#B79CFF"
    sky: "#8FD3FF"
    ink-soft: "#161320B3"
    ink-track: "#1613202E"
    on-tomato: "#FFFDF8"
    tab-idle: "#FFFDF8BF"
typography:
  display: { fontFamily: SF Pro Rounded, fontSize: 46px, fontWeight: 900, lineHeight: 1.0, letterSpacing: 0px }
  figure: { fontFamily: SF Pro Rounded, fontSize: 64px, fontWeight: 900, lineHeight: 1.0 }
  title: { fontFamily: SF Pro Rounded, fontSize: 34px, fontWeight: 900, lineHeight: 1.05 }
  name: { fontFamily: SF Pro Rounded, fontSize: 26px, fontWeight: 900, lineHeight: 1.1 }
  prompt: { fontFamily: SF Pro Rounded, fontSize: 21px, fontWeight: 800, lineHeight: 1.2 }
  tile-title: { fontFamily: SF Pro Rounded, fontSize: 15px, fontWeight: 800, lineHeight: 1.2 }
  button: { fontFamily: SF Pro Rounded, fontSize: 18px, fontWeight: 900, lineHeight: 1.0 }
  body: { fontFamily: SF Pro Rounded, fontSize: 15px, fontWeight: 600, lineHeight: 1.35 }
  caption: { fontFamily: SF Pro Rounded, fontSize: 13px, fontWeight: 700, lineHeight: 1.2 }
  pill: { fontFamily: SF Pro Rounded, fontSize: 12px, fontWeight: 800, lineHeight: 1.0 }
  eyebrow: { fontFamily: SF Mono, fontSize: 11px, fontWeight: 800, lineHeight: 1.0 }
rounded:
  tile: 26px
  tile-small: 22px
  bar: 8px
  segment: 3px
  pill: 9999px
  button: 9999px
  tab-capsule: 9999px
spacing:
  margin: 18px
  tile-gap: 14px
  tile-padding: 14px
  tile-padding-wide: 16px
  stroke: 2.5px
  pill-stroke: 2px
  shadow-x: 4px
  shadow-y: 5px
  pill-height: 30px
  button-height: 60px
  tab-height: 62px
---

# Design System: Lilac Bento (iOS)

All dimensions are iOS points (front matter writes `px`; 1px = 1pt). Reference device: iPhone 17 Pro, 402pt wide. Light mode only. The demo product is a fictional dating app called "pairo".

## 1. Visual Theme & Atmosphere

Lilac Bento looks like a lunchbox someone packed for you. The canvas is a pale lilac (`#EEE8FF`) from edge to edge, and everything on it is a **bento tile**: a rounded block of flat colour with a 2.5pt ink outline (`#161320`) and a hard ink shadow offset 4pt right and 5pt down. The shadow has no blur and no transparency, so tiles read as chunky stickers, not floating cards.

The signature move is **one tile, one clue**. A profile is never a single tall card. It is broken into compartments: a tomato portrait tile, a lime countdown ring, a cream compatibility figure, a lilac prompt answer, a row of intent pills and a tomato action tile.
Colour is flat and loud. There are no gradients, blurs, photos or soft shadows. Portraits are abstract: a colour field, a pale halo disc and an ink silhouette. Type is heavy SF Rounded throughout, with SF Mono capitals as small tile labels.

**Key Characteristics:**
- Lilac canvas `#EEE8FF`; tiles in tomato `#FF5A3C`, lime `#D7F25A`, lilac `#B79CFF`, sky `#8FD3FF` and cream `#FFFDF8`
- Every tile: 26pt radius, 2.5pt ink stroke, hard ink shadow at x4 / y5, zero blur
- SF Rounded at weight 800–900 for all copy; SF Mono 11pt heavy caps for eyebrows and counters
- Ink ring and five-segment meter as the only gauges
- Ink-outlined capsule pills, 30pt tall, filled lime, sky or cream
- Floating solid-ink tab capsule; the selected tab is a 46pt lime disc
- 14pt gaps everywhere; tiles tessellate edge to edge inside 18pt margins

## 2. Color Palette & Roles

### Ink
- **Ink** `#161320`: all text on light tiles, every outline, every hard shadow, the tab capsule, ring strokes, the silhouette in portraits.
- **Ink soft** (Ink at 70%): mono eyebrows and secondary lines.
- **Ink track** (Ink at 15–18%): ring track and empty meter segments.

### Surfaces
- **Canvas** `#EEE8FF` — the only background; never a tile fill.
- **Cream** `#FFFDF8` — neutral tiles, neutral pills, text on tomato.

### Tile colours and what they mean
- **Tomato** `#FF5A3C`: the person and the action. Portrait tiles, the primary button, the headline stat, today's bar. Large text on tomato is cream; small labels on tomato are ink.
- **Lime** `#D7F25A`: time and energy. The countdown ring tile, shared-interest pills, streak cells, the selected tab.
- **Lilac** `#B79CFF`: their words. Prompt answers and past bars in charts.
- **Sky** `#8FD3FF`: trust and place. The Verified pill, distance, quoted openers.
- **Peach** `#FFB199`: the halo disc inside a tomato portrait only.

Use at most one tomato action per screen. Ink on lime is 14.6:1, ink on lilac 8.0:1, ink on canvas 15.3:1. Cream on tomato is 3.0:1, so it is reserved for text at 14pt heavy and above; eyebrows and captions under 14pt on tomato are set in ink (about 6:1).

## 3. Typography & Hierarchy

| Role | Font | Size | Weight | Use |
|---|---|---|---|---|
| Display | SF Rounded | 46pt | 900 | Cover headline, three short lines |
| Figure | SF Rounded | 64 / 40 / 34pt | 900 | Stat numerals; unit at 18pt 900 |
| Title | SF Rounded | 34pt | 900 | Screen title, name on the detail hero |
| Name | SF Rounded | 26pt | 900 | Name and age on a portrait tile |
| Prompt | SF Rounded | 20–21pt | 800 | The answer inside a prompt tile |
| Button | SF Rounded | 18pt | 900 | Primary button label |
| Tile title | SF Rounded | 15–17pt | 800 | Heading inside a cream tile |
| Body | SF Rounded | 15pt | 600 | Cover paragraph only |
| Caption | SF Rounded | 13pt | 700 | Line under a figure |
| Pill | SF Rounded | 12pt | 800 | Pill labels |
| Eyebrow | SF Mono | 11pt | 800 | ALL-CAPS tile labels, counters, totals |

Principles: nothing lighter than 600. Eyebrows are the only all-caps and the only monospace text. Every number has a caption or eyebrow.

## 4. Component & Surface Craft

- **Brick tile**: fill, clip to a 26pt rounded rectangle, 2.5pt ink `strokeBorder`, then an ink copy of the shape behind it at offset (4, 5). Padding 14pt, or 16pt on full-width tiles. Small fact tiles use a 22pt radius.
- **Portrait tile**: tomato field, a peach disc about the tile's width placed off-centre, an ink silhouette anchored to the bottom and bleeding off the edge. Name in cream bottom-left, Verified pill above it, mono counter pill top-left.
- **Ring**: 70–84pt, 9–10pt ink stroke with round caps on a 15% ink track, heavy rounded label in the centre, mono eyebrow below.
- **Segment meter**: five 12pt-tall blocks, 3pt radius, 4pt gaps; filled ink or 18% ink.
- **Pill**: capsule, 30pt tall, 10pt horizontal padding, 2pt ink stroke, no shadow. Optional 11pt bold glyph before the label.
- **Primary button**: a brick with a 30pt radius, 60pt tall, tomato, cream label left and an arrow or mono timer right. In the 58pt action bar the button sits between two round icons, so it tightens to 16pt side padding and 7pt spacing and the label never truncates.
- **Round icon button**: 36pt brick circle (58pt in the action bar), cream or lime, ink glyph.
- **Tab capsule**: 62pt solid ink capsule with no outline or shadow; five glyphs at 19pt bold in 75% cream; the selected one is ink on a 46pt lime disc.

## 5. Layout, Spacing & Rhythm

- Screen margin 18pt; gap between tiles 14pt horizontally and vertically.
- Rows have fixed heights and tiles stretch to fill them: hero row 262–316pt, pair rows 100–150pt, single-line tiles 68pt.
- Pair one wide tile with a narrow fixed column (122–138pt).
- Screens do not scroll in the reference set; the tab capsule or action bar pins to the bottom with a flexible spacer above it.

## 6. Data, Media & Interactive States

- **Bars**: equal-width columns with 8pt radius and a 2pt ink stroke. Past days lilac, today tomato, future cream. Mono value above, day letter below; today's letter sits on an ink disc in cream.
- **Deltas**: a lime pill with an up-right arrow and the change, followed by a caption. No red or green semantics.
- **Streak**: seven 22×28pt outlined cells, lime when done and cream when not.
- **Countdown**: the ring drains clockwise from 12 o'clock; the same hours value repeats in mono on the primary button.
- **Pressed**: the tile moves by (4, 5) to cover its shadow. No opacity change.
- **Selected**: a lime fill, never a tint or glow.
- **Media**: no photos or network images; portraits are built from shapes and SF Symbols.

## 7. Do's & Don'ts

**Do**
- Give each tile a single job: one figure, one quote, one gauge or one action.
- Keep the stroke at 2.5pt and the shadow at (4, 5) on every tile so the set reads as one object.
- Put a mono eyebrow on any tile whose content is not self-explanatory.

**Don't**
- Don't blur, fade or tint the shadow; it is always solid ink.
- Don't use gradients, glass materials or photographic images.
- Don't place two tomato tiles next to each other, or more than one tomato action on a screen.
- Don't nest a brick inside a brick; inside a tile use pills, which have a stroke but no shadow.
- Don't use system `List`, `Form` or a standard navigation bar.
