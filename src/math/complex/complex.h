#ifndef COMPLEX_NUMBERS_H
#define COMPLEX_NUMBERS_H

/**
 * @file complex.h
 * @brief Operaciones con números complejos (experimental).
 *
 * Un Value con imag == 0 es un número real y no pasa por aquí, salvo que esté
 * activado imaginarios(i) y la operación no tenga resultado real: sqrt(-1).
 */

#include "core/value.h"

/** ¿Está activado imaginarios(...)? */
int complex_active(void);

/** a op b para + - * / ^ == !=. Con los demás operadores, error y NAN. */
Value complex_operate(int op, Value a, Value b);

/**
 * sqrt, exp, log, sin, cos, abs, re, im, conj o arg de `z` (sin distinguir
 * mayúsculas).
 * @return 1 y el resultado en *out, o 0 si `name` no es una de ellas.
 */
int complex_evaluate(const char *name, Value z, Value *out);

/** ¿Es re, im, conj o arg, que no existen como predefinidas reales? */
int complex_function_exists(const char *name);

#endif
