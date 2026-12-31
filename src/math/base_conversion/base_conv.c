#include <stdio.h>
#include <string.h>
#include <ctype.h>
#include <math.h>
#include "base_conv.h"
#include "math/romans/romans.h"
#include "ui/colors.h"
#include "ui/format.h"

/* Cifras tras el punto en las bases que no son potencia de 2: casi ninguna
   fracción termina en ellas y a partir de aquí domina el redondeo. */
#define FRACTION_DIGITS 16

int base_from_prefix(char prefix)
{
    switch (tolower((unsigned char)prefix)) {
        case 'b': return 2;
        case 't': return 3;
        case 'c': return 4;
        case 'q': case 'p': return 5;
        case 'x': return 6;
        case 's': return 7;
        case 'o': return 8;
        case 'n': return 9;
        case 'h': return 16;
        default:  return 0;
    }
}

static int digit_value(char c)
{
    if (isdigit((unsigned char)c)) return c - '0';
    c = (char)tolower((unsigned char)c);
    return (c >= 'a' && c <= 'f') ? c - 'a' + 10 : -1;
}

static char digit_char(int d) { return (char)(d < 10 ? '0' + d : 'A' + d - 10); }

int parse_based_literal(const char *text, double *out)
{
    int base = base_from_prefix(text[0]);
    double value = 0, scale = 1;
    int fraction = 0;

    /* text = <prefijo> '"' dígitos ['.' dígitos] '"' */
    for (const char *p = text + 2; *p && *p != '"'; p++) {
        if (*p == '.') { fraction = 1; continue; }
        int d = digit_value(*p);
        if (d < 0 || d >= base) return 0;
        if (fraction) value += d * (scale /= base);
        else          value = value * base + d;
    }
    *out = value;
    return 1;
}

static void print_in_base(double num, int base)
{
    char digits[80];
    int n = 0;
    double integral;
    double frac = modf(fabs(num), &integral);
    /* La parte entera tiene que caber en 64 bits (y no ser inf/NaN):
       convertir un double fuera de rango a entero es indefinido. */
    if (!(integral < 18446744073709551616.0)) {
        puts("Sin representación.");
        return;
    }
    unsigned long long whole = (unsigned long long)integral;

    if (num < 0) putchar('-');
    do {
        digits[n++] = digit_char((int)(whole % base));
        whole /= base;
    } while (whole > 0);
    while (n > 0) putchar(digits[--n]);

    if (frac > 0) {
        putchar('.');
        /* Un double es una fracción binaria: en base 2, 4, 8 o 16 cada paso es
           exacto y el resto llega a 0, así que se escriben todas las cifras
           (formal/, fraccion_exacta). */
        int exact = (base & (base - 1)) == 0;
        for (int i = 0; (exact || i < FRACTION_DIGITS) && frac > 0; i++) {
            frac *= base;
            int d = (int)frac;
            frac -= d;
            putchar(digit_char(d));
        }
    }
    putchar('\n');
}

static const char *label(int base)
{
    static const char *names[] = {
        [2] = "BIN", [3] = "TER", [4] = "CUA", [5] = "QUI", [6] = "SEN",
        [7] = "HEP", [8] = "OCT", [9] = "NON", [10] = "DEC", [16] = "HEX",
        [BASE_ROMAN] = "ROM",
    };
    return names[base];
}

/* Las rayas del vínculo van en líneas propias, alineadas con las letras
   que siguen a la etiqueta "\tROM:\t" (es decir, tras dos tabuladores). */
static void print_roman(double num)
{
    RomanLines r;
    int ok = roman_format_lines(num, &r) == 0;
    for (int i = 0; ok && i < r.bars; i++) printf("\t\t%s\n", r.lines[i]);
    printf("%s\t%s:\t%s%s\n", NROJO, label(BASE_ROMAN), NORMAL, ok ? r.letters : "Sin representación.");
}

void print_conversion(int base, double num)
{
    if (base == BASE_ALL) {
        static const int all[] = { 2, 3, 4, 5, 6, 7, 8, 9, 10, 16, BASE_ROMAN };
        for (size_t i = 0; i < sizeof all / sizeof *all; i++)
            print_conversion(all[i], num);
        return;
    }

    if (base == BASE_ROMAN) {
        print_roman(num);
        return;
    }
    printf("%s\t%s:\t%s", NROJO, label(base), NORMAL);
    char text[FORMAT_BUFFER];
    if (base == 10) puts(format_number(text, sizeof text, num));
    else            print_in_base(num, base);
}
