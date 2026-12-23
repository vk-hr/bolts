# 7. C libraries for text and keyboard

**Decided 2026-12-23.**

HarfBuzz shapes text, FreeType draws glyphs, Fontconfig finds fonts, FriBidi orders text that runs in both directions and xkbcommon interprets keymaps.

**Why:** they carry decades of rules for scripts, fonts and layouts. A rewrite would take months and fail for many languages.

**Limits:** the first three are used only through upstream's `text_linux.c`. xkbcommon is used only by our `xkb` package. Neither appears in another package's API.
