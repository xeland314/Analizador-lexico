#ifndef CONTEXT_H
#define CONTEXT_H

/**
 * @file context.h
 * @brief Tipos compartidos entre el parser, el lexer y el evaluador.
 */

#define MAX_ARGS 10

/** Valores de ParserContext.is_sub_eval. */
enum {
    EVAL_SESSION = 0, /* la consola o un archivo: muestra los resultados */
    EVAL_QUIET = 1,   /* cargar() desde una función: sin mostrarlos */
    EVAL_BODY = 2     /* cuerpo de función o de for: además, para al primer error */
};

/** Estado de una ejecución de yyparse (la principal o una sub-evaluación). */
typedef struct {
    double last_result; /* Último valor calculado */
    int is_sub_eval;    /* EVAL_*: distinto de 0 si no hay que mostrar resultados */
    int nlines;         /* Líneas analizadas */
    int skip;           /* > 0 dentro de una rama no elegida de if / ?: */
    int errors;         /* Líneas con errores */
} ParserContext;

/** Argumentos ya evaluados de una llamada f(a, b, ...). */
typedef struct {
    double vals[MAX_ARGS];
    int count; /* MAX_ARGS + 1 si la llamada llevaba demasiados */
} ArgList;

#endif
