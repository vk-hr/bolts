// Text shaping for ui on Linux (pkg/ui/linux/shape_linux.c): FriBidi finds the direction of each
// part, Fontconfig a font for what the run's own face lacks, and HarfBuzz the glyphs.
//
// Choices depend only on the word a character is in, because layout measures word by word.
#define _POSIX_C_SOURCE 200809L
#include "ui_linux.h"
#if UI_LINUX_HAS_TEXT
UI_LINUX_DEP_LIB("harfbuzz");
UI_LINUX_DEP_LIB("fontconfig");
UI_LINUX_DEP_LIB("fribidi");
#include "shape_linux.h"
#include "../ui_ime.h"
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <fontconfig/fontconfig.h>
#include <fribidi/fribidi.h>
#include <hb-ot.h>

#define FALLBACK_CAP 1024u
// Faces kept open: each maps its file and holds HarfBuzz's tables for it.
#define OPEN_CAP     32u

// What a word is written in, as far as it decides between fonts. Chinese, Japanese and Korean share
// characters that look different in each.
typedef enum { WORD_ANY, WORD_HAN, WORD_JAPANESE, WORD_KOREAN, WORD_EMOJI, WORD_KINDS } WordKind;

typedef struct {
    FcFontSet *fonts; // in the order to try them
    FcCharSet *chars; // what any of them has
    bool       sorted;
} FontOrder;

typedef struct {
    const FcPattern *file;
    hb_font_t       *hb;
    uint32_t         px_q4;
    uint64_t         last_use;
} Fallback;

// Shared by every window. Fontconfig is asked once for each kind of word and weight, and its answer
// is kept for as long as the process runs.
static pthread_mutex_t g_mu = PTHREAD_MUTEX_INITIALIZER;
static FontOrder       g_orders[WORD_KINDS][4];
static Fallback        g_fallbacks[FALLBACK_CAP];
static uint32_t        g_fallback_count = 1; // 0 means the run's own face
static uint64_t        g_clock;
static hb_buffer_t    *g_buf;

typedef struct {
    uint32_t    cp;
    uint32_t    at; // byte offset
    hb_script_t script;
    uint16_t    font;
    uint8_t     kind;
    int8_t      level;
} Char;

static bool is_cjk(const char *lang) {
    return strncmp(lang, "zh", 2) == 0 || strncmp(lang, "ja", 2) == 0 || strncmp(lang, "ko", 2) == 0;
}

// The language of characters that Chinese, Japanese and Korean share: the first of the three that
// the user reads, else Chinese, since Japanese and Korean mostly give themselves away.
static const char *han_language(void) {
    static char lang[16];
    if (lang[0]) return lang;
    const char *all = getenv("LANGUAGE");
    for (const char *p = all; p && *p && !lang[0]; p += strcspn(p, ":"), p += *p == ':') {
        size_t n = strcspn(p, ":.");
        if (!is_cjk(p) || n >= sizeof(lang)) continue;
        for (size_t i = 0; i < n; i++) lang[i] = p[i] == '_' ? '-' : p[i];
    }
    FcStrSet *langs = lang[0] ? NULL : FcGetDefaultLangs();
    FcStrList *list = langs ? FcStrListCreate(langs) : NULL;
    for (FcChar8 *l; list && !lang[0] && (l = FcStrListNext(list));) {
        if (is_cjk((const char *)l) && strlen((const char *)l) < sizeof(lang)) strcpy(lang, (const char *)l);
    }
    if (list) FcStrListDone(list);
    if (langs) FcStrSetDestroy(langs);
    if (!lang[0]) strcpy(lang, "zh-cn");
    return lang;
}

static const char *kind_language(WordKind kind) {
    return kind == WORD_HAN ? han_language() : (kind == WORD_JAPANESE ? "ja" : (kind == WORD_KOREAN ? "ko" : NULL));
}

static const FontOrder *font_order(WordKind kind, int weight) {
    static const int weights[4] = { FC_WEIGHT_REGULAR, FC_WEIGHT_MEDIUM, FC_WEIGHT_SEMIBOLD, FC_WEIGHT_BOLD };
    uint32_t w = 0;
    while (w < 3u && weights[w] < weight) w++;
    if (kind == WORD_EMOJI) w = 0;
    FontOrder *o = &g_orders[kind][w];
    if (o->sorted) return o;
    o->sorted = true;
    FcPattern *pat = FcPatternCreate();
    if (!pat) return o;
    FcPatternAddString(pat, FC_FAMILY, (const FcChar8 *)(kind == WORD_EMOJI ? "emoji" : "sans-serif"));
    FcPatternAddInteger(pat, FC_WEIGHT, weights[w]);
    // A variable font is also listed once for each of its styles, which name their weight.
    FcPatternAddBool(pat, FC_VARIABLE, FcFalse);
    if (kind == WORD_EMOJI) FcPatternAddBool(pat, FC_COLOR, FcTrue);
    if (kind_language(kind)) FcPatternAddString(pat, FC_LANG, (const FcChar8 *)kind_language(kind));
    FcConfigSubstitute(NULL, pat, FcMatchPattern);
    FcDefaultSubstitute(pat);
    FcResult res = FcResultNoMatch;
    // Trimmed: without the fonts that add no characters to those before them.
    o->fonts = FcFontSort(NULL, pat, FcTrue, &o->chars, &res);
    FcPatternDestroy(pat);
    return o;
}

static bool flag(const FcPattern *p, const char *object) {
    FcBool b = FcFalse;
    return FcPatternGetBool(p, object, 0, &b) == FcResultMatch && b;
}

static bool fallback_file(const FcPattern *p, const char **path, int *index) {
    FcChar8 *file = NULL;
    if (FcPatternGetString(p, FC_FILE, 0, &file) != FcResultMatch || !file) return false;
    if (FcPatternGetInteger(p, FC_INDEX, 0, index) != FcResultMatch) *index = 0;
    *path = (const char *)file;
    return true;
}

// The HarfBuzz font of a fallback, at px_q4 when that isn't 0. Its advances aren't rounded or hinted,
// so FreeType isn't needed to measure.
static hb_font_t *fallback_font(uint16_t id, uint32_t px_q4) {
    Fallback *f = &g_fallbacks[id];
    if (!f->hb) {
        uint32_t open = 0, cold = 0;
        for (uint32_t i = 1; i < g_fallback_count; i++) {
            if (!g_fallbacks[i].hb) continue;
            open++;
            if (!cold || g_fallbacks[i].last_use < g_fallbacks[cold].last_use) cold = i;
        }
        if (open >= OPEN_CAP) {
            hb_font_destroy(g_fallbacks[cold].hb);
            g_fallbacks[cold].hb = NULL;
        }
        const char *path = NULL;
        int index = 0;
        if (!fallback_file(f->file, &path, &index)) return NULL;
        hb_blob_t *blob = hb_blob_create_from_file_or_fail(path);
        if (!blob) return NULL;
        // The upper half of the index is the style of a variable font, which HarfBuzz applies.
        hb_face_t *face = hb_face_create(blob, (unsigned int)index);
        f->hb = hb_font_create(face);
        f->px_q4 = 0;
        hb_face_destroy(face);
        hb_blob_destroy(blob);
    }
    if (px_q4 && f->px_q4 != px_q4) {
        hb_font_set_scale(f->hb, (int)(px_q4 * 16u), (int)(px_q4 * 16u));
        f->px_q4 = px_q4;
    }
    f->last_use = ++g_clock;
    return f->hb;
}

// The number of a font in g_fallbacks, which gives it one at first. 0 for a font that can't be drawn.
static uint16_t fallback_id(const FcPattern *p) {
    const char *path = NULL, *known = NULL;
    int index = 0, known_index = 0;
    if (!fallback_file(p, &path, &index)) return 0;
    for (uint32_t i = 1; i < g_fallback_count; i++) {
        if (fallback_file(g_fallbacks[i].file, &known, &known_index) && known_index == index && strcmp(known, path) == 0) return (uint16_t)i;
    }
    if (g_fallback_count == FALLBACK_CAP) return 0;
    uint16_t id = (uint16_t)g_fallback_count;
    g_fallbacks[id] = (Fallback){ .file = p };
    g_fallback_count++;
    return id;
}

// FreeType draws outlines, bitmaps and flat layers, but not the gradients of COLRv1 or SVG. It
// doesn't draw anything for those.
static bool drawable(const FcPattern *p, uint16_t id) {
    if (!flag(p, FC_COLOR)) return flag(p, FC_OUTLINE);
    hb_font_t *hb = fallback_font(id, 0);
    hb_face_t *face = hb ? hb_font_get_face(hb) : NULL;
    return face && (hb_ot_color_has_png(face) || hb_ot_color_has_layers(face));
}

static bool is_mark(uint32_t cp) {
    hb_unicode_general_category_t c = hb_unicode_general_category(hb_unicode_funcs_get_default(), cp);
    return c == HB_UNICODE_GENERAL_CATEGORY_NON_SPACING_MARK || c == HB_UNICODE_GENERAL_CATEGORY_ENCLOSING_MARK ||
           c == HB_UNICODE_GENERAL_CATEGORY_SPACING_MARK;
}

// Characters that fonts needn't have, because they draw nothing.
static bool is_invisible(uint32_t cp) {
    return (cp >= 0xFE00u && cp <= 0xFE0Fu) || (cp >= 0xE0100u && cp <= 0xE01EFu) || cp == 0x034Fu || cp < 0x20u ||
           hb_unicode_general_category(hb_unicode_funcs_get_default(), cp) == HB_UNICODE_GENERAL_CATEGORY_FORMAT;
}

static bool is_flag_letter(uint32_t cp) { return cp >= 0x1F1E6u && cp <= 0x1F1FFu; }

// The end of the characters from i that make one picture or letter: roughly a grapheme of UAX #29.
static uint32_t unit_end(const Char *c, uint32_t n, uint32_t i) {
    uint32_t e = i + 1u;
    if (e < n && is_flag_letter(c[i].cp) && is_flag_letter(c[e].cp)) e++;
    while (e < n && (is_mark(c[e].cp) || c[e].cp == 0x200Cu || c[e].cp == 0x200Du || (c[e].cp >= 0x1F3FBu && c[e].cp <= 0x1F3FFu) ||
                     (c[e].cp >= 0xE0020u && c[e].cp <= 0xE007Fu) || (c[e - 1u].cp == 0x200Du && c[e].cp >= 0x2190u))) e++;
    return e;
}

// Whether a unit is drawn as a coloured picture: it asks for that, or is one unless it asks for text
// (Emoji_Presentation; from U+1F000 on every pictograph, since they are rarely anything else).
static bool is_picture(const Char *c, uint32_t i, uint32_t e) {
    static const uint16_t pictures[][2] = {
        { 0x231A, 0x231B }, { 0x23E9, 0x23EC }, { 0x23F0, 0x23F0 }, { 0x23F3, 0x23F3 }, { 0x25FD, 0x25FE }, { 0x2614, 0x2615 },
        { 0x2648, 0x2653 }, { 0x267F, 0x267F }, { 0x2693, 0x2693 }, { 0x26A1, 0x26A1 }, { 0x26AA, 0x26AB }, { 0x26BD, 0x26BE },
        { 0x26C4, 0x26C5 }, { 0x26CE, 0x26CE }, { 0x26D4, 0x26D4 }, { 0x26EA, 0x26EA }, { 0x26F2, 0x26F3 }, { 0x26F5, 0x26F5 },
        { 0x26FA, 0x26FA }, { 0x26FD, 0x26FD }, { 0x2705, 0x2705 }, { 0x270A, 0x270B }, { 0x2728, 0x2728 }, { 0x274C, 0x274C },
        { 0x274E, 0x274E }, { 0x2753, 0x2755 }, { 0x2757, 0x2757 }, { 0x2795, 0x2797 }, { 0x27B0, 0x27B0 }, { 0x27BF, 0x27BF },
        { 0x2B1B, 0x2B1C }, { 0x2B50, 0x2B50 }, { 0x2B55, 0x2B55 },
    };
    uint32_t cp = c[i].cp;
    for (uint32_t k = i + 1u; k < e; k++) {
        if (c[k].cp == 0xFE0Eu) return false;
        if (c[k].cp == 0xFE0Fu || (c[k].cp >= 0x1F3FBu && c[k].cp <= 0x1F3FFu)) return true;
    }
    if (cp >= 0x1F000u) return cp <= 0x1FAFFu;
    for (uint32_t k = 0; k < sizeof(pictures) / sizeof(pictures[0]); k++) {
        if (cp >= pictures[k][0] && cp <= pictures[k][1]) return true;
    }
    return false;
}

// Whether the run's own face draws all of a unit, if only as one precomposed letter.
static bool own_has(hb_font_t *own, const Char *c, uint32_t i, uint32_t e) {
    hb_codepoint_t base = c[i].cp, glyph = 0;
    if (!is_invisible(base) && !hb_font_get_nominal_glyph(own, base, &glyph)) return false;
    for (uint32_t k = i + 1u; k < e; k++) {
        if (is_invisible(c[k].cp) || hb_font_get_nominal_glyph(own, c[k].cp, &glyph)) continue;
        if (!hb_unicode_compose(hb_unicode_funcs_get_default(), base, c[k].cp, &base) || !hb_font_get_nominal_glyph(own, base, &glyph)) return false;
    }
    return true;
}

static bool font_has(const FcPattern *p, const Char *c, uint32_t i, uint32_t e) {
    FcCharSet *chars = NULL;
    if (FcPatternGetCharSet(p, FC_CHARSET, 0, &chars) != FcResultMatch) return false;
    for (uint32_t k = i; k < e; k++) {
        if (!is_invisible(c[k].cp) && !FcCharSetHasChar(chars, c[k].cp)) return false;
    }
    return true;
}

// The first font that has a unit, or at least its first character. 0 when none does.
static uint16_t find_font(WordKind kind, int weight, const Char *c, uint32_t i, uint32_t e) {
    const FontOrder *o = font_order(kind, weight);
    if (!o->fonts || !o->chars || !FcCharSetHasChar(o->chars, c[i].cp)) return 0;
    for (uint32_t end = e;; end = i + 1u) {
        for (int k = 0; k < o->fonts->nfont; k++) {
            const FcPattern *p = o->fonts->fonts[k];
            if ((kind == WORD_EMOJI && !flag(p, FC_COLOR)) || !font_has(p, c, i, end)) continue;
            uint16_t id = fallback_id(p);
            if (id && drawable(p, id)) return id;
        }
        if (end == i + 1u) return 0;
    }
}

static WordKind word_kind(const Char *c, uint32_t i, uint32_t n) {
    WordKind kind = WORD_ANY;
    for (; i < n && c[i].cp != ' '; i++) {
        hb_script_t s = c[i].script;
        if (s == HB_SCRIPT_HIRAGANA || s == HB_SCRIPT_KATAKANA) return WORD_JAPANESE;
        if (s == HB_SCRIPT_HANGUL) kind = WORD_KOREAN;
        else if ((s == HB_SCRIPT_HAN || s == HB_SCRIPT_BOPOMOFO) && kind == WORD_ANY) kind = WORD_HAN;
    }
    return kind;
}

static void choose_fonts(hb_font_t *own, int weight, Char *c, uint32_t n) {
    WordKind kind = WORD_ANY;
    uint16_t last = 0;
    for (uint32_t i = 0, e; i < n; i = e) {
        e = unit_end(c, n, i);
        if (i == 0 || c[i - 1u].cp == ' ') {
            kind = word_kind(c, i, n);
            last = 0;
        }
        uint16_t font = is_picture(c, i, e) ? find_font(WORD_EMOJI, weight, c, i, e) : 0;
        bool picture = font != 0;
        if (!picture && !own_has(own, c, i, e)) {
            // Stay with the font of the character before, so that a word looks like one.
            font = last && font_has(g_fallbacks[last].file, c, i, e) ? last : find_font(kind, weight, c, i, e);
            last = font;
        }
        for (uint32_t k = i; k < e; k++) {
            c[k].font = font;
            c[k].kind = (uint8_t)kind;
        }
    }
}

// Gives characters that every script uses, such as punctuation, the script around them.
static void find_scripts(Char *c, uint32_t n) {
    hb_script_t last = HB_SCRIPT_COMMON;
    for (uint32_t i = 0; i < n; i++) {
        hb_script_t s = hb_unicode_script(hb_unicode_funcs_get_default(), c[i].cp);
        if (s == HB_SCRIPT_COMMON || s == HB_SCRIPT_INHERITED || s == HB_SCRIPT_UNKNOWN) {
            c[i].script = last;
            continue;
        }
        for (uint32_t k = i; last == HB_SCRIPT_COMMON && k > 0; k--) c[k - 1u].script = s;
        c[i].script = last = s;
    }
}

static bool may_be_rtl(uint32_t cp) {
    return cp >= 0x590u && (cp < 0x900u || (cp >= 0x200Eu && cp <= 0x202Eu) || (cp >= 0x2066u && cp <= 0x2069u) ||
                            (cp >= 0xFB1Du && cp < 0xFF00u) || (cp >= 0x10800u && cp < 0x11000u) || (cp >= 0x1E800u && cp < 0x1F000u));
}

// Sets every level and answers whether the paragraph itself runs from right to left.
static bool find_levels(const uint32_t *text, Char *c, uint32_t n) {
    uint32_t i = 0;
    while (i < n && !may_be_rtl(text[i])) i++;
    if (i == n) return false;
    FriBidiCharType *types = malloc(n * (sizeof(FriBidiCharType) + sizeof(FriBidiBracketType) + sizeof(FriBidiLevel)));
    if (!types) return false;
    FriBidiBracketType *brackets = (FriBidiBracketType *)(types + n);
    FriBidiLevel *levels = (FriBidiLevel *)(brackets + n);
    fribidi_get_bidi_types(text, (FriBidiStrIndex)n, types);
    fribidi_get_bracket_types(text, (FriBidiStrIndex)n, types, brackets);
    // The first letter decides, or left to right without letters.
    FriBidiParType base = FRIBIDI_PAR_ON;
    bool ok = fribidi_get_par_embedding_levels_ex(types, brackets, (FriBidiStrIndex)n, &base, levels) != 0;
    for (i = 0; ok && i < n; i++) c[i].level = levels[i];
    free(types);
    return ok && FRIBIDI_IS_RTL(base);
}

uint32_t ui_shape(hb_font_t *own, int fc_weight, uint32_t px_q4, const uint8_t *s, uint32_t len,
                  UiGlyph *out, uint32_t cap, float *width_px, bool *rtl) {
    *width_px = 0.0f;
    *rtl = false;
    Char *c = calloc(len ? len : 1u, sizeof(Char) + sizeof(uint32_t));
    if (!c) return 0u;
    uint32_t *text = (uint32_t *)(c + len);
    uint32_t n = 0, wrote = 0;
    bool ascii = true;
    for (uint32_t i = 0; i < len; n++) {
        uint32_t cp = ui_utf8_scalar_at(s, len, i);
        text[n] = cp;
        c[n] = (Char){ .cp = cp, .at = i, .script = HB_SCRIPT_COMMON };
        // A byte that isn't UTF-8 counts as one character.
        if (cp < 0x80u || ui_utf8_clamp(s + i, len - i, 4u) == 0u) i++;
        else i += cp < 0x800u ? 2u : (cp < 0x10000u ? 3u : 4u);
        ascii &= cp < 0x80u;
    }
    pthread_mutex_lock(&g_mu);
    if (!g_buf) g_buf = hb_buffer_create();
    // ASCII is one part in the run's own face.
    if (!ascii) {
        *rtl = find_levels(text, c, n);
        find_scripts(c, n);
        choose_fonts(own, fc_weight, c, n);
    }
    double width = 0.0;
    for (uint32_t i = 0, e; i < n; i = e) {
        for (e = i + 1u; e < n && c[e].font == c[i].font && c[e].level == c[i].level && c[e].script == c[i].script && c[e].kind == c[i].kind;) e++;
        hb_font_t *hb = c[i].font ? fallback_font(c[i].font, px_q4) : own;
        if (!hb) continue;
        hb_buffer_clear_contents(g_buf);
        // With the text around it, because Arabic letters join over a change of font.
        hb_buffer_add_codepoints(g_buf, text, (int)n, i, (int)(e - i));
        bool back = (c[i].level & 1) != 0;
        hb_buffer_set_direction(g_buf, back ? HB_DIRECTION_RTL : HB_DIRECTION_LTR);
        if (c[i].script != HB_SCRIPT_COMMON) hb_buffer_set_script(g_buf, c[i].script);
        // One font may draw a character in the way of each language.
        const char *lang = kind_language((WordKind)c[i].kind);
        if (lang) hb_buffer_set_language(g_buf, hb_language_from_string(lang, -1));
        hb_buffer_guess_segment_properties(g_buf);
        hb_shape(hb, g_buf, NULL, 0);
        unsigned int count = 0;
        const hb_glyph_info_t *info = hb_buffer_get_glyph_infos(g_buf, &count);
        const hb_glyph_position_t *pos = hb_buffer_get_glyph_positions(g_buf, &count);
        for (unsigned int k = 0; k < count; k++) {
            // HarfBuzz answers from left to right.
            unsigned int g = back ? count - 1u - k : k;
            float adv = (float)pos[g].x_advance / 64.0f;
            width += (double)adv;
            if (wrote == cap) continue;
            out[wrote++] = (UiGlyph){
                .gid = info[g].codepoint, .cluster = c[info[g].cluster].at, .adv = adv,
                .dx = (float)pos[g].x_offset / 64.0f, .dy = (float)pos[g].y_offset / 64.0f,
                .font = c[i].font, .level = (uint8_t)c[i].level,
            };
        }
    }
    pthread_mutex_unlock(&g_mu);
    free(c);
    *width_px = (float)width;
    return wrote;
}

void ui_visual_order(const UiGlyph *line, uint32_t n, uint32_t *order) {
    uint8_t top = 0;
    for (uint32_t i = 0; i < n; i++) {
        order[i] = i;
        if (line[i].level > top) top = line[i].level;
    }
    for (; top > 0; top--) {
        // A line in order[] is reversed in parts whose levels are all top or higher. Those hold the
        // same glyphs, from the same place, at every step.
        for (uint32_t i = 0, e; i < n; i = e + 1u) {
            for (e = i; e < n && line[e].level >= top;) e++;
            for (uint32_t a = i, b = e; a + 1u < b; a++) {
                uint32_t o = order[a];
                order[a] = order[--b];
                order[b] = o;
            }
        }
    }
}

bool ui_fallback_file(uint16_t font, const char **path, int *index) {
    pthread_mutex_lock(&g_mu);
    bool ok = font > 0 && font < g_fallback_count && fallback_file(g_fallbacks[font].file, path, index);
    pthread_mutex_unlock(&g_mu);
    return ok;
}
#endif
