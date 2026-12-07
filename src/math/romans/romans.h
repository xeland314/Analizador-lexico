#ifndef ROMANS_H
#define ROMANS_H

/**
 * @file romans.h
 * @brief Conversión entre números decimales y números romanos.
 *
 * Desde 4000 se usa el vínculo: cada raya '_' apilada sobre una letra la
 * multiplica por 1 000 (una raya: miles, dos: millones, tres: miles de
 * millones, ...). Las rayas se imprimen en líneas propias encima de las
 * letras, p. ej. 2 001 994 000:
 *
 *     __           <- 3 rayas: II  × 1 000 000 000
 *     ___          <- 2 rayas: I   × 1 000 000
 *     _________    <- 1 raya:  CMXCIV × 1 000
 *     IIICMXCIV
 *
 * El 0 se escribe "N" (nulla).
 */

/** Límite exclusivo del valor absoluto representable (4 × 10^18). */
#define ROMAN_LIMIT 4e18
/** Máximo de rayas apiladas: 10^18 lleva 6. */
#define ROMAN_MAX_BARS 6
#define ROMAN_LINE 128

/** Romano en varias líneas alineadas: `bars` líneas de rayas y las letras. */
typedef struct {
    int  bars;                              /* cuántas líneas de rayas hay */
    char lines[ROMAN_MAX_BARS][ROMAN_LINE]; /* lines[0] es la superior */
    char letters[ROMAN_LINE];               /* con '-' inicial si es negativo */
} RomanLines;

/**
 * @brief Calcula la representación romana de la parte entera de `num`.
 * @return 0 si tuvo éxito, -1 si está fuera de rango o es NaN.
 */
int roman_format_lines(double num, RomanLines *out);

/**
 * @brief Convierte dígitos romanos (sin el prefijo r ni comillas) a decimal.
 * Insensible a mayúsculas; acepta el alfabeto extendido "YWUTSRQPONMDCLXVI"
 * e ignora los caracteres que no pertenecen a él.
 */
double roman_to_decimal(const char *str);

#endif /* ROMANS_H */
