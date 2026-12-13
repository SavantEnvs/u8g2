#!/usr/bin/env bash
#
# mayhem/test.sh — known-answer tests for u8g2, including upstream's one CI test
# (.github/workflows/utf8-inverted-text.yml: sys/utf8/inverted_text_picture_loop vs expected_result.txt).
# Runs the normal-flag binaries mayhem/build.sh left in mayhem/build/test/ and compares their output
# with expected output: upstream's own reference conversion where one exists
# (tools/font/pbm/Scroll-o-Sprites.bdf, the font tables in csrc/u8g2_fonts.c), else a recorded
# golden file in mayhem/test/. Never compiles.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
cd "$SRC"

emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

T="$SRC/mayhem/build/test"
E="$SRC/mayhem/test"
for b in u8g2_utf8 render_test pbm bdfconv bmf2bdf hbshape2u8g2 ugl mapgen; do
  [ -x "$T/$b" ] || { echo "missing $T/$b — run mayhem/build.sh first" >&2; emit_ctrf known-answer 0 1; exit 1; }
done
W=$(mktemp -d "${TMPDIR:-/tmp}/u8g2-test.XXXXXX")
trap 'rm -rf "$W"' EXIT
passed=0 failed=0

# check <name> <actual file> <expected file>
check() {
  if [ -s "$2" ] && cmp -s "$2" "$3"; then
    echo "PASS $1"; passed=$((passed + 1))
  else
    echo "FAIL $1"; diff "$3" "$2" 2>&1 | head -20; failed=$((failed + 1))
  fi
}

# 1. library: text / UTF-8 / button / line / XBM rendering into the bitmap device
"$T/render_test" > "$W/render.txt" 2>&1
check render "$W/render.txt" "$E/render_test.expected"

# 2. pbm (P1) reproduces upstream's own reference conversion of the sprite sheet
(cd tools/font/pbm && "$T/pbm" Scroll-o-Sprites.pbm) > "$W/p1.bdf" 2>/dev/null
check pbm-p1-reference "$W/p1.bdf" tools/font/pbm/Scroll-o-Sprites.bdf

# 3. pbm (P4, binary raster) gives the same font as the P1 file (upstream fix eb28055d6b)
(cd "$E" && "$T/pbm" scroll-o-sprites-p4.pbm) 2>/dev/null \
  | sed 's/scroll-o-sprites-p4\.pbm/Scroll-o-Sprites.pbm/g' > "$W/p4.bdf"
check pbm-p4-binary "$W/p4.bdf" tools/font/pbm/Scroll-o-Sprites.bdf

# 4. bdfconv: tom-thumb.bdf -> u8g2 font must equal the table shipped in csrc/u8g2_fonts.c
(cd "$W" && "$T/bdfconv" -f 1 -b 0 -m '32-255' -n u8g2_font_tom_thumb_4x6_tf -o tt.c \
   "$SRC/tools/font/bdf/tom-thumb.bdf" >/dev/null 2>&1)
sed -n '/u8g2_font_tom_thumb_4x6_tf\[/,/;/p' "$W/tt.c" | sed '1d' > "$W/tt.body"
sed -n '/u8g2_font_tom_thumb_4x6_tf\[/,/;/p' csrc/u8g2_fonts.c | sed '1d' > "$W/tt.ref"
check bdfconv-tom-thumb "$W/tt.body" "$W/tt.ref"

# 5. bdfconv 8x8 (format 2) + map expression
(cd "$W" && "$T/bdfconv" -f 2 -m '32-127,~64' -n x8 -o x8.c "$SRC/tools/font/bdf/tom-thumb.bdf" >/dev/null 2>&1)
check bdfconv-8x8 "$W/x8.c" "$E/bdfconv_8x8.expected"

# 6. bmf2bdf
"$T/bmf2bdf" "$E/ab.bmf" > "$W/ab.bdf" 2>/dev/null
check bmf2bdf "$W/ab.bdf" "$E/bmf2bdf.expected"

# 7. hbshape2u8g2 on upstream's sample hb-shape JSON
"$T/hbshape2u8g2" abc id tools/font/hbshape/test.json > "$W/hb.txt" 2>/dev/null
check hbshape2u8g2 "$W/hb.txt" "$E/hbshape2u8g2.expected"

# 8. ugl compiles and executes upstream's test script (prints 123, 777, 7, ... and the bytecode)
# (its "Resolve" trace prints heap addresses: mask them, ASLR moves them every run)
(cd sys/sdl/gm2 && "$T/ugl" test.ugl) 2>&1 | sed -E 's/0x[0-9a-f]{8,}/ADDR/g' > "$W/ugl.txt"
check ugl "$W/ugl.txt" "$E/ugl.expected"

# 9. mapgen converts upstream's game map
(cd "$W" && "$T/mapgen" -o map.c "$SRC/sys/sdl/gm2/gm.map") > /dev/null 2>&1
check mapgen "$W/map.c" "$E/mapgen.expected"

# 10. upstream's CI test: the picture loop's UTF-8 output must equal upstream's expected_result.txt
"$T/u8g2_utf8" > "$W/utf8.txt" 2>/dev/null
check utf8-inverted-text "$W/utf8.txt" sys/utf8/inverted_text_picture_loop/expected_result.txt

emit_ctrf known-answer "$passed" "$failed"
