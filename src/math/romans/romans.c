/**
 * @file romans.c
 * @brief Implementación de la conversión decimal <-> romano.
 */
#include "romans.h"

#include <ctype.h>
#include <math.h>
#include <stdint.h>
#include <string.h>

#define GROUP_LEN 16 /* el grupo más largo (1..3999) es MMMDCCCLXXXVIII: 15 letras */

/* Tabla clásica (con pares sustractivos) para valores de 1 a 3999. */
static const int   valores_base[]  = {1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1};
static const char *simbolos_base[] = {"M", "CM", "D", "CD", "C", "XC", "L", "XL", "X", "IX", "V", "IV", "I"};

/* Escribe `n` (0..3999) en romano clásico en `out` (GROUP_LEN bytes). */
static void grupo(unsigned n, char out[GROUP_LEN])
{
    out[0] = '\0';
    for (size_t i = 0; i < sizeof valores_base / sizeof *valores_base; i++)
        for (; n >= (unsigned)valores_base[i]; n -= valores_base[i])
            strcat(out, simbolos_base[i]);
}

int roman_format_lines(double num, RomanLines *out)
{
    memset(out, 0, sizeof *out);

    /* Solo enteros exactos en double: |n| < 2^53 (NaN e infinito fallan la comparación). */
    double entero = trunc(num);
    if (!(fabs(entero) < ROMAN_LIMIT)) return -1;

    uint64_t n = (uint64_t)fabs(entero);
    if (n == 0) {
        strcpy(out->letters, "NULLA"); /* "N" sola es 5000 en r"..." */
        return 0;
    }

    /* Grupos de tres cifras: grupos[k] se multiplica por 1000^k y lleva k rayas.
       Por debajo de 4000 se escribe en romano clásico (con M's), sin rayas. */
    unsigned grupos[ROMAN_MAX_BARS + 1] = {0};
    int niveles = 0;
    if (n < 4000) {
        grupos[0] = (unsigned)n;
    } else {
        for (; n > 0; n /= 1000) grupos[niveles++] = (unsigned)(n % 1000);
        niveles--; /* índice del grupo más alto = número máximo de rayas */
    }
    out->bars = niveles;

    /* Letras: del grupo más alto al más bajo. ancho[k] = columnas que ocupan
       los grupos k y superiores, es decir, el largo de la línea con k rayas. */
    size_t ancho[ROMAN_MAX_BARS + 1];
    if (entero < 0) strcat(out->letters, "-");
    size_t signo = strlen(out->letters);
    for (int k = niveles; k >= 0; k--) {
        char g[GROUP_LEN];
        grupo(grupos[k], g);
        strcat(out->letters, g);
        ancho[k] = strlen(out->letters);
    }

    /* lines[0] es la línea superior (más rayas); la última, la de una raya. */
    for (int k = niveles; k >= 1; k--) {
        char *linea = out->lines[niveles - k];
        memset(linea, ' ', signo);
        memset(linea + signo, '_', ancho[k] - signo);
    }
    return 0;
}

uint64_t roman_to_u64(const char *str)
{
    /* Alfabeto extendido del analizador léxico para escribir romanos grandes en ASCII. */
    static const char     simbolos[] = "YWUTSRQPONMDCLXVI";
    static const uint64_t valores[]  = {
        100000000, 50000000, 10000000, 5000000, 1000000, 500000,
        100000, 50000, 10000, 5000, 1000, 500, 100, 50, 10, 5, 1
    };

    uint64_t total = 0, anterior = 0;
    if (str == NULL) return 0;

    /* Recorrido izquierda a derecha: si un símbolo supera al anterior,
       el anterior debía restarse (se sumó una vez, se resta dos veces).
       No hay desbordamiento por abajo: un símbolo mayor que otro vale al menos
       el doble, luego v - 2*anterior >= 0 (formal/, sin_desborde_inferior). */
    for (const char *p = str; *p; p++) {
        const char *pos = strchr(simbolos, toupper((unsigned char)*p));
        if (pos == NULL) continue;      /* ignora ajenos */
        uint64_t v = valores[pos - simbolos];
        if (total > UINT64_MAX - v) return UINT64_MAX; /* satura */
        total += v;
        if (v > anterior) total -= 2 * anterior;
        anterior = v;
    }
    return total;
}

double roman_to_decimal(const char *str)
{
    return (double)roman_to_u64(str);
}
