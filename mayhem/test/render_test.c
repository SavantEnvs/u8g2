/*
 * Known-answer render test for the u8g2 library: draws text, a UTF-8 string, a
 * button, lines and an XBM into the in-memory bitmap device and prints the
 * resulting pixels as ASCII art plus a few computed widths. mayhem/test.sh
 * diffs the output against mayhem/test/render_test.expected.
 */
#include <stdio.h>
#include "u8g2.h"

void u8g2_SetupBitmap(u8g2_t *u8g2, const u8g2_cb_t *u8g2_cb, uint16_t pixel_width, uint16_t pixel_height);

static u8g2_t u8g2;
static const uint8_t xbm[] = { 0x3c, 0x42, 0xa5, 0x81, 0xa5, 0x99, 0x42, 0x3c };

static void dump(const char *name, uint16_t w, uint16_t h)
{
  u8x8_t *u8x8 = u8g2_GetU8x8(&u8g2);
  printf("== %s\n", name);
  for (uint16_t y = 0; y < h; y++)
  {
    for (uint16_t x = 0; x < w; x++)
      putchar(u8x8_GetBitmapPixel(u8x8, x, y) ? '#' : '.');
    putchar('\n');
  }
}

int main(void)
{
  u8g2_SetupBitmap(&u8g2, &u8g2_cb_r0, 96, 16);
  u8x8_InitDisplay(u8g2_GetU8x8(&u8g2));
  u8x8_SetPowerSave(u8g2_GetU8x8(&u8g2), 0);
  u8g2_SetFont(&u8g2, u8g2_font_helvB08_tr);
  u8g2_ClearBuffer(&u8g2);
  u8g2_DrawStr(&u8g2, 1, 12, "Hello, u8g2!");
  u8g2_SendBuffer(&u8g2);
  dump("helvB08 DrawStr", 96, 16);
  printf("strwidth=%d\n", u8g2_GetStrWidth(&u8g2, "Hello, u8g2!"));

  u8g2_SetupBitmap(&u8g2, &u8g2_cb_r0, 64, 24);
  u8g2_SetFont(&u8g2, u8g2_font_unifont_t_symbols);
  u8g2_ClearBuffer(&u8g2);
  u8g2_DrawUTF8(&u8g2, 0, 14, "\xe2\x98\x80\xe2\x98\x81\xe2\x98\x82 \xc2\xb5");
  u8g2_SendBuffer(&u8g2);
  dump("unifont DrawUTF8", 64, 24);
  printf("utf8width=%d\n", u8g2_GetUTF8Width(&u8g2, "\xe2\x98\x80\xe2\x98\x81\xe2\x98\x82 \xc2\xb5"));

  u8g2_SetupBitmap(&u8g2, &u8g2_cb_r1, 32, 48);
  u8g2_SetFont(&u8g2, u8g2_font_6x10_tf);
  u8g2_ClearBuffer(&u8g2);
  u8g2_DrawButtonUTF8(&u8g2, 4, 12, U8G2_BTN_BW1, 0, 2, 1, "OK");
  u8g2_DrawLine(&u8g2, 0, 0, 47, 31);
  u8g2_DrawXBM(&u8g2, 36, 20, 8, 8, xbm);
  u8g2_SendBuffer(&u8g2);
  dump("r1 button/line/xbm", 32, 48);
  return 0;
}
