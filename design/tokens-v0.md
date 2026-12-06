# Design tokens v0 — canonical input for `tokens.json`

Source: ChatGPT's alignment review (30 Nov 2026), decision D14. Contrast checked by Claude (WCAG 2.x).

## Colour

| Token | Porcelain (light) | Obsidian (dark) |
|---|---|---|
| background | #F5F5F7 | #171719 |
| surface | #FFFFFF | #252527 |
| surface-secondary | #ECECEF | #303033 |
| text-primary | #1D1D1F | #F5F5F7 |
| text-secondary | #68686D | #A1A1A6 |
| border (decorative dividers only) | #DCDCE0 | #39393D |
| accent | #465B50 | #A8B9AB |
| control-border | *to be defined — ≥ 3 : 1 against adjacent surface* | *to be defined* |
| focus-ring | *to be defined — ≥ 3 : 1 against adjacent surface* | *to be defined* |

## Contrast results

| Pair | Ratio |
|---|---|
| text-primary on background (light) | 15.5 : 1 |
| text-secondary on surface-secondary (light, lowest) | 4.7 : 1 |
| accent on background (light) | 6.7 : 1 |
| white on accent (light buttons) | 7.3 : 1 |
| text-primary on background (dark) | 16.4 : 1 |
| text-secondary on surface-secondary (dark, lowest) | 5.1 : 1 |
| accent on background (dark) | 8.7 : 1 |
| border on surfaces | 1.1–1.6 : 1 — decorative only |

## Other properties

| Property | Value |
|---|---|
| Interface font | Inter |
| Code font | JetBrains Mono |
| Spacing | 4-point base grid |
| Radius | buttons 10 px · panels 12 px · windows 14 px |
| Borders | 1 px |
| Transparency | restrained, configurable, adaptive on battery |
| Motion | subtle, GPU-accelerated where supported; reduced motion supported |
| Themes | light, dark, adaptive |
| Accessibility target | WCAG 2.2 AA |
