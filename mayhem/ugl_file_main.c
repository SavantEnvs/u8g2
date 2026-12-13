/*
 * File-input entry for the UGL script compiler in sys/sdl/gm2. Upstream's
 * ugl_main.c hard-codes the input name "test.ugl"; this wrapper runs the same
 * sequence on argv[1]. ugl_main.c is compiled with -Dmain=ugl_original_main,
 * this file is a separate object so its main() is kept.
 */
#include <stdio.h>
#include <stdint.h>
#include "ugl.h"
#include "ugl_bc.h"

int ugl_read_filename(const char *name);
void ugl_ExecBytecode(void);

int main(int argc, char **argv)
{
  if (argc < 2)
  {
    fprintf(stderr, "usage: %s <file.ugl>\n", argv[0]);
    return 1;
  }
  ugl_InitBytecode();
  if (ugl_read_filename(argv[1]) == 0)
    return 1;
  ugl_ResolveSymbols();
  ugl_ExecBytecode();
  ugl_WriteBytecodeCArray(stdout, "code");
  return 0;
}
