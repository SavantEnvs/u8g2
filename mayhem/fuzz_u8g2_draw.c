/*
 * libFuzzer harness for the u8g2 graphics library (csrc/), drawing into the
 * in-memory bitmap device (sys/bitmap/common/u8x8_d_bitmap.c), the same setup
 * as sys/bitmap/hello_world/main.c.
 *
 * Input layout:
 *   [0] font selector   [1] rotation / mode bits   [2] width  [3] height
 *   [4] x  [5] y  [6] button flags  [7] xbm width  [8] xbm height
 *   rest: text (UTF-8 / Latin-1 string handed to the Draw* calls) and
 *         XBM bitmap bytes (the bitmap is taken from the tail, bounded by the data).
 *
 * State: u8g2_SetupBitmap() re-allocates the bitmap and re-initialises the
 * u8g2 object (font, draw colour, clip window), u8x8_Setup() and u8log_Init()
 * reset the tile display and the log on every input, so nothing an input
 * changes survives into the next one.
 */
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include "u8g2.h"

void u8g2_SetupBitmap(u8g2_t *u8g2, const u8g2_cb_t *u8g2_cb, uint16_t pixel_width, uint16_t pixel_height);

static u8g2_t u8g2;
static u8x8_t u8x8_tile;
static u8log_t u8log;
static uint8_t u8log_buf[16 * 6];

static const uint8_t *const fonts[] = {
  u8g2_font_helvB08_tr,
  u8g2_font_6x10_tf,
  u8g2_font_unifont_t_symbols,
  u8g2_font_unifont_t_chinese1,
  u8g2_font_ncenB14_tr,
  u8g2_font_open_iconic_all_1x_t,
  u8g2_font_logisoso16_tf,
  u8g2_font_courB18_tf,
  u8g2_font_b10_t_japanese1,
  u8g2_font_cu12_t_cyrillic,
};

static const uint8_t *const fonts8x8[] = {
  u8x8_font_chroma48medium8_r,
  u8x8_font_amstrad_cpc_extended_f,
  u8x8_font_px437wyse700a_2x2_r,
};

static const u8g2_cb_t *const rotations[] = {
  &u8g2_cb_r0, &u8g2_cb_r1, &u8g2_cb_r2, &u8g2_cb_r3, &u8g2_cb_mirror,
};

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
  if (size < 9)
    return 0;
  uint8_t fsel = data[0], mode = data[1];
  uint16_t w = 8 + data[2] % 248, h = 8 + data[3] % 248;
  u8g2_uint_t x = data[4], y = data[5];
  uint8_t flags = data[6];
  uint8_t xw = data[7], xh = data[8];
  data += 9;
  size -= 9;

  char *text = malloc(size + 1);
  if (text == NULL)
    return 0;
  memcpy(text, data, size);
  text[size] = '\0';

  u8g2_SetupBitmap(&u8g2, rotations[mode % 5], w, h);
  u8x8_InitDisplay(u8g2_GetU8x8(&u8g2));
  u8x8_SetPowerSave(u8g2_GetU8x8(&u8g2), 0);
  u8g2_SetFont(&u8g2, fonts[fsel % (sizeof(fonts) / sizeof(fonts[0]))]);
  u8g2_SetFontMode(&u8g2, (mode >> 3) & 1);
  u8g2_SetDrawColor(&u8g2, (mode >> 4) % 3);
  u8g2_SetFontDirection(&u8g2, (mode >> 5) & 3);
  if (mode & 0x80)
    u8g2_SetFontPosCenter(&u8g2);
  else
    u8g2_SetFontPosBaseline(&u8g2);

  u8g2_ClearBuffer(&u8g2);
  u8g2_DrawUTF8(&u8g2, x, y, text);
  u8g2_DrawStr(&u8g2, y, x, text);
  u8g2_DrawGlyph(&u8g2, x, y, (uint16_t)(fsel << 8 | mode));
  (void)u8g2_GetUTF8Width(&u8g2, text);
  (void)u8g2_GetStrWidth(&u8g2, text);
  u8g2_DrawUTF8X2(&u8g2, x, y, text);
  u8g2_DrawButtonUTF8(&u8g2, x, y, flags, xw, xh & 7, (xh >> 3) & 7, text);
  u8g2_DrawUTF8Lines(&u8g2, x, y, xw, 10, text);

  /* XBM: w x h bitmap from the tail of the input, never larger than the input */
  size_t row = ((size_t)xw + 7) / 8;
  if (row != 0 && xh != 0 && row * xh <= size)
  {
    u8g2_SetBitmapMode(&u8g2, mode & 1);
    u8g2_DrawXBM(&u8g2, x, y, xw, xh, data + size - row * xh);
  }
  u8g2_SendBuffer(&u8g2);

  /* u8x8 (8x8 tile) text path and the u8log terminal. u8x8 does not clip: its
   * string functions emit tiles past the right edge and leave it to the display
   * controller to drop them, which the in-memory bitmap device does not do. So
   * this part drives a real controller driver (SSD1306 128x64) whose bytes go to
   * the empty byte callback, as on hardware with nothing attached. */
  u8x8_Setup(&u8x8_tile, u8x8_d_ssd1306_128x64_noname, u8x8_cad_ssd13xx_fast_i2c,
             u8x8_byte_empty, u8x8_dummy_cb);
  u8x8_InitDisplay(&u8x8_tile);
  u8x8_SetFont(&u8x8_tile, fonts8x8[fsel % (sizeof(fonts8x8) / sizeof(fonts8x8[0]))]);
  u8x8_DrawUTF8(&u8x8_tile, x & 15, y & 7, text);
  (void)u8x8_DrawUTF8Lines(&u8x8_tile, x & 15, y & 7, xw & 31, text);
  u8log_Init(&u8log, 16, 6, u8log_buf);
  u8log_SetCallback(&u8log, u8log_u8x8_cb, &u8x8_tile);
  u8log_WriteString(&u8log, text);

  free(text);
  return 0;
}
