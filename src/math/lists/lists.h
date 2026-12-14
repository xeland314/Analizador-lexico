#ifndef LISTS_H
#define LISTS_H

/**
 * @file lists.h
 * @brief Funciones sobre listas, y las predefinidas aplicadas a listas.
 */

#include "core/context.h"

/**
 * Evalúa una función de math_builtins.h con cualquier tipo de argumentos. Con
 * listas, las de 1 o 2 argumentos se aplican a cada elemento (sqrt(v),
 * round(v, 2)) y las variádicas (min, max, gcd, lcm) toman todos los elementos.
 * @return 1 y el resultado en *out, o 0 si no existe con esa aridad.
 */
int evaluate_builtin_values(const char *name, const ArgList *args, Value *out);

/**
 * Evalúa len, ordenar, media o sum (con un solo argumento). Los nombres se
 * distinguen sin mayúsculas. Igual que evaluate_builtin_values.
 */
int evaluate_list_function(const char *name, const ArgList *args, Value *out);

/** ¿Es una de ellas, con cualquier cantidad de argumentos? */
int list_function_exists(const char *name);

#endif
