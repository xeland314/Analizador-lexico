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
 * Una misma función puede existir con varias aridades (round(x), round(x, n);
 * random(), random(a, b)); las variádicas (min, max, gcd, lcm) aceptan
 * cualquier `count` >= 1.
 * @return 1 y deja el resultado en `out` si existe una función con ese
 *         nombre y esa aridad; 0 en otro caso.
 */
int evaluate_builtin(const char *name, const double *args, int count, double *out);

/**
 * ¿Existe alguna función predefinida con ese nombre (sin distinguir
 * mayúsculas), con cualquier aridad?
 * @return 1 si existe, 0 en otro caso.
 */
int builtin_exists(const char *name);

/** ¿`name` es, sin distinguir mayúsculas, uno de los alias de "sin|sen"? */
int builtin_name_matches(const char *name, const char *names);

/** ¿Acepta cualquier cantidad de argumentos (min, max, gcd, lcm)? */
int builtin_is_variadic(const char *name);

/**
 * Alias de la i-ésima función predefinida, separados por '|' ("sin|sen"),
 * o NULL al pasar del final. Un nombre con varias aridades aparece en varias
 * filas; quien lo consuma debe deduplicar. Lo usa el autocompletado del editor de línea.
 */
const char *builtin_names_at(size_t i);

#endif
