// Which fonts a text needs, its direction and its glyphs (shape_linux.c): the one shaper behind both
// drawing (text_linux.c) and measuring (wgpu_linux.c).
#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <hb.h>

// One glyph with its advance and offsets in pixels.
typedef struct {
    uint32_t gid;
    uint32_t cluster; // byte offset of the text it draws
    float    adv, dx, dy;
    uint16_t font;    // 0 is the run's own face, others are for ui_fallback_file
    uint8_t  level;   // UAX #9 embedding level, odd for right to left
} UiGlyph;

// Shapes one paragraph. fc_weight and px_q4 (pixel size in quarter pixels) choose and size the fonts
// that stand in for what 'own' lacks. Writes up to cap glyphs in the order of the text, answers how
// many, and through *width_px the advance of all of them. *rtl is the paragraph's own direction.
uint32_t ui_shape(hb_font_t *own, int fc_weight, uint32_t px_q4, const uint8_t *s, uint32_t len,
                  UiGlyph *out, uint32_t cap, float *width_px, bool *rtl);
// The order in which a line of ui_shape's glyphs is drawn, from left to right (UAX #9, L2).
void     ui_visual_order(const UiGlyph *line, uint32_t n, uint32_t *order);
// The file of a UiGlyph.font other than 0. The path stays valid.
bool     ui_fallback_file(uint16_t font, const char **path, int *index);
