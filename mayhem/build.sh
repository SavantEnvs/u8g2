#!/usr/bin/env bash
#
# mayhem/build.sh — build the u8g2 fuzz targets and the functional-test binaries.
#
# Upstream has no single build: every tool is a handful of .c files with its own tiny Makefile
# (tools/font/*, sys/sdl/gm2), and the library (csrc/) is compiled straight into each program.
# We compile the same sources directly, into mayhem/build/ (gitignored), never into the tree:
#
#   fuzz build (sanitized, SanCov, DWARF 3)       mayhem/build/fuzz/
#     fuzz_u8g2_draw(+-standalone)  libFuzzer harness over csrc/ + the bitmap device
#     bdfconv pbm bmf2bdf hbshape2u8g2 mapgen ugl   file-input CLI targets (Mayhemfiles run them on @@)
#   test build (project's normal flags)           mayhem/build/test/  (run by mayhem/test.sh),
#     incl. u8g2_utf8, upstream's CI test program (sys/utf8/inverted_text_picture_loop)
#
# Re-runnable: every step overwrites its outputs; nothing is fetched.
set -euo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
export SANITIZER_FLAGS DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS

cd "$SRC"
B="$SRC/mayhem/build"
F="$B/fuzz"
T="$B/test"
mkdir -p "$F/obj/csrc" "$T/obj/csrc" "$F/gm2" "$T/gm2"

# SanCov on every fuzzed object (also when SANITIZER_FLAGS is empty), so raw CLI targets record edges.
FUZZ_CFLAGS="$SANITIZER_FLAGS $DEBUG_FLAGS -fsanitize=fuzzer-no-link -O1 -w"
TEST_CFLAGS="-O2 -w $COVERAGE_FLAGS"

# compile_dir <outdir> <cflags> <src...> : compile each source to <outdir>/<basename>.o in parallel
compile_dir() {
  local out="$1" flags="$2"; shift 2
  printf '%s\n' "$@" | xargs -P "$MAYHEM_JOBS" -I{} sh -c \
    'f="$1"; o="$2/$(basename "$f" .c).o"; exec $3 $4 -I"$5/csrc" -c "$f" -o "$o"' _ {} "$out" "$CC" "$flags" "$SRC"
}

CSRC=$(ls "$SRC"/csrc/*.c)

# ---------------------------------------------------------------- 1) the library, twice
compile_dir "$F/obj/csrc" "$FUZZ_CFLAGS" $CSRC "$SRC/sys/bitmap/common/u8x8_d_bitmap.c"
compile_dir "$T/obj/csrc" "$TEST_CFLAGS" $CSRC "$SRC/sys/bitmap/common/u8x8_d_bitmap.c"
rm -f "$F/libu8g2.a" "$T/libu8g2.a"
ar rcs "$F/libu8g2.a" "$F"/obj/csrc/*.o
ar rcs "$T/libu8g2.a" "$T"/obj/csrc/*.o

$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$SRC/mayhem/lsan_off.c" -o "$F/lsan_off.o"
LSAN_OFF="$F/lsan_off.o"

# ---------------------------------------------------------------- 2) libFuzzer harness
$CC $FUZZ_CFLAGS -I"$SRC/csrc" -c "$SRC/mayhem/fuzz_u8g2_draw.c" -o "$F/fuzz_u8g2_draw.o"
$CC $SANITIZER_FLAGS $DEBUG_FLAGS $LIB_FUZZING_ENGINE "$F/fuzz_u8g2_draw.o" "$F/libu8g2.a" "$LSAN_OFF" \
  -o "$F/fuzz_u8g2_draw"
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o "$F/standalone_main.o"
$CC $SANITIZER_FLAGS $DEBUG_FLAGS "$F/standalone_main.o" "$F/fuzz_u8g2_draw.o" "$F/libu8g2.a" "$LSAN_OFF" \
  -o "$F/fuzz_u8g2_draw-standalone"

# ---------------------------------------------------------------- 3) the host tools, twice
# build_tools <outdir> <cflags> <extra link objs>
build_tools() {
  local o="$1" fl="$2" extra="$3"
  local gm2="$SRC/sys/sdl/gm2"
  $CC $fl -o "$o/bdfconv" "$SRC"/tools/font/bdfconv/*.c $extra
  $CC $fl -o "$o/pbm" "$SRC/tools/font/pbm/pbm.c" $extra
  $CC $fl -o "$o/bmf2bdf" "$SRC/tools/font/bmf2bdf/bmf2bdf.c" $extra
  $CC $fl -o "$o/hbshape2u8g2" "$SRC/tools/font/hbshape/co.c" "$SRC/tools/font/hbshape/hbshape2u8g2.c" $extra
  # sys/sdl/gm2: mapgen (map + embedded UGL compiler), then map.c generated from gm.map, then ugl
  $CC $fl -I"$gm2" -I"$SRC/csrc" -o "$o/mapgen" "$gm2/mapgen.c" "$gm2/u8g2_d_tga.c" \
    "$gm2/ugl_arrays.c" "$gm2/ugl_error.c" "$gm2/ugl_parse.c" "$o/libu8g2.a" $extra
  (cd "$o/gm2" && "$o/mapgen" -o map.c "$gm2/gm.map" >/dev/null)
  $CC $fl -I"$gm2" -I"$SRC/csrc" -Dmain=ugl_original_main -c "$gm2/ugl_main.c" -o "$o/gm2/ugl_main.o"
  $CC $fl -I"$gm2" -I"$SRC/csrc" -o "$o/ugl" "$SRC/mayhem/ugl_file_main.c" "$o/gm2/ugl_main.o" \
    "$gm2/ugl_arrays.c" "$gm2/ugl_error.c" "$gm2/ugl_parse.c" "$gm2/ugl_bc.c" "$gm2/item.c" \
    "$o/gm2/map.c" $extra
}
build_tools "$F" "$FUZZ_CFLAGS" "$LSAN_OFF"
build_tools "$T" "$TEST_CFLAGS" ""

# library render test (normal flags) for mayhem/test.sh
$CC $TEST_CFLAGS -I"$SRC/csrc" -o "$T/render_test" "$SRC/mayhem/test/render_test.c" "$T/libu8g2.a"

# upstream's own CI test (.github/workflows/utf8-inverted-text.yml): the UTF-8 terminal picture loop,
# built like its Makefile (csrc + sys/utf8/common + main.c); test.sh diffs its stdout against
# sys/utf8/inverted_text_picture_loop/expected_result.txt
$CC $TEST_CFLAGS -I"$SRC/csrc" -o "$T/u8g2_utf8" "$SRC/sys/utf8/inverted_text_picture_loop/main.c" \
  "$SRC/sys/utf8/common/u8x8_d_utf8.c" "$T/libu8g2.a"

ls -l "$F/fuzz_u8g2_draw" "$F/fuzz_u8g2_draw-standalone" "$F/bdfconv" "$F/pbm" "$F/bmf2bdf" \
  "$F/hbshape2u8g2" "$F/mapgen" "$F/ugl"
