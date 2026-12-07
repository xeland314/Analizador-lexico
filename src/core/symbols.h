#ifndef SYMBOLS_H
#define SYMBOLS_H

/**
 * @file symbols.h
 * @brief Tabla de símbolos implementada en Zig (src/core/symbols.zig).
 */

void   symbol_set(const char *name, double value);
double symbol_get(const char *name);
int    symbol_exists(const char *name);
void   symbol_remove(const char *name);
void   symbol_print_table(void);

/* Definiciones guardadas como "param1,param2|cuerpo". */
void        function_define(const char *name, const char *params, const char *body);
const char *function_get(const char *name);

#endif
