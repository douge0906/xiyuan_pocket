---
version: alpha
name: Stompbox Gig
description: "A loud, gig-poster iOS style for music practice: cream newsprint canvas, pitch-black 3pt outlines with hard offset shadows, flat poster colours (cobalt, tomato, yellow, pink, green), compressed black headlines stacked like a concert bill, monospaced ticket-stub metadata, tilted sticker labels, and skill cards drawn as guitar effect pedals with little black knobs and a steel footswitch."
colors:
  primary: "#111111"
  accent: "#FFD21F"
  light:
    canvas: "#F4F0E4"
    surface: "#FFFFFF"
    ink: "#111111"
    secondary: "#5A574F"
    cobalt: "#2743E8"
    tomato: "#FF5A36"
    yellow: "#FFD21F"
    pink: "#FF8FC7"
    green: "#16C27A"
    steel: "#D9D9D9"
    on-ink: "#F4F0E4"
typography:
  bill: { fontFamily: SF Pro Compressed, fontSize: 54px, fontWeight: 900, lineHeight: 0.9, letterSpacing: 0px }
  screen-title: { fontFamily: SF Pro Compressed, fontSize: 50px, fontWeight: 900, lineHeight: 0.92 }
  figure: { fontFamily: SF Pro Compressed, fontSize: 40px, fontWeight: 900, lineHeight: 1.0 }
  row-number: { fontFamily: SF Pro Compressed, fontSize: 26px, fontWeight: 900, lineHeight: 1.0 }
  action: { fontFamily: SF Pro Compressed, fontSize: 22px, fontWeight: 900, lineHeight: 1.0 }
  section: { fontFamily: SF Pro Expanded, fontSize: 12px, fontWeight: 900, lineHeight: 1.2 }
  sticker: { fontFamily: SF Pro Condensed Italic, fontSize: 17px, fontWeight: 900, lineHeight: 1.0 }
  row-title: { fontFamily: SF Pro, fontSize: 15px, fontWeight: 800, lineHeight: 1.2 }
  stub: { fontFamily: SF Mono, fontSize: 10px, fontWeight: 700, lineHeight: 1.2 }
rounded:
  box: 0px
  sticker: 0px
  footswitch: 5px
  pedal: 10px
  amp: 10px
  knob: 9999px
spacing:
  margin: 18px
  block-gap: 14px
  box-padding: 12px
  poster-padding: 16px
  pedal-gap: 12px
  border: 3px
  border-small: 2px
  shadow-offset: 5px
  poster-shadow-offset: 6px
  bar-height: 50px
---

# Design System: Stompbox Gig (iOS)

All dimensions are iOS points (front matter writes `px`; 1px = 1pt). Reference device: iPhone 17 Pro, 402pt wide. Light mode only.

## 1. Visual Theme & Atmosphere

Stompbox Gig treats every practice session as a headline show. The screen is a wall of gig posters pasted on cream newsprint (`#F4F0E4`): flat poster colours, pitch-black outlines, and shadows that are not shadows at all but a solid black copy of the shape pushed 5pt down and right. Nothing blurs or glows.

Two signature objects carry the identity. The **tilted sticker** is a small flat rectangle in green, yellow or pink, with condensed italic black lettering, a 2.5pt border and a 4pt hard shadow, rotated between −6° and +7° as if slapped onto the poster by hand. The **effect pedal** is how skills and settings are drawn: a 10pt-radius coloured box with three little black knobs on top, an LED and a monospaced status, a compressed name, and a steel footswitch at the bottom. Progress is told by where the knobs point.

Type is a concert bill. Headlines are SF Pro Compressed Black, all caps, stacked tight with negative line spacing; section labels are Expanded Black; all metadata is monospaced caps separated by middle dots, like a ticket stub.

**Key Characteristics:**
- Cream canvas `#F4F0E4`; white `#FFFFFF` list surfaces; ink `#111111` for every outline
- 3pt black borders on boxes, 2pt on small tags; square corners except pedals and the amp (10pt)
- Hard offset shadow: same shape, solid `#111111`, offset 5pt (6pt for posters), zero blur
- Poster hero: cobalt or yellow field, compressed 50–54pt headline, concentric circle graphic bleeding off the corner
- Tilted sticker labels (−6° to +7°), one or two per screen, never level
- Pedal cards with three black knobs, LED, name and steel footswitch

## 2. Color Palette & Roles

### Ink & surfaces
- **Ink** `#111111`: all borders, hard shadows, headlines on light fields, slab headers, the primary action slab, knobs.
- **Canvas** `#F4F0E4`: the only screen background; also the text colour on ink slabs.
- **Surface** `#FFFFFF`: list rows, inactive tab squares, chips.
- **Secondary** `#5A574F`: monospaced sub-lines and locked content only.
- **Steel** `#D9D9D9`: footswitches and locked tags.

### Poster colours
- **Cobalt** `#2743E8`: the main poster field and the tiny eyebrow above screen titles.
- **Tomato** `#FF5A36`: the "hard / now / tonight" colour — hard songs, today's bar, the playhead, the riff pedal.
- **Yellow** `#FFD21F`: the action colour — label on black slabs, medium songs, play tags, default chart bars.
- **Pink** `#FF8FC7`: voice content and secondary stickers.
- **Green** `#16C27A`: done, on, passed — LEDs, checkmark tags, the "live feedback" sticker.

Colours are always flat fills at 100% opacity; no gradients, no tints. Text on cobalt is white or yellow; text on every other poster colour is ink. Ink on Canvas is 16.6:1; Secondary on Surface is 7.1:1.

## 3. Typography & Hierarchy

| Role | Font | Size | Weight | Use |
|---|---|---|---|---|
| Bill | SF Pro Compressed | 54pt | 900 | Poster headline, 2–3 stacked lines, −6pt line gap |
| Screen title | SF Pro Compressed | 50pt | 900 | "PICK YOUR SET", "TOUR REPORT" |
| Figure | SF Pro Compressed | 40pt | 900 | Stat tile numerals |
| Row number | SF Pro Compressed | 26pt | 900 | "01", "02" in setlists; dial readouts |
| Action | SF Pro Compressed | 22pt | 900 | Slab buttons, pedal names |
| Brand / Section | SF Pro Expanded | 14 / 12pt | 900 | Wordmark, block labels, slab headers |
| Sticker | SF Pro Condensed Italic | 12–17pt | 900 | Tilted sticker text |
| Row title | SF Pro | 15pt | 800 | Song names (the only mixed-case text) |
| Stub | SF Mono | 9–11pt | 700 | All metadata, caps, joined by " · " |

Principles: everything shouts in caps except song titles. Width does the hierarchy — compressed for big, expanded for small labels, mono for facts. The last line of a poster headline changes colour (yellow on cobalt, cobalt on yellow).

## 4. Component & Surface Craft

- **Poster**: full-width rectangle, flat colour, 3pt border, 6pt hard shadow. Mono eyebrow, stacked compressed headline at 16pt padding, a 150–190pt concentric circle (two colours, 3pt rings, black glyph tilted −12°) clipped at the bottom-right corner, and one sticker bottom-left. The circle must clear the headline and any stub text beside the sticker — keep that stub to two terms. The feed ticket stacks its title in two compressed 46pt lines (white, then yellow).
- **Sticker**: flat fill, 2.5pt border, 4pt shadow, padding 0.7×/0.4× font size, rotated. Used for claims and badges, never for navigation.
- **Pedal card**: 10pt radius, 3pt border, 5pt shadow, 10pt padding. Top row: three 20pt black knobs with a 2.5pt white pointer. Then a 9pt LED (green = on, 25% ink = off) with mono status, a compressed 22pt name, and a 22pt steel footswitch with a black dot. Three per row, 12pt apart.
- **Setlist box**: black slab header (expanded label left, mono count right, canvas text), white rows with 12pt/8pt padding, 2pt black rules, whole box bordered 3pt with a 5pt shadow. Row = compressed number, heavy title + mono sub-line, 30pt square tag (check, play or lock).
- **Amp panel**: the one inverted surface — black, 10pt radius, three 46pt coloured knobs with 11 tick marks that light yellow up to the value, canvas-coloured readouts.
- **Bottom bar**: 50pt tall, 10pt gaps; the active item stretches into a black slab with icon + yellow label, the rest are white 3pt-outlined squares. Detail screens replace it with a slab CTA plus two utility squares.

## 5. Layout, Spacing & Rhythm

- Screen margin 18pt; blocks stack with a 14pt gap; every screen fits one viewport with the poster or chart absorbing spare height.
- Any shadowed block gets trailing padding equal to its shadow offset so the shadow lands on the margin line.
- Order is always: header → poster or title → pedals / tiles → boxed list → bottom bar.

## 6. Data, Media & Interactive States

- **Bars**: flat yellow columns with a 2.5pt black border, value in mono above, weekday below; today is tomato with its weekday in a black chip; a rest day is a dashed outline stub labelled "OFF". Bar height scales to the chart's available height (tallest value fills it, minus 44pt for labels) so the plot never leaves dead space. No gridlines, no axes.
- **Knobs as meters**: pointer sweeps −135° to +135°; the number sits beside the knob in compressed type. Use for skill dimensions, never for time series.
- **Riff tab**: six black string lines on white, 3pt bar lines, square note tags with the fret number — green played, tomato current, yellow upcoming — and a 4pt tomato playhead.
- **Status tags**: green + check = cleared, yellow/tomato + play = available (colour = difficulty), steel + lock = locked on a canvas-coloured row with secondary text. Cleared titles on the cover are struck through.
- **Selected**: invert to an ink fill with yellow text (filter chips, tabs). **Pressed**: the element moves 5pt into its shadow. No opacity changes, no blur.

## 7. Do's & Don'ts

**Do**
- Give every box a black border and every hero block a hard offset shadow.
- Tilt every sticker, and keep it to one or two per screen.
- Draw skills, rigs and settings as pedals with knobs.
- Write metadata as mono caps joined with " · ".

**Don't**
- Don't use blur, gradients, transparency tints or soft shadows anywhere.
- Don't round list boxes, posters, stickers or tabs — only pedals, the amp and knobs are rounded.
- Don't set headlines in mixed case or regular width.
- Don't use system `List`, navigation bars or the standard tab bar.
- Don't introduce a sixth poster colour, photographs, or real artist and brand names.
