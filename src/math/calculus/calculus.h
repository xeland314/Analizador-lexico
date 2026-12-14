#ifndef CALCULUS_H
#define CALCULUS_H

/**
 * @file calculus.h
 * @brief Funciones de orden superior: su primer argumento es el NOMBRE de una
 *        función de una variable (de usuario o predefinida) o una expresión en x.
 *
 * El lexer reconoce la cabecera completa ("deriv(f," / "plot(x^2 - 1,") y la
 * pasa aquí tal cual en `head`; `args` son el resto de argumentos ya evaluados.
 *
 * Un nombre suelto es la función con ese nombre; si no la hay, vale como
 * expresión solo si es x, una constante o una variable que existe (así un
 * nombre mal escrito es un error y no la función 0).
 *
 * Un error dentro de la expresión se cuenta en `ctx` y deja sin efecto el
 * resto de la línea, como cualquier otro error de sintaxis.
 */

#include "core/context.h"

/**
 * deriv(f, x)        derivada por diferencias centradas de 5 puntos
 * integral(f, a, b)  Simpson adaptativo
 * sum(f, a, b)       f(i) sumado para los enteros i de a a b
 * @return el resultado, o NAN (con un mensaje) si algo no cuadra.
 */
double higher_order_call(ParserContext *ctx, const char *head, const ArgList *args);

/**
 * sum(i, a, b, expr): expr sumada para los enteros i de a a b. `call` es la
 * llamada completa, que se guarda como texto porque expr se evalúa varias
 * veces; i es local a la suma.
 */
double sum_expression(ParserContext *ctx, const char *call);

/** Si `kind` es deriv, integral, sum o plot, muestra su uso y devuelve 1. */
int higher_order_usage(const char *kind);

/** plot(f, a, b): dibuja f en [a, b] con caracteres ASCII (60x20). */
void plot_function(ParserContext *ctx, const char *head, const ArgList *args);

#endif
