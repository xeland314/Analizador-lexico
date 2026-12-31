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
 * El 0 se escribe "NULLA" (en r"...", una N sola vale 5000).
 *
 * Rango: los valores de la calculadora son `double`, que solo representan
 * todos los enteros de forma exacta hasta 2^53. Por encima, un mismo double
 * corresponde a varios enteros (2^53 + 1 se redondea a 2^53) y el romano
 * mostraría cifras que el usuario no escribió. Por eso solo se convierten
 * los enteros "seguros": |parte entera| < 2^53, es decir, hasta
 * ±9 007 199 254 740 991. Internamente se trabaja con enteros de 64 bits.
 */

#include <stdint.h>

/** Límite exclusivo del valor absoluto representable: 2^53. */
#define ROMAN_LIMIT 9007199254740992.0
/** Mayor entero convertible: 2^53 - 1 = 9 007 199 254 740 991. */
#define ROMAN_MAX_SAFE 9007199254740991ULL
/** Máximo de rayas apiladas: 2^53 - 1 ≈ 9 × 10^15 lleva 5. */
#define ROMAN_MAX_BARS 5
#define ROMAN_LINE 128

/** Romano en varias líneas alineadas: `bars` líneas de rayas y las letras. */
typedef struct {
    int  bars;                              /* cuántas líneas de rayas hay */
    char lines[ROMAN_MAX_BARS][ROMAN_LINE]; /* lines[0] es la superior */
    char letters[ROMAN_LINE];               /* con '-' inicial si es negativo */
} RomanLines;

/**
 * @brief Calcula la representación romana de la parte entera de `num`.
 * @return 0 si tuvo éxito; -1 si es NaN, infinito o |parte entera| >= 2^53
 *         (ROMAN_LIMIT), pues entonces el double ya no es un entero exacto.
 */
int roman_format_lines(double num, RomanLines *out);

/**
 * @brief Convierte dígitos romanos (sin el prefijo r ni comillas) a decimal.
 * Insensible a mayúsculas; acepta el alfabeto extendido "YWUTSRQPONMDCLXVI"
 * e ignora los caracteres que no pertenecen a él.
 *
 * Equivale a (double)roman_to_u64(str): exacto mientras el valor no supere
 * ROMAN_MAX_SAFE (2^53 - 1); por encima, el double redondea.
 */
double roman_to_decimal(const char *str);

/**
 * @brief Igual que roman_to_decimal() pero devuelve el entero exacto,
 * acumulado en 64 bits (satura en UINT64_MAX). El analizador léxico lo usa
 * para rechazar literales r"..." mayores que ROMAN_MAX_SAFE antes de
 * convertirlos a double (su patrón solo admite hasta 399 999 999, así que
 * en la práctica nunca ocurre).
 */
uint64_t roman_to_u64(const char *str);

#endif /* ROMANS_H */
