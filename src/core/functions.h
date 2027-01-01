#ifndef FUNCTIONS_H
#define FUNCTIONS_H

/**
 * @file functions.h
 * @brief Definición y llamada de funciones (de usuario y predefinidas).
 */

#include "core/context.h"

/**
 * Registra una función a partir de la definición completa que reconoce el
 * lexer, p. ej. "f(a, b) => {a*b}". El cuerpo puede ocupar varias líneas.
 */
void function_define_from_text(const char *text);

/**
 * Evalúa name(args...): primero las funciones predefinidas, luego las de
 * usuario, luego las de listas (lists.h: así no cambian un programa que ya
 * definía su propia `media`) y, si `name` es una variable, la multiplicación
 * implícita x(n) = x*n. Los argumentos siguen siendo de quien llama.
 */
Value function_call(const char *name, const ArgList *args);

/**
 * Evalúa `source` con la variable local `var` (NULL: sin ella) igual a
 * `value`. Ve las variables de quien la llama. Cuenta como una llamada más
 * para los límites de llamadas y de recursión, cuyos mensajes dicen `name`.
 * Suma a *errors los errores de `source`.
 * @return el valor, o NAN si hubo errores o se superó un límite.
 */
Value expression_eval(const char *name, const char *source, const char *var, double value, int *errors);

/** ¿Se abandonó ya la línea (por un límite o un error, con su mensaje)? */
int function_aborted(void);

/** Pone a cero el contador de llamadas; al terminar cada línea tecleada. */
void function_budget_reset(void);

/**
 * Asigna una variable (ver symbol_set) y avisa si es de solo lectura.
 * @return 1 si se asignó.
 */
int variable_set(const char *name, const Value *value);

/**
 * name[index] = value, o con el operador `op` (ver value_set_item). Avisa si
 * no se puede.
 * @return 1 si se asignó.
 */
int variable_set_item(const char *name, Value index, int op, Value value, double *old, double *now);

/**
 * Analiza y ejecuta `source` (una o varias líneas) con un yyparse anidado,
 * como si se hubiera tecleado. `is_sub_eval` es un valor EVAL_* (ver
 * context.h). Suma a *errors (si no es NULL) las líneas con errores de sintaxis
 * o, si no hubo, 1 si se mostró algún otro error.
 */
void source_eval(const char *source, int is_sub_eval, int *errors);

/**
 * Como source_eval, con el contexto que prepara quien llama (is_sub_eval,
 * in_loop, in_function). Al volver, ctx tiene el resultado, las líneas con
 * errores y el salto (break, continue o return) que quedó pendiente; hay que
 * soltarlo con context_release.
 */
void source_run(const char *source, ParserContext *ctx);

#endif
