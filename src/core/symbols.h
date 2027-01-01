#ifndef SYMBOLS_H
#define SYMBOLS_H

/**
 * @file symbols.h
 * @brief Tabla de símbolos implementada en Zig (src/core/symbols.zig).
 *
 * Hay una tabla global y una pila de ámbitos, uno por llamada a una función
 * de usuario o evaluación de una expresión en línea. Dentro de un ámbito se ven sus variables locales y las
 * globales, pero no las locales de quien hizo la llamada.
 */

#include "core/value.h"

/* Las funciones que reciben un valor guardan su propia referencia. */

/**
 * Asigna una variable: la local si existe; si no, la global si existe; y si
 * no hay ninguna, crea una local (dentro de una función) o una global.
 * @return 1, o 0 si `name` es de solo lectura (ans, o la unidad imaginaria en el
 *         nivel global) y no se ha asignado.
 */
int    symbol_set(const char *name, const Value *value);
/** Crea o reemplaza una variable local del ámbito actual (parámetros). */
void   symbol_set_local(const char *name, const Value *value);
/** Deja en *out el valor, que hay que liberar; una variable sin asignar vale 0. */
void   symbol_get(const char *name, Value *out);
/** La variable en la tabla, para cambiar un elemento; NULL si no existe o es de solo lectura. */
Value *symbol_ref(const char *name);
int    symbol_exists(const char *name);
void   symbol_remove(const char *name);
void   symbol_print_table(void);

/** Guarda el último resultado mostrado, que se lee como la variable ans. */
void   symbol_set_ans(const Value *value);

/**
 * imaginarios(name): `name` pasa a ser la unidad imaginaria, de solo lectura.
 * Tapa a una global con ese nombre, pero no a las locales de una función. NULL:
 * la desactiva. @return 1, o 0 si no puede ser `name` (ans) o falta memoria.
 */
int         symbol_set_imaginary(const char *name);
int         symbol_imaginary_active(void);
/** El último nombre que tuvo, para escribir los complejos ("i" si ninguno). */
const char *symbol_imaginary_name(void);

/** Abre un ámbito local vacío (al llamar a una función). */
void   symbol_scope_push(void);
/** Abre un ámbito que trabaja directamente con las globales (cargar). */
void   symbol_scope_push_global(void);
/**
 * Abre un ámbito que ve también las variables locales del actual y declara en
 * él `name` (la variable de una expresión en línea: sum(i, 1, n, expr)).
 */
void   symbol_scope_push_inner(const char *name, double value);
/** Cierra el ámbito actual y descarta sus variables locales. */
void   symbol_scope_pop(void);

/* Definiciones guardadas como "param1,param2|cuerpo". */
void        function_define(const char *name, const char *params, const char *body);
const char *function_get(const char *name);

#endif
