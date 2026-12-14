#ifndef CONTEXT_H
#define CONTEXT_H

/**
 * @file context.h
 * @brief Tipos compartidos entre el parser, el lexer y el evaluador.
 */

#include "core/value.h"

#define MAX_ARGS 10

/** Valores de ParserContext.is_sub_eval. */
enum {
    EVAL_SESSION = 0, /* la consola o un archivo: muestra los resultados */
    EVAL_QUIET = 1,   /* cargar() desde una función: sin mostrarlos */
    EVAL_BODY = 2     /* cuerpo de función o de for: además, para al primer error */
};

/** Valores de ParserContext.jump. */
enum {
    JUMP_NONE = 0,
    JUMP_BREAK,
    JUMP_CONTINUE,
    JUMP_RETURN,
    JUMP_ERROR /* sentencia no válida: se anula el resto de la línea */
};

/** Estado de una ejecución de yyparse (la principal o una sub-evaluación). */
typedef struct {
    Value last_result;  /* Último valor calculado */
    int is_sub_eval;    /* EVAL_*: distinto de 0 si no hay que mostrar resultados */
    int nlines;         /* Líneas analizadas */
    int skip;           /* > 0 dentro de una rama no elegida de if / ?: */
    int errors;         /* Líneas con errores */
    /* Salto pendiente (JUMP_*). Como skip, anula los efectos de lo que queda
       por analizar, pero va aparte: skip se suma y resta por parejas en cada
       if y ?:, y el salto debe seguir activo al cerrarlos. */
    int jump;
    Value jump_value;   /* El valor de return */
    int in_loop;        /* Es el cuerpo de un for: admite break y continue */
    int in_function;    /* Es (o está en un for de) una función: admite return */
} ParserContext;

/** ¿Hay que analizar sin ejecutar nada? */
static inline int context_idle(const ParserContext *ctx)
{
    return ctx->skip || ctx->jump;
}

/** Cuenta un error ya explicado y deja sin efecto el resto de la línea. */
static inline void context_fail(ParserContext *ctx)
{
    ctx->errors++;
    ctx->jump = JUMP_ERROR;
}

/** Guarda el último valor calculado (se queda con la referencia). */
static inline void context_set_result(ParserContext *ctx, Value value)
{
    value_release(ctx->last_result);
    ctx->last_result = value;
}

/** Suelta los valores que guarda; al terminar de usar el contexto. */
static inline void context_release(ParserContext *ctx)
{
    value_release(ctx->last_result);
    value_release(ctx->jump_value);
    ctx->last_result = ctx->jump_value = value_number(0);
}

/** Argumentos ya evaluados de una llamada f(a, b, ...). */
typedef struct {
    Value vals[MAX_ARGS];
    int count; /* MAX_ARGS + 1 si la llamada llevaba demasiados */
} ArgList;

static inline void args_release(const ArgList *args)
{
    for (int i = 0; i < args->count && i < MAX_ARGS; i++) value_release(args->vals[i]);
}

#endif
