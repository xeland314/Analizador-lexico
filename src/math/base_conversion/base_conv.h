#ifndef BASE_CONV_H
#define BASE_CONV_H

/**
 * @file base_conv.h
 * @brief Lectura de literales en otras bases y conversión de resultados.
 */

/* Códigos de "base" especiales que entrega el lexer en el token CONV. */
#define BASE_ALL   0 /* convertir(n): todas las bases */
#define BASE_ROMAN 1 /* rom(n) */

/** Base asociada al prefijo de un literal (b, t, c, q/p, x, s, o, n, h); 0 si no hay. */
int base_from_prefix(char prefix);

/**
 * Lee un literal con prefijo de base, p. ej. b"101.1" u H"FF".
 * @return 1 si todos los dígitos son válidos para la base; 0 en otro caso.
 */
int parse_based_literal(const char *text, double *out);

/** Imprime `num` en la base indicada (2-16, BASE_ROMAN o BASE_ALL) con su etiqueta. */
void print_conversion(int base, double num);

#endif
