#!/bin/sh
# Entradas aleatorias guiadas por cobertura, con ASan y UBSan (ver fuzz.c).
# Necesita clang con libFuzzer.
# Uso: tests/sanitize/fuzz.sh                 prueba entradas nuevas
#      tests/sanitize/fuzz.sh ARCHIVO...      repite las que fallaron
# Variables: SECONDS_MAX (60), JOBS (la mitad de los núcleos), CLANG, ZIG, OUT
set -eu

. "$(dirname "$0")/build.sh"
# Con menos vueltas: interesan las entradas distintas, no los cálculos largos.
compile "$OUT/fuzz" "$ROOT/tests/sanitize/fuzz.c" "${CLANG:-clang}" \
    -fsanitize=fuzzer,address,undefined,float-cast-overflow -fno-sanitize-recover=all \
    -fno-omit-frame-pointer -g -O1 \
    -DLOOP_MAX_ITERATIONS=300 -DSUM_MAX_TERMS=300 -DSIMPSON_EVALS=300

export UBSAN_OPTIONS=${UBSAN_OPTIONS:-print_stacktrace=1:halt_on_error=1}

if [ $# -gt 0 ]; then
    FUZZ_SHOW=1 "$OUT/fuzz" -timeout=10 "$@"
    exit
fi

# Semillas: cada línea de los casos y del ejemplo ('@': texto tal cual).
SEEDS="$OUT/semillas"
mkdir -p "$SEEDS" "$OUT/corpus"
awk -v dir="$SEEDS" 'NF { f = dir "/" ++n; printf "@%s\n", $0 > f; close(f) }' \
    "$ROOT/examples/entrada.txt" "$ROOT"/tests/sanitize/casos/*.txt

JOBS=${JOBS:-$(( ($(getconf _NPROCESSORS_ONLN) + 1) / 2 ))}
cd "$OUT" # los fallos se guardan aquí: crash-*, timeout-*, oom-*
# La memoria perdida la detecta fuzz.c, que sabe qué es estado de la sesión.
./fuzz -fork="$JOBS" -max_total_time="${SECONDS_MAX:-60}" -max_len=400 -timeout=10 \
    -detect_leaks=0 -close_fd_mask=2 corpus "$SEEDS"
echo "fuzz: sin fallos"
