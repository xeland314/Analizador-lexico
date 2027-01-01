#ifndef FORMAT_H
#define FORMAT_H

/**
 * @file format.h
 * @brief Formato con el que se muestran los números.
 */

#include <stddef.h>

/** Máximo de decimales que admite decimales(n). */
#define FORMAT_MAX_DECIMALS 16

/** Cabe cualquier double, también 1e308 con todos los decimales. */
#define FORMAT_BUFFER 352

/**
 * Escribe `value` en `out`. Por defecto, los enteros menores que 1e21 salen
 * completos y el resto con 15 cifras significativas, sin ceros de relleno:
 * 4, 0.333333333333333, 1e+30. Tras format_set_decimals(n), con n decimales.
 * @return `out`.
 */
char *format_number(char *out, size_t cap, double value);

/**
 * Una parte de un número complejo cuya parte mayor mide `size`: como
 * format_number, pero sin decimales(n) lo que queda por debajo de las 15 cifras
 * de la mayor es 0.
 */
char *format_part(char *out, size_t cap, double value, double size);

/**
 * Fija el número de decimales: un entero de 0 a FORMAT_MAX_DECIMALS.
 * @return 1 si `n` es válido; 0 (y no cambia nada) si no.
 */
int format_set_decimals(double n);

/** Vuelve al formato por defecto. */
void format_reset_decimals(void);

/** Salida para scripts (opción -e): solo los valores, sin ">>" ni avisos. */
void format_set_plain(void);
int  format_is_plain(void);

#endif
