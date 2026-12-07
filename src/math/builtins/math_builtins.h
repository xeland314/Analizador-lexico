#ifndef MATH_BUILTINS_H
#define MATH_BUILTINS_H

#include <stddef.h>

/**
 * @file math_builtins.h
 * @brief Funciones matemáticas predefinidas (sin, cos, sqrt, ...).
 */

/** Factorial generalizado: x! = gamma(x + 1). */
double factorial(double x);

/**
 * Evalúa la función predefinida `name` (sin distinguir mayúsculas).
 * @return 1 y deja el resultado en `out` si existe una función con ese
 *         nombre y esa aridad; 0 en otro caso.
 */
int evaluate_builtin(const char *name, const double *args, int count, double *out);

/**
 * Alias de la i-ésima función predefinida, separados por '|' ("sin|sen"),
 * o NULL al pasar del final. Lo usa el autocompletado del editor de línea.
 */
const char *builtin_names_at(size_t i);

#endif
