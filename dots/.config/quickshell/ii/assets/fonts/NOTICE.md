# Velora Session Symbols

Copyright 2026 Google LLC. All Rights Reserved. Licensed under Apache-2.0;
see the accompanying `LICENSE` (not the shell's GPL license).

This **modified** 12.3 KiB subset of Material Symbols Rounded contains the five
40 px session-menu icons, preserving the existing eleven fill steps and requested
400→600 weight continuum instead of Qt's previous named-weight snapping.
It is loaded privately, not installed as a replacement system font.

Source: [google/material-design-icons](https://github.com/google/material-design-icons/tree/10ecc14790612ca8fd164e3f4ffe9c16fc50d5b7),
`variablefont/MaterialSymbolsRounded[FILL,GRAD,opsz,wght].ttf`.
Source SHA-256: `7e74e36533ccee12c2b81e75bfcf3ccf123d3bb7e7e46d65d94445f23db0c97c`.

## Why a compatibility asset?

In the tested Qt 6.12.1, explicit variable axes reach FreeType but not HarfBuzz's
feature-variation selection. At FILL=1, Material Symbols requires an `rclt`
FeatureVariation selecting separately drawn `.fill` glyphs. Without it, the base
lock and moon construction leaves thin internal gaps. This is not a stalled
animation or corrupt download. See [upstream discussion #2054](https://github.com/google/material-design-icons/issues/2054).

Independently, Qt's curve/distance-field glyph processing mishandles the variable
font's degenerate/coincident and overlapping contours: outlined locks acquire a
left-edge notch and intermediate fills acquire spurs. Changing one icon's `opsz`
only masks one state; increasing texture resolution does not repair its geometry.

The generator resolves **all axes and shaping substitutions first**, then removes
zero-area contours and overlaps from each static state. The resulting font has
ordinary `liga`/`salt` substitutions and no variable tables. It works with the
cheaper distance-field renderer, preserves the existing fill animation, and adds
no runtime font processing, layers, timers or native dependencies.

## Reproduce

Development dependencies only:

```sh
python -m venv /tmp/velora-session-font
/tmp/velora-session-font/bin/pip install fonttools==4.69.1 skia-pathops==0.9.2
/tmp/velora-session-font/bin/python scripts/build_session_symbols.py /path/to/MaterialSymbolsRounded.ttf
```

Generated SHA-256:
`492e3b82b80457c61d3e8d552ec68284ac47b1446cbed4754812209d585879fc`.

No contours are hand-edited. Axes are opsz=40, GRAD=0, FILL=step/10 and
wght=400+20*step, matching the menu's existing 0.1 fill quantization and weight
range. At the filled endpoint, the generator applies the font's own required
`.fill` substitution before normalizing. Private-use mappings allow tests to
verify every ligature/alternate state without relying on the variable shaper.

This is scoped to the fixed-size session menu, not a general replacement for
MaterialSymbol or arbitrary icon sizes. It can be removed once the upstream
variable-shaping and GPU contour defects are fixed and regression-tested.
