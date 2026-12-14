---
version: alpha
name: Stub Club
description: "A paper-collage social style for community rooms: warm newsprint canvas, heavy black serif headlines with one tomato italic word, typewriter mono labels, and every live room drawn as a saturated ticket stub with punched notches, a dashed tear line, an ADMIT count and a barcode. Everything is flat ink-outlined paper, slightly tilted, never shadowed."
colors:
  primary: "#1D1A16"
  accent: "#E4472B"
  light:
    canvas: "#F3ECDD"
    canvas-deep: "#E8DEC8"
    surface: "#FFFFFF"
    ink: "#1D1A16"
    secondary: "#7A6F5F"
    tomato: "#E4472B"
    mustard: "#F2B632"
    cobalt: "#2947C8"
    moss: "#2F6B4F"
    pink: "#F4A9B8"
    on-tomato: "#F3ECDD"
    on-cobalt: "#F3ECDD"
    on-moss: "#F3ECDD"
    on-mustard: "#1D1A16"
    on-pink: "#1D1A16"
typography:
  poster: { fontFamily: New York, fontSize: 84px, fontWeight: 900, lineHeight: 0.9, letterSpacing: 0px }
  display: { fontFamily: New York, fontSize: 46px, fontWeight: 900, lineHeight: 0.95, letterSpacing: 0px }
  figure: { fontFamily: New York, fontSize: 54px, fontWeight: 900, lineHeight: 1.0 }
  stub-figure: { fontFamily: New York, fontSize: 34px, fontWeight: 900, lineHeight: 1.0 }
  ticket-title: { fontFamily: New York, fontSize: 25px, fontWeight: 900, lineHeight: 1.1 }
  row-title: { fontFamily: New York, fontSize: 16px, fontWeight: 700, lineHeight: 1.25 }
  body: { fontFamily: New York, fontSize: 16px, fontWeight: 400, lineHeight: 1.35 }
  aside: { fontFamily: New York Italic, fontSize: 13px, fontWeight: 500, lineHeight: 1.3 }
  eyebrow: { fontFamily: SF Mono, fontSize: 11px, fontWeight: 900, lineHeight: 1.0, letterSpacing: 2.5px }
  label: { fontFamily: SF Mono, fontSize: 10px, fontWeight: 700, lineHeight: 1.0, letterSpacing: 1.2px }
  micro: { fontFamily: SF Mono, fontSize: 8px, fontWeight: 700, lineHeight: 1.0, letterSpacing: 1.5px }
  tab: { fontFamily: New York, fontSize: 14px, fontWeight: 700, lineHeight: 1.0 }
rounded:
  ticket: 14px
  notch: 9px
  tile: 14px
  badge: 10px
  cta: 18px
  tab-bar: 22px
  pill: 9999px
spacing:
  margin: 20px
  section-gap: 20px
  ticket-gap: 14px
  ticket-padding: 18px
  stub-width: 87px
  outline: 1.5px
  masthead-rule: 2px
  tab-item-height: 42px
  bottom-inset: 120px
---

# Design System: Stub Club (iOS)

All dimensions are iOS points (front matter writes `px`; 1px = 1pt). Reference device: iPhone 17 Pro, 402pt wide. Light mode only.

## 1. Visual Theme & Atmosphere

Stub Club looks like the corkboard by the door of a small venue: a sheet of warm newsprint (`#F3ECDD`) with tonight's tickets pinned on it slightly crooked. Group chat and voice rooms are not rows in a sidebar; each one is an **admission ticket**. Joining a room is tearing a stub, and your history is the book of stubs you kept.

The signature object is **the ticket stub card**: a saturated flat slab (tomato, mustard or cobalt) with a 1.5pt ink outline, 14pt corners, two 9pt half-circle punch notches top and bottom, a dashed tear line between them, and an 87pt stub on the right carrying `ADMIT`, a fat serif head-count, `INSIDE` and a barcode. Each ticket is rotated between −1.2° and +0.8° so the stack feels hand-placed.

Type has three voices. A **black-weight serif** (New York 900) shouts headlines like a gig poster, always two lines with the second in tomato italic and a full stop. A **typewriter mono** in tracked capitals does all the labelling, like print on a ticket roll. A **serif italic** in warm grey whispers the asides ("3 doors open").

**Key Characteristics:**
- Ticket cards with punch notches, dashed tear line, ADMIT stub and barcode
- Two-line serif headline: ink roman over tomato italic, ending in a period
- Mono masthead above a 2pt ink rule on every screen, like a newspaper folio
- Solid ink floating tab bar with a mustard capsule for the active tab

## 2. Color Palette & Roles

### Paper & ink
- **Canvas** `#F3ECDD`: the only background; also the text colour on tomato, cobalt and moss.
- **Canvas Deep** `#E8DEC8`: 1.5pt row separators, resting chart bars.
- **Surface** `#FFFFFF`: only for small paper objects (a face chip, the punch card). Never a page.
- **Ink** `#1D1A16`: headlines, outlines, rules, the tab bar and primary button fill.
- **Secondary** `#7A6F5F`: italic asides, timestamps, masthead meta.

### Ticket colours
- **Tomato** `#E4472B`: the accent. Italic headline word, stamp, unread dot, live/speaking state, the "tonight" bar, and voice-room tickets.
- **Mustard** `#F2B632`: table/game tickets, active tab capsule, the primary action capsule on ink.
- **Cobalt** `#2947C8`: text-room tickets, one stat tile.
- **Moss** `#2F6B4F`: a club badge, the best past day in a chart.
- **Pink** `#F4A9B8`: face chips, a club badge, soft stat tile.

Pairing rule: paper text on tomato, cobalt and moss; ink text on mustard and pink. Ticket colours are assigned by room type or club identity, never by status. Ink on Canvas is 14.6:1; Secondary on Canvas is 4.2:1 and reserved for metadata.

## 3. Typography & Hierarchy

| Role | Font | Size | Weight | Tracking | Use |
|---|---|---|---|---|---|
| Poster | New York | 84pt | 900 | 0 | Cover wordmark only |
| Display | New York | 46pt | 900 | 0 | Screen headline, line 2 italic tomato |
| Stub Figure | New York | 34–40pt | 900 | 0 | Head-count on a stub |
| Ticket Title | New York | 25pt | 900 | 0 | Room name, one line, scales to 0.7 |
| Row Title | New York | 16pt | 700 | 0 | Names in letters and rankings |
| Aside | New York Italic | 12–14pt | 500 | 0 | Quotes, section notes |
| Eyebrow | SF Mono | 11pt | 900 | +2.5 | Section heads, masthead name |
| Label | SF Mono | 10pt | 700 | +1.2 | Club name, room kind, sender |
| Micro | SF Mono | 8–9pt | 700 | +1.5–2 | ADMIT / INSIDE, stamp caption |
| Tab | New York | 14pt | 700 | 0 | Active tab label, single line |

Principles: serif speaks, mono labels. Mono is always uppercase; serif is sentence case. No sans-serif appears anywhere. Numbers on stubs are zero-padded to two digits (`07`).

## 4. Component & Surface Craft

- **Ticket card**: fill + 1.5pt ink outline using the same notched shape. Body padding 18pt leading, 16pt vertical. Rows: icon + mono club label at 75% opacity; serif title; italic one-liner at 85%; overlapping 28pt face chips (−8pt) followed by a mono `KIND · STATE`. Then a 1.5pt dashed tear line (dash 4/5, 14pt inset) and the 86pt stub.
- **Face chip**: circle with a serif initial, flat pastel fill, 1.5pt ink ring. 28pt in tickets, 36–42pt in rows, 52pt at the table.
- **Club badge**: 52pt rounded square (10pt radius), two-letter serif code, tilted ±3°; a 12pt ink dot with a paper ring marks activity. The "add" badge is dashed and empty. In the club row, badges spread edge to edge with equal flexible gaps (min 6pt) so the row never exceeds the screen margins.
- **Stamp**: 74–84pt circle, 2pt tomato dashed stroke (3/3), italic serif figure over a 7pt mono caption, rotated.
- **Section rule**: mono eyebrow, dotted ink leader (2/3), italic grey note right-aligned.
- **Tab bar**: floating ink slab, 22pt radius, 20pt side margins, 8pt padding. Active item is a mustard capsule with icon and a one-line serif label (fixed size, never wraps); other items are icon-only in paper at 70%.

## 5. Layout, Spacing & Rhythm

- Screen margin 20pt; a uniform 20pt gap between sections; 14pt between tickets.
- Fixed screen order: masthead, two-line headline with a stamp bottom-right, then content under section rules.
- Tickets and tiles may tilt up to 1.2°; badges up to 3°; the cover fan up to 4° with −10pt overlap, so every ticket title and stub figure stays readable. Text rows and rules never tilt.
- Bottom content inset of at least 120pt so nothing hides under the floating bar.

## 6. Data, Media & Interactive States

- **Week bars**: seven rounded columns (6pt radius) with ink outline; resting fill Canvas Deep, best day moss, tonight tomato, empty day canvas. Serif value above, mono day below. No axes or gridlines.
- **Rankings**: italic tomato rank, club badge, name and italic note, a dotted leader, then a serif count over a mono `STUBS`, like a menu price.
- **Punch card**: ten 24pt circles on a white strip; punched = solid ink with a mustard star, remaining = dashed outline.
- **Voice states**: speaking = tomato dashed ring around the face plus five tomato level bars; muted = small ink mic-slash chip; quiet = grey mono label.
- **Unread**: 20pt tomato circle with a paper mono digit. **Selected**: mustard fill. **Pressed**: remove the tilt and scale to 0.98.

## 7. Do's & Don'ts

**Do**
- Draw every joinable room as a ticket with notches, tear line and stub.
- Outline every coloured object in 1.5pt ink.
- End each headline with a tomato italic word and a period.

**Don't**
- Don't use shadows, gradients, blurs or glass.
- Don't use a sans-serif face or system grouped lists.
- Don't use tomato for a full-width button; actions are ink or mustard.
- Don't let the active tab label wrap, and don't tilt body text or rules.
- Don't use photos or remote images; initials and letter codes only.
