# design/ — owned by ChatGPT

Planned contents (decision D17):

```
tokens.json  brand/  logos/  icons/  wallpapers/  boot-splash/  components/
desktop/  mobile/  tablet/  applications/  prototypes/  accessibility/  concepts/
```

- Claude implements only from files approved here.
- `concepts/` holds illustrative boards; they are not specifications.
- Every colour pair used for text must meet WCAG 2.2 AA; controls and focus rings 3 : 1.

## glass-tokens.json — Novrin Glass (R38)

The single source for the Novrin Glass look, shared by the OS and the Novrin apps.

- `colourStyles`: navy, violet, emerald, ember (all dark). `backdrop` is b1, b2, b3 (165deg
  gradient, stops 0, 48 %, 100 %); `accent` is g1, g2, g3 (135deg); `highlight` is the light
  highlight and overline text; `glowLeft` / `glowRight` are the wallpaper's two soft glows.
- `motionStyles`: fluid (default), calm, snappy, minimal: easing, layout and hover durations, and
  KWin's AnimationDurationFactor.
- `text`, `glass` (frosted fill and border), `radius` (window, popup/card, button, row).

Generated from it: `desktop/shell/runtime/color-schemes/NovrinGlass*.colors`
(`desktop/shell/runtime/tools/make-glass-schemes.py`) and the `NovrinGlass*` wallpapers
(`tools/make-glass-wallpapers.py`). Change a colour here, rerun both, and commit the output.
