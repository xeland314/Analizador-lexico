#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <math.h>
#include "core/functions.h"
#include "core/symbols.h"
#include "math/builtins/math_builtins.h"
#include "ui/colors.h"

#define MAX_DEF   512
#define MAX_DEPTH 128 /* límite de recursión de funciones de usuario */

/* API de Flex/Bison para la evaluación recursiva del cuerpo. */
typedef struct yy_buffer_state *YY_BUFFER_STATE;
extern YY_BUFFER_STATE yy_scan_string(const char *str);
extern void yy_delete_buffer(YY_BUFFER_STATE buffer);
extern void yy_switch_to_buffer(YY_BUFFER_STATE buffer);
extern YY_BUFFER_STATE lexer_current_buffer(void);
extern int yyparse(ParserContext *ctx);

void function_define_from_text(const char *text)
{
    char name[MAX_DEF], params[MAX_DEF];
    size_t n = 0, p = 0;

    /* text = nombre '(' p1 , p2 ... ')' ('=>' | '->') cuerpo */
    for (; *text && *text != '('; text++)
        if (!isspace((unsigned char)*text) && n < MAX_DEF - 1) name[n++] = *text;
    name[n] = '\0';
    for (text++; *text && *text != ')'; text++)
        if (!isspace((unsigned char)*text) && p < MAX_DEF - 1) params[p++] = *text;
    params[p] = '\0';

    const char *body = strstr(text, ">") + 1; /* el lexer garantiza la flecha */
    while (isspace((unsigned char)*body)) body++;
    if (*body == '\0') {
        printf("%sFunción sin cuerpo:%s %s(%s)\n", PROJO, NORMAL, name, params);
        return;
    }
    function_define(name, params, body);
    printf("%sFunción registrada:%s %s(%s) => %s\n", NVERDE, NORMAL, name, params, body);
}

/* Evalúa el cuerpo con una sub-llamada al parser sobre un buffer nuevo. */
static double eval_body(const char *body)
{
    char source[MAX_DEF + 2];
    snprintf(source, sizeof source, "%s\n", body);

    YY_BUFFER_STATE previous = lexer_current_buffer();
    YY_BUFFER_STATE buffer = yy_scan_string(source);
    ParserContext ctx = { .last_result = 0, .is_sub_eval = 1, .nlines = 0 };
    yyparse(&ctx);
    yy_delete_buffer(buffer);
    if (previous) yy_switch_to_buffer(previous);
    return ctx.last_result;
}

static double call_user_function(const char *name, const char *def, const ArgList *args)
{
    static int depth = 0;
    /* Al superar el límite se aborta toda la cadena de llamadas, no solo la
       más profunda: con f(x) => f(x) + f(x) cada nivel volvería a llamar
       hasta el límite y serían 2^128 llamadas. */
    static int aborting = 0;
    if (aborting) return NAN;
    if (depth >= MAX_DEPTH) {
        fprintf(stderr, "%sRecursión demasiado profunda en %s()%s\n", PROJO, name, NORMAL);
        aborting = 1;
        return NAN;
    }

    char copy[MAX_DEF];
    char *names[MAX_ARGS];
    double saved[MAX_ARGS];
    int existed[MAX_ARGS];
    int count = 0;

    snprintf(copy, sizeof copy, "%s", def);
    char *body = strchr(copy, '|');
    if (!body) return 0;
    *body++ = '\0';

    /* Enlaza cada parámetro, guardando el valor previo de esa variable. */
    for (char *param = strtok(copy, ","); param && count < args->count; param = strtok(NULL, ",")) {
        names[count] = param;
        existed[count] = symbol_exists(param);
        saved[count] = symbol_get(param);
        symbol_set(param, args->vals[count]);
        count++;
    }

    depth++;
    double result = eval_body(body);
    depth--;
    if (depth == 0) aborting = 0;

    /* Restaura el ámbito anterior (en orden inverso por si hay repetidos). */
    while (count-- > 0) {
        if (existed[count]) symbol_set(names[count], saved[count]);
        else                symbol_remove(names[count]);
    }
    return result;
}

double function_call(const char *name, const ArgList *args)
{
    double result;
    if (evaluate_builtin(name, args->vals, args->count, &result)) return result;

    const char *def = function_get(name);
    if (def) return call_user_function(name, def, args);

    return symbol_get(name) * args->vals[0];
}
