# design/ — owned by ChatGPT

Planned contents (decision D17):

```
tokens.json  brand/  logos/  icons/  wallpapers/  boot-splash/  components/
desktop/  mobile/  tablet/  applications/  prototypes/  accessibility/  concepts/
```

- Claude implements only from files approved here.
- `concepts/` holds illustrative boards; they are not specifications.
- Every colour pair used for text must meet WCAG 2.2 AA; controls and focus rings 3 : 1.

## glass-tokens.json — Novrin Glass (R39)

The single source for the Novrin Glass look, shared by the OS and the Novrin apps.

- `colourStyles`: navy, violet, emerald, ember (all dark). `backdrop` is b1, b2, b3 (165deg
  gradient, stops 0, 48 %, 100 %); `accent` is g1, g2, g3 (135deg); `highlight` is the light
  highlight and overline text; `glowLeft` / `glowRight` are the wallpaper's two soft glows.
- `motionStyles`: fluid (default), calm, snappy, minimal: easing, layout and hover durations, and
  KWin's AnimationDurationFactor.
- `text`, `glass` (frosted fill and border), `radius` (window, popup/card, button, row).

Motion styles reach the desktop through `novrin-quick motion <style>` (the Control Centre's Motion
pills, R39-3): it sets Plasma's animation speed (kdeglobals `AnimationDurationFactor`, the style's
`kwinAnimationDurationFactor`) and the KWin effects, and records the choice in
`~/.config/novrinrc` `[Motion] Style` (missing means fluid). Novrin apps and plasmoids read that key
plus the platform animation factor; the plasmoids' `Kirigami.Units` durations already follow the
factor. Minimal means fades only, and so do a factor of 0 (Instant) and reduced motion.

Generated from it: `desktop/shell/runtime/color-schemes/NovrinGlass*.colors`
(`desktop/shell/runtime/tools/make-glass-schemes.py`) and the `NovrinGlass*` wallpapers
(`tools/make-glass-wallpapers.py`). Change a colour here, rerun both, and commit the output.
