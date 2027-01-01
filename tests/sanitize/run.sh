#!/bin/sh
# Compila el parser con gcc -fsanitize=address,undefined y lo ejecuta sobre
# examples/entrada.txt y los casos de tests/sanitize/casos/.
# Uso: tests/sanitize/run.sh [archivo...]   (variables: ZIG, CC, OUT)
set -eu

. "$(dirname "$0")/build.sh"
compile "$OUT/driver" "$ROOT/tests/sanitize/driver.c" "${CC:-gcc}" \
    -fsanitize=address,undefined,float-cast-overflow -fno-sanitize-recover=all \
    -fno-omit-frame-pointer -g -O1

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
