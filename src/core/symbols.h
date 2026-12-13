#ifndef SYMBOLS_H
#define SYMBOLS_H

/**
 * @file symbols.h
 * @brief Tabla de símbolos implementada en Zig (src/core/symbols.zig).
 */

/** Asigna una variable. @return 0 si es de solo lectura (ans). */
int    symbol_set(const char *name, double value);
double symbol_get(const char *name);
int    symbol_exists(const char *name);
void   symbol_remove(const char *name);
void   symbol_print_table(void);

/** Guarda el último resultado mostrado, que se lee como la variable ans. */
void   symbol_set_ans(double value);

/* Definiciones guardadas como "param1,param2|cuerpo". */
void        function_define(const char *name, const char *params, const char *body);
const char *function_get(const char *name);

#endif
