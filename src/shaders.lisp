(in-package #:lexter/shaders)

;;;; GLSL 3.30 shader sources.
;;;;
;;;; One program draws the composed grid in one instanced call (LEXTER-D107):
;;;; each instance is one cell, its record the two uvec4 attributes of the
;;;; instance, words 0-3 and 4-7, passed to the fragment shader flat; its
;;;; place in the grid follows from its instance number. The same program then
;;;; draws the overlay list in a second instanced call, U_OVERLAY set
;;;; (LEXTER-O85): each instance a record and its placement, words 8-11, a
;;;; third uvec4, which places it in cells or in the font's pixels scaled as
;;;; cells are (LEXTER-D93, LEXTER-D146). A pixel of an instance that draws no
;;;; background, and that no layer covers, is discarded; in the grid, every
;;;; cell draws its background. The fragment shader
;;;; follows the procedure of Drawing a Pixel in the cell-model architecture
;;;; (LEXTER-0016) for the plain, the inline-color, and the tile formats, the
;;;; only ones built: every test is on integers, and it selects one color for each
;;;; pixel, without blending (LEXTER-D110). A record of another format is
;;;; drawn in its background slot (LEXTER-D82). It is written by hand from the record's
;;;; tables and checked against records its manifests wrote (LEXTER-D130), by
;;;; the test rig's CHECK-RECORD-DRAWING.
;;;;
;;;; The atlas is read with texelFetch, at the pixel of the atlas column a
;;;; glyph word names: row 0 of the texture is the top row of the atlas's
;;;; first row of glyphs.
;;;;
;;;; Colors are read from integer texture buffers (LEXTER-D109): the swatch
;;;; store, by the header word's swatch, and the palette store, 256 entries to
;;;; a slot, by its palette slot; a slot beyond the store draws in slot 0
;;;; (LEXTER-D92). A record of the inline-color format holds its slots'
;;;; colors itself, red, green, and blue from byte 20, and reads neither
;;;; store (LEXTER-D82).
;;;;
;;;; A record of the tile format draws its bottom and top tiles from the tile
;;;; texture, an R8UI texture of a value 0-15 for each pixel, cell-sized tiles
;;;; in rows of U_TILE_COLS, under their flips; a value moved by its tile's
;;;; offset and the cycles at the steps of the two clocks, U_CLOCKS, is a color
;;;; position, read through swatches A-D in words 6-7 (LEXTER-D91, LEXTER-D95).

(defparameter +cell-vert+
"#version 330 core

layout(location = 0) in vec2  v_corner;   // unit quad corner (0..1)
layout(location = 1) in uvec4 i_w0;       // record words 0-3
layout(location = 2) in uvec4 i_w1;       // record words 4-7
layout(location = 3) in uvec4 i_w2;       // an overlay's words 8-11

uniform ivec2 u_cell_size;    // cell size on screen, in pixels
uniform ivec2 u_glyph_size;   // cell size in the atlas, in pixels
uniform ivec2 u_viewport;     // window size in pixels
uniform int   u_grid_cols;    // the grid's columns
uniform bool  u_overlay;      // drawing the overlay list, not the grid

flat out uvec4 f_w0;
flat out uvec4 f_w1;
flat out uint  f_draws_background;
out vec2 f_local;             // the pixel's place in the cell, in atlas pixels

void main() {
    ivec2 origin;             // the instance's top left, in screen pixels
    if (u_overlay) {
        ivec2 pos = ivec2(int(i_w2.x << 16) >> 16, int(i_w2.x) >> 16);
        if ((i_w2.y & 1u) == 0u)
            origin = pos * u_cell_size;                    // in cells
        else
            origin = pos * (u_cell_size / u_glyph_size);   // in the font's pixels
        f_draws_background = (i_w2.y >> 1) & 1u;
    } else {
        origin = ivec2(gl_InstanceID % u_grid_cols, gl_InstanceID / u_grid_cols) * u_cell_size;
        f_draws_background = 1u;
    }
    vec2 px  = vec2(origin) + v_corner * vec2(u_cell_size);
    vec2 ndc = px / vec2(u_viewport) * 2.0 - 1.0;
    gl_Position = vec4(ndc.x, -ndc.y, 0.0, 1.0);
    f_w0 = i_w0;
    f_w1 = i_w1;
    f_local = v_corner * vec2(u_glyph_size);
}
")

(defparameter +cell-frag+
"#version 330 core

uniform sampler2D      u_atlas;        // R8: 0 or 255 for each glyph pixel
uniform usamplerBuffer u_swatches;     // RGBA8UI: 4 palette indices per swatch
uniform usamplerBuffer u_palettes;     // RGBA8UI: 256 colors per palette slot
uniform ivec2 u_glyph_size;
uniform int   u_atlas_cols;
uniform int   u_palette_slots;
uniform bool  u_blink_off;             // the blink phase (LEXTER-D94)
uniform usampler2D     u_tiles;        // R8UI: a value 0-15 for each tile pixel (LEXTER-D91)
uniform int   u_tile_cols;             // tiles in each row of the tile texture
uniform uvec2 u_clocks;                // the steps of the two cycle clocks (LEXTER-D95)

flat in uvec4 f_w0;
flat in uvec4 f_w1;
flat in uint  f_draws_background;
in vec2 f_local;

out vec4 frag_color;

uint word(int n) {
    return n < 4 ? f_w0[n] : f_w1[n - 4];
}

// Byte B of the record
uint record_byte(int b) {
    return (word(b / 4) >> (8 * (b % 4))) & 0xFFu;
}

// Glyph G at the cell's pixel X, Y: 1 where it is inked. A cell with a line
// size reads every glyph magnified two times (LEXTER-D114).
uint pixel_of(uint g, int x, int y, uint w0) {
    uint sz = (w0 >> 19) & 3u;
    int  mh = int((w0 >> 21) & 1u);
    int gx = x;
    int gy = y;
    if (sz != 0u) {
        gx = (mh * u_glyph_size.x + x) / 2;
        gy = (sz == 1u) ? y : ((int(sz) - 2) * u_glyph_size.y + y) / 2;
    }
    int col = int(g % uint(u_atlas_cols));
    int row = int(g / uint(u_atlas_cols));
    float ink = texelFetch(u_atlas, ivec2(col * u_glyph_size.x + gx,
                                          row * u_glyph_size.y + gy), 0).r;
    return ink > 0.5 ? 1u : 0u;
}

// Pixel X, Y of the tile of FIELD, a tile field: its value, under its flips
uint tile_value(uint field, int x, int y) {
    uint t  = field & 0x3FFFu;
    int  tx = ((field >> 14) & 1u) == 1u ? u_glyph_size.x - 1 - x : x;
    int  ty = ((field >> 15) & 1u) == 1u ? u_glyph_size.y - 1 - y : y;
    int col = int(t % uint(u_tile_cols));
    int row = int(t / uint(u_tile_cols));
    return texelFetch(u_tiles, ivec2(col * u_glyph_size.x + tx, row * u_glyph_size.y + ty), 0).r;
}

// The color position that position C draws at the clocks' steps, by the
// cycles of the header word W1: forward within its group (LEXTER-D95)
uint cycle_position(uint c, uint w1) {
    uint a = (w1 >> 26) & 3u;
    uint b = (w1 >> 28) & 3u;
    uint g = (w1 >> 30) & 1u;
    if (g == 1u && a == 0u && b == 0u) return (c + u_clocks.x) & 15u;
    if (g == 1u && a == 3u && b == 3u) return (c + 16u - (u_clocks.x & 15u)) & 15u;
    uint pair  = c >> 3;
    uint q     = c & 7u;
    uint field = pair == 0u ? a : b;
    uint clock = pair == 0u ? u_clocks.x : u_clocks.y;
    if (field == 0u) return c;
    uint n = 1u << field;
    if (field == 3u)    q = (q + clock) & 7u;
    else if (g == 1u)   q = (q / n) * n + (q + clock) % n;
    else if (q < n)     q = (q + clock) % n;
    return pair * 8u + q;
}

void main() {
    int x = min(int(f_local.x), u_glyph_size.x - 1);
    int y = min(int(f_local.y), u_glyph_size.y - 1);
    uint w0 = word(0);
    uint w1 = word(1);
    uint f  = w0 & 0xFFu;
    uint slot = (w1 >> 24) & 3u;                       // the background slot
    bool covered = false;                              // a layer covers the pixel
    if (f == 0u || f == 2u || f == 4u) {               // plain, inline colors, tiles
        uint n     = min((w0 >> 8) & 7u, f == 0u ? 6u : 3u);
        uint types = (w0 >> 11) & 0x1Fu;               // bit i-1: glyph i is a mask
        uint cov = 0u;                                 // a bit for each layer
        uint k   = 0u;                                 // layers so far
        for (uint i = 0u; i < n; i++) {
            uint w = word(2 + int(i));
            uint p = pixel_of(w & 0xFFFFFFu, x, y, w0) ^ ((w >> 24) & 1u);
            if (i == 0u || ((types >> (i - 1u)) & 1u) == 0u) {
                cov |= p << k;
                k += 1u;
            } else {
                uint r  = min(((w >> 27) & 7u) + 1u, k);
                uint R  = ((1u << r) - 1u) << (k - r);   // the r layers before it
                uint m  = (p == 1u) ? R : 0u;
                uint op = (w >> 25) & 3u;
                uint res;
                if (op == 0u)      res = cov | m;      // union
                else if (op == 1u) res = cov & m;      // intersection
                else if (op == 2u) res = cov ^ m;      // exclusion
                else               res = m & ~cov;     // the mask less the coverage
                cov = (cov & ~R) | (res & R);
            }
        }
        if (((w0 >> 18) & 1u) == 1u && u_blink_off && k > 0u)
            cov &= ~(1u << (k - 1u));                  // the topmost layer blinks
        uint l = 0u;
        for (uint i = 0u; i < n; i++) {                // the topmost layer wins
            uint w = word(2 + int(i));
            if (i == 0u || ((types >> (i - 1u)) & 1u) == 0u) {
                if (((cov >> l) & 1u) == 1u) {
                    slot = (w >> 25) & 3u;
                    covered = true;
                }
                l += 1u;
            }
        }
    }
    int position = -1;                                 // a tile's color position
    if (f == 4u) {                                     // tiles (LEXTER-D91)
        uint w5 = word(5);
        uint top = w5 >> 16;
        uint bottom = w5 & 0xFFFFu;
        int top_c = -1;
        int bottom_c = -1;
        if ((top & 0x3FFFu) != 0u) {
            uint v = tile_value(top, x, y);
            if (v != 4u * ((w0 >> 24) & 3u))           // its transparent value
                top_c = int(cycle_position((v + 4u * (w0 >> 30)) & 15u, w1));
        }
        if ((bottom & 0x3FFFu) != 0u)
            bottom_c = int(cycle_position((tile_value(bottom, x, y) + 4u * ((w0 >> 28) & 3u)) & 15u, w1));
        if (top_c >= 0 && ((w0 >> 23) & 1u) == 1u) position = top_c;
        else if (covered) position = -1;
        else if (top_c >= 0) position = top_c;
        else if (bottom_c >= 0) position = bottom_c;
        if (position >= 0) covered = true;
    }
    if (f_draws_background == 0u && !covered)
        discard;
    if (f == 2u) {                                     // the slot's own color
        int b = 20 + 3 * int(slot);
        frag_color = vec4(float(record_byte(b)), float(record_byte(b + 1)),
                          float(record_byte(b + 2)), 255.0) / 255.0;
        return;
    }
    int palette_slot = int((w1 >> 16) & 0xFFu);
    if (palette_slot >= u_palette_slots)
        palette_slot = 0;
    uint entry;
    if (position >= 0) {                               // swatches A-D, words 6-7
        uint ws = word(6 + position / 8);
        uint swatch = ((position / 4) & 1) == 0 ? (ws & 0xFFFFu) : (ws >> 16);
        entry = texelFetch(u_swatches, int(swatch))[position % 4];
    } else {
        entry = texelFetch(u_swatches, int(w1 & 0xFFFFu))[slot];
    }
    frag_color = vec4(texelFetch(u_palettes, palette_slot * 256 + int(entry))) / 255.0;
}
")
