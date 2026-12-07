#ifndef FUNCTIONS_H
#define FUNCTIONS_H

/**
 * @file functions.h
 * @brief Definición y llamada de funciones (de usuario y predefinidas).
 */

#include "core/context.h"

/**
 * Registra una función a partir de la definición completa que reconoce el
 * lexer, p. ej. "f(a, b) => {a*b}".
 */
void function_define_from_text(const char *text);

/**
 * Evalúa name(args...): primero las funciones predefinidas, luego las de
 * usuario y, si `name` es una variable, la multiplicación implícita x(n) = x*n.
 */
double function_call(const char *name, const ArgList *args);

#endif
