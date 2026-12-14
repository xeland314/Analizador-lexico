#!/bin/sh
# Prueba un ejecutable ya compilado, tal como se publica: los tests de Zig
# enlazan otro programa, con otra libc, y no ven los fallos del binario final.
# Uso: tests/cli/run.sh [ruta/a/calculadora]
set -eu

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
CALC=${1:-$ROOT/zig-out/bin/calculadora}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
unset NO_COLOR CALC_MAX_CALLS
failures=0

# check NOMBRE ESPERADO OBTENIDO
check() {
    if [ "$2" = "$3" ]; then
        echo "ok     $1"
    else
        echo "FALLO  $1"
        printf '  esperado: %s\n  obtenido: %s\n' "$2" "$3"
        failures=$((failures + 1))
    fi
}

# La calculadora, sin los \r que añade Windows a cada línea.
calc() { "$CALC" "$@" | tr -d '\r'; }

# Código de salida de una orden, sin su salida.
status() { "$@" >/dev/null 2>&1 </dev/null && echo 0 || echo $?; }

if calc < "$ROOT/examples/entrada.txt" > "$TMP/salida.txt" && diff "$ROOT/examples/salida.txt" "$TMP/salida.txt"; then
    echo "ok     examples/salida.txt"
else
    echo "FALLO  examples/salida.txt (si el cambio es intencionado: make example)"
    failures=$((failures + 1))
fi

printf 'f(x) => {\n  t = x^2\n  t + 1\n}\nf(2)\n' > "$TMP/f.txt"
cp "$TMP/f.txt" "$TMP/función.txt"
printf '1 ++ 2\n' > "$TMP/mal.txt"

check "variables y funciones"  42   "$(printf 'x = 5\nf(a) => a * 2\nf(x) + 32\n' | calc --no-color | sed -n 's/^\t>>\t//p')"
check "-e"                     4    "$(calc -e '2 + 2')"
check "listas"                 "[2, 4] 6" "$(calc -e '2 * [1, 2]' -e 'sum(ans)' | xargs)"
check "-e con signo"           -3   "$(calc -e '-3')"
check "-e en UTF-8"            0.5  "$(calc -e 'sin(30º)')"
check "varios -e, con ans"     "4 12" "$(calc -e '2 + 2' -e 'ans * 3' | xargs)"
check "archivo con acentos"    "5 10" "$(calc "$TMP/función.txt" -e 'f(3)' | xargs)"
check "archivo y -e"           "5 10" "$(calc "$TMP/f.txt" -e 'f(3)' | xargs)"
check "--version"              calculadora "$(calc --version | cut -d' ' -f1)"
check "--no-color"             0    "$(calc --no-color "$TMP/f.txt" | grep -c "$(printf '\033')" || true)"
check "NO_COLOR"               0    "$(echo help | NO_COLOR=1 "$CALC" | grep -c "$(printf '\033')" || true)"
check "salida: correcto"       0    "$(status "$CALC" "$TMP/f.txt")"
check "salida: -e con error"   1    "$(status "$CALC" -e '1 ++ 2')"
check "salida: archivo con error" 1 "$(status "$CALC" "$TMP/mal.txt")"
check "salida: no hay archivo" 1    "$(status "$CALC" "$TMP/no-existe.txt")"
check "salida: opción errónea" 2    "$(status "$CALC" --nada)"
check "salida: -e sin valor"   2    "$(status "$CALC" -e)"

[ "$failures" -eq 0 ] || { echo "cli: $failures fallos"; exit 1; }
echo "cli: todo correcto"
