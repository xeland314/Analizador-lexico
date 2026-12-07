#ifndef CALCULUS_H
#define CALCULUS_H

/**
 * @file calculus.h
 * @brief Funciones de orden superior: reciben el NOMBRE de una función de
 *        una variable (de usuario o predefinida) y la evalúan numéricamente.
 *
 * El lexer reconoce la cabecera completa ("deriv(f," / "plot(f,") y la pasa
 * aquí tal cual en `head`; `args` son el resto de argumentos ya evaluados.
 */

#include "core/context.h"

/**
 * deriv(f, x)        derivada por diferencias centradas de 5 puntos
 * integral(f, a, b)  Simpson adaptativo
 * sum(f, a, b)       f(i) sumado para los enteros i de a a b
 * @return el resultado, o NAN (con un mensaje) si algo no cuadra.
 */
double higher_order_call(const char *head, const ArgList *args);

/** plot(f, a, b): dibuja f en [a, b] con caracteres ASCII (60x20). */
void plot_function(const char *head, const ArgList *args);

#endif
