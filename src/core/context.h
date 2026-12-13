#ifndef CONTEXT_H
#define CONTEXT_H

/**
 * @file context.h
 * @brief Tipos compartidos entre el parser, el lexer y el evaluador.
 */

#define MAX_ARGS 10

/** Estado de una ejecución de yyparse (la principal o una sub-evaluación). */
typedef struct {
    double last_result; /* Último valor calculado */
    int is_sub_eval;    /* 1 si evaluamos el cuerpo de una función de usuario */
    int nlines;         /* Líneas analizadas */
    int skip;           /* > 0 dentro de una rama no elegida de if / ?: */
    int errors;         /* Líneas descartadas por errores de sintaxis */
} ParserContext;

/** Argumentos ya evaluados de una llamada f(a, b, ...). */
typedef struct {
    double vals[MAX_ARGS];
    int count; /* MAX_ARGS + 1 si la llamada llevaba demasiados */
} ArgList;

#endif
