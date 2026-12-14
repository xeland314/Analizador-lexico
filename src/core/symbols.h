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

/**
 * Asigna una variable: la local si existe; si no, la global si existe; y si
 * no hay ninguna, crea una local (dentro de una función) o una global.
 * @return 1, o 0 si `name` es de solo lectura (ans) y no se ha asignado.
 */
int    symbol_set(const char *name, double value);
/** Crea o reemplaza una variable local del ámbito actual (parámetros). */
void   symbol_set_local(const char *name, double value);
double symbol_get(const char *name);
int    symbol_exists(const char *name);
void   symbol_remove(const char *name);
void   symbol_print_table(void);

/** Guarda el último resultado mostrado, que se lee como la variable ans. */
void   symbol_set_ans(double value);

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
