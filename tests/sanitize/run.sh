#!/bin/sh
# Compila el parser con gcc -fsanitize=address,undefined y lo ejecuta sobre
# examples/entrada.txt y los casos de tests/sanitize/casos/.
# Uso: tests/sanitize/run.sh [archivo...]   (variables: ZIG, CC, OUT)
set -eu

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
ZIG=${ZIG:-zig}
CC=${CC:-gcc}
OUT=${OUT:-$ROOT/zig-out/sanitize}
mkdir -p "$OUT"

bison -Wall -Werror --defines="$OUT/grammar.tab.h" --output="$OUT/grammar.tab.c" "$ROOT/src/language/grammar.y"
flex --outfile="$OUT/lexer.c" "$ROOT/src/language/lexer.l"
# La tabla de símbolos está en Zig: se compila aparte y se enlaza como objeto.
"$ZIG" build-obj -lc -OReleaseSafe -fPIC -fcompiler-rt "$ROOT/src/core/symbols.zig" -femit-bin="$OUT/symbols.o"

SAN="-fsanitize=address,undefined,float-cast-overflow -fno-sanitize-recover=all -fno-omit-frame-pointer -g -O1"
"$CC" $SAN -std=c99 -D_DEFAULT_SOURCE -I"$ROOT/src" -I"$OUT" \
    "$OUT/grammar.tab.c" "$OUT/lexer.c" \
    "$ROOT/src/core/value.c" \
    "$ROOT/src/core/functions.c" \
    "$ROOT/src/core/control.c" \
    "$ROOT/src/core/text.c" \
    "$ROOT/src/math/calculus/calculus.c" \
    "$ROOT/src/math/lists/lists.c" \
    "$ROOT/src/math/complex/complex.c" \
    "$ROOT/src/math/operators/operators.c" \
    "$ROOT/src/math/builtins/math_builtins.c" \
    "$ROOT/src/math/base_conversion/base_conv.c" \
    "$ROOT/src/math/romans/romans.c" \
    "$ROOT/src/ui/colors.c" \
    "$ROOT/src/ui/report.c" \
    "$ROOT/src/ui/format.c" \
    "$ROOT/src/ui/help.c" \
    "$ROOT/tests/sanitize/driver.c" \
    "$OUT/symbols.o" -lm -o "$OUT/driver"

export ASAN_OPTIONS=${ASAN_OPTIONS:-detect_leaks=1:abort_on_error=0}
export UBSAN_OPTIONS=${UBSAN_OPTIONS:-print_stacktrace=1:halt_on_error=1}

if [ $# -gt 0 ]; then
    "$OUT/driver" "$@"
else
    "$OUT/driver" "$ROOT/examples/entrada.txt" "$ROOT"/tests/sanitize/casos/*.txt
    # También por stdin, el camino que usa la calculadora.
    "$OUT/driver" < "$ROOT/examples/entrada.txt"
fi
echo "sanitize: sin errores de memoria ni comportamiento indefinido"
