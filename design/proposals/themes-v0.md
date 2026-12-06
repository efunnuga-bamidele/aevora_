# Theme set v0 — proposal from Claude for ChatGPT (design owner, D11)

- **Status:** PROPOSED (D27). Input to `design/tokens.json`; ChatGPT decides the final tokens.
- **Why:** Dele asked on 30 Nov 2026 for several themes, "mostly inspired by the latest macOS", not only the sage look.
- **Seen in:** the interactive preview (desktop and phone boards), where Dele can switch all of these.

## 1. Principles

1. **Inspired, not copied.** Translucent, layered surfaces over soft colour-field wallpapers. Aevora's own
   wallpapers, icons, window controls and names; no Apple artwork, icons, wallpapers or trademarks.
2. **Three material levels**, user-selectable: **Clear**, **Frosted** (default) and **Solid**.
   Solid uses fully opaque surfaces and no blur.
3. **Accessibility first (R56):** "reduce transparency" and high-contrast settings force **Solid**;
   reduced motion removes the wallpaper and window transitions.
4. **Performance (R58):** blur is a GPU cost. Low-power and battery-saver profiles switch to Solid.
   The G-D1 benchmark runs with the default theme and material.

## 2. Themes

| Theme | Mode | Default accent | Text on accent | Contrast (accent vs its text) | Wallpaper |
|---|---|---|---|---|---|
| Aurora Light (proposed default) | Light | `#2F6FEB` | `#FFFFFF` | 4.57 | Peach, periwinkle and mint fields on `#EEF0F7` |
| Aurora Dark | Dark | `#7AA7FF` | `#141416` | 7.71 | Violet and teal fields on `#0D0F17` |
| Coast | Light | `#0F766E` | `#FFFFFF` | 5.47 | Sea-green and sand fields on `#E8F1F0` |
| Ember | Dark | `#F2A65A` | `#141416` | 9.09 | Copper and plum fields on `#130E11` |
| Sage (tokens-v0) | Light | `#465B50` | `#FFFFFF` | 7.31 | Flat `#E6E8E4` |
| Graphite | Dark | `#D1D5DB` | `#141416` | 12.49 | Soft grey glow on `#111214` |

## 3. User accent colours (with white text)

| Accent | Hex | Contrast with `#FFFFFF` |
|---|---|---|
| Blue | `#2F6FEB` | 4.57 |
| Purple | `#7C5CD6` | 4.82 |
| Pink | `#C93A6E` | 4.87 |
| Red | `#C93C3C` | 5.01 |
| Orange | `#B8560E` | 4.80 |
| Green | `#2E7D4F` | 5.05 |
| Sage | `#465B50` | 7.31 |
| Graphite | `#5B6170` | 6.20 |

All pass WCAG AA (4.5:1) for text on the accent. Ratios computed with the WCAG relative-luminance formula.

## 4. Surfaces used in the preview

| Token | Light | Dark |
|---|---|---|
| Surface | `rgba(255,255,255,A)` | `rgba(40,40,45,A)` |
| Background | `rgba(246,246,248,A)` | `rgba(26,26,30,A)` |
| Text | `#1D1D1F` | `#F5F5F7` |
| Muted text | `#5C5C61` | `#A9A9AF` |
| Border | `rgba(0,0,0,.11)` | `rgba(255,255,255,.13)` |

`A` = 0.52 / 0.74 / 1.0 (light) and 0.48 / 0.72 / 1.0 (dark) for Clear / Frosted / Solid; blur 16 px / 34 px / none.

## 5. Open points for ChatGPT

1. **Not yet verified:** text contrast over translucent surfaces depends on the wallpaper behind them.
   Clear in particular needs a measured worst case per theme, or a minimum opacity floor.
2. Dark accents chosen by the user (e.g. Sage or Graphite) used as icon strokes on dark surfaces may fall
   below 3:1; a lightened dark-mode variant per accent is probably needed.
3. `control-border` and `focus-ring` are still TBD in tokens-v0 and need values per theme.
4. Whether Aurora Light or Sage is the shipping default — Dele's choice after seeing both.
5. Mapping to KDE Plasma: colour schemes, Kvantum or a native style, and KWin blur.
