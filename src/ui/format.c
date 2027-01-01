#include <math.h>
#include <stdio.h>
#include <string.h>
#include "ui/format.h"

/* Los enteros por debajo salen con todas sus cifras (20! tiene 19). */
#define PLAIN_INTEGER_LIMIT 1e21

static int decimals = -1; /* -1: formato por defecto */
static int plain = 0;

char *format_number(char *out, size_t cap, double value)
{
    if (isnan(value))
        snprintf(out, cap, "nan"); /* sin el signo que añade glibc */
    else if (decimals >= 0)
        snprintf(out, cap, "%.*f", decimals, value);
    else if (fabs(value) < PLAIN_INTEGER_LIMIT && value == trunc(value))
        snprintf(out, cap, "%.0f", value);
    else
        snprintf(out, cap, "%.15g", value);
    /* Sin signo si se muestra un cero: "-0" -> "0", "-0.00" -> "0.00". */
    if (out[0] == '-' && out[1 + strspn(out + 1, "0.")] == '\0') memmove(out, out + 1, strlen(out));
    return out;
}

char *format_part(char *out, size_t cap, double value, double size)
{
    int noise = decimals < 0 && fabs(value) < size * 1e-15;
    return format_number(out, cap, noise ? 0 : value);
}

int format_set_decimals(double n)
{
    if (!(n >= 0 && n <= FORMAT_MAX_DECIMALS) || n != trunc(n)) return 0;
    decimals = (int)n;
    return 1;
}

void format_reset_decimals(void)
{
    decimals = -1;
}

void format_set_plain(void)
{
    plain = 1;
}

int format_is_plain(void)
{
    return plain;
}
