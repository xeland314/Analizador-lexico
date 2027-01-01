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
check "r\"nulla\" es 0"        "0 0 5000" "$(calc -e 'r"nulla"' -e 'R"NULLA"' -e 'r"N"' | xargs)"
check "rom(0)"                 "ROM: NULLA" "$(calc --no-color -e 'rom(0)' | xargs)"
check "bin sin cortar"         "BIN: 0.00000000000000001" "$(calc --no-color -e 'bin(2^-17)' | xargs)"
check "base 3: 16 cifras"      "TER: 0.1111111111111111" "$(calc --no-color -e 'trn(0.5)' | xargs)"
for base in 'bin b' 'ctn c' 'oct o' 'hex h'; do
    cifras=$(calc --no-color -e "${base% *}(0.1)" | xargs | cut -d' ' -f2)
    check "${base% *}: ida y vuelta" 1 "$(calc -e "${base#* }\"$cifras\" == 0.1")"
done
check "for: corchete sin cerrar" 1 "$(printf 'for (x in [1, 2) { x }\n' | calc --no-color 2>&1 | grep -c 'for detenido')"
# Cada # queda sin cerrar en su línea: al unirlas no forman un comentario.
check "for: # sin cerrar"      1    "$(printf 'for (x in [1 # a,\n 2 # , 3]) { x }\n' | calc --no-color 2>&1 | grep -c 'for detenido')"
check "--version"              calculadora "$(calc --version | cut -d' ' -f1)"
check "--no-color"             0    "$(calc --no-color "$TMP/f.txt" | grep -c "$(printf '\033')" || true)"
check "NO_COLOR"               0    "$(echo help | NO_COLOR=1 "$CALC" | grep -c "$(printf '\033')" || true)"
check "salida: correcto"       0    "$(status "$CALC" "$TMP/f.txt")"
check "salida: -e con error"   1    "$(status "$CALC" -e '1 ++ 2')"
check "salida: archivo con error" 1 "$(status "$CALC" "$TMP/mal.txt")"
printf 'f(x) => x +\nf(1)\n' > "$TMP/mal-f.txt"
printf 'for (i = 0; i < 2; i++) { 1 + }\n' > "$TMP/mal-for.txt"
check "salida: función con error" 1 "$(status "$CALC" "$TMP/mal-f.txt")"
check "salida: for en un archivo" 1 "$(status "$CALC" "$TMP/mal-for.txt")"
check "salida: error y luego bien" 1 "$(status "$CALC" "$TMP/mal-for.txt" -e '1 + 1')"
# Un solo -e con un error que no corta el análisis.
for expr in 'for (i = 0; i < 2; i++) { 1 + }' 'for (x in [1, 2) { x }' 'for (i = 0; i < 2) { 1 }' \
            'for (ans in [1]) { 1 }' 'cargar("no-existe.txt")' '[1, 2] + [1, 2, 3]' \
            'sum(nada, 1, 2)' 'deriv(sin)' 'decimales(99)'; do
    check "salida 1: $expr"    1    "$(status "$CALC" -e "$expr")"
done
for expr in '1/0' 'sqrt(-1)' 'for (i = 0; i < 2; i++) { }' 'if (0) { cargar("no-existe.txt") }'; do
    check "salida 0: $expr"    0    "$(status "$CALC" -e "$expr")"
done
# Límites: antes se cerraba o no terminaba. El 7 demuestra que se sigue.
n_veces() { awk -v n="$1" -v s="$2" 'BEGIN { while (n-- > 0) printf "%s", s }'; }
{ printf 1; n_veces 100000 '+1'; printf ' 2\n7\n'; } > "$TMP/larga.txt"
{ n_veces 1500 'for (i in [1]) { '; printf 1; n_veces 1500 ' }'; printf '\n7\n'; } > "$TMP/anidados.txt"
printf 'sum(sqrt, 1e17, 1e17)\nsum(i, 2^53, 2^53 + 2, 1)\n7\n' > "$TMP/sum.txt"
check "error en una línea muy larga" 7 "$(calc "$TMP/larga.txt" -e 0 2>/dev/null | sed -n 1p)"
check "el ^ en una línea muy larga"  1 "$(calc "$TMP/larga.txt" -e 0 2>&1 | grep -c '1+1+1 2$')"
check "1500 for anidados"      1    "$(calc "$TMP/anidados.txt" -e 0 2>&1 | grep -c 'más de 256 for')"
check "1500 for anidados: sigue" 7  "$(calc "$TMP/anidados.txt" -e 0 2>/dev/null | sed -n 1p)"
check "sum con límites enormes" "nan nan 7 0" "$(calc "$TMP/sum.txt" -e 0 2>/dev/null | xargs)"
check "imaginarios"            "2i -1 + 0i nan" "$(calc -e 'imaginarios(i)' -e 'sqrt(-4)' -e 'exp(i*pi)' -e 'imaginarios()' -e 'sqrt(-1)' | xargs)"
check "salida 1: 2i sin activar" 1  "$(status "$CALC" -e 2i)"
check "ordenar(1 + i)"         nan  "$(calc -e 'imaginarios(i)' -e 'ordenar(1 + i)' 2>/dev/null)"
# Por la entrada estándar: los mismos códigos que con un archivo.
status_stdin() { "$CALC" < "$1" >/dev/null 2>&1 && echo 0 || echo $?; }
printf '1 ++ 2\n3 + 4\nexit\n' > "$TMP/mal-exit.txt"
printf '1 +' > "$TMP/mal-fin.txt"
printf '1/0\n' > "$TMP/inf.txt"
for f in mal mal-f mal-for mal-exit mal-fin; do
    check "salida 1: < $f.txt" 1    "$(status_stdin "$TMP/$f.txt")"
done
check "salida 0: < f.txt"      0    "$(status_stdin "$TMP/f.txt")"
check "salida 0: < inf.txt"    0    "$(status_stdin "$TMP/inf.txt")"
check "salida 0: < entrada.txt" 0   "$(status_stdin "$ROOT/examples/entrada.txt")"
check "salida: no hay archivo" 1    "$(status "$CALC" "$TMP/no-existe.txt")"
check "salida: opción errónea" 2    "$(status "$CALC" --nada)"
check "salida: -e sin valor"   2    "$(status "$CALC" -e)"

[ "$failures" -eq 0 ] || { echo "cli: $failures fallos"; exit 1; }
echo "cli: todo correcto"
