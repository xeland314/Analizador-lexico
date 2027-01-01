#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <ctype.h>
#include <math.h>
#include "core/functions.h"
#include "core/symbols.h"
#include "math/builtins/math_builtins.h"
#include "math/calculus/calculus.h"
#include "math/complex/complex.h"
#include "math/lists/lists.h"
#include "ui/colors.h"
#include "ui/report.h"
#include "ui/format.h"

#define MAX_DEPTH 128 /* límite de recursión de funciones de usuario */

/* Llamadas a funciones de usuario permitidas por línea evaluada. La
   profundidad no basta: f1 llama dos veces a f2, f2 dos veces a f3... son
   2^n llamadas con solo n niveles. CALC_MAX_CALLS cambia el límite. */
#define DEFAULT_MAX_CALLS 10000000

/* API de Flex/Bison para la evaluación recursiva del cuerpo. */
typedef struct yy_buffer_state *YY_BUFFER_STATE;
extern YY_BUFFER_STATE yy_scan_string(const char *str);
extern void yy_delete_buffer(YY_BUFFER_STATE buffer);
extern void yy_switch_to_buffer(YY_BUFFER_STATE buffer);
extern YY_BUFFER_STATE lexer_current_buffer(void);
extern int yyparse(ParserContext *ctx);

static void read_only(const char *name)
{
    report_error("%s es de solo lectura (%s)", name,
                 strcmp(name, "ans") == 0 ? "último resultado" : "unidad imaginaria: ver imaginarios()");
}

int variable_set(const char *name, const Value *value)
{
    if (symbol_set(name, value)) return 1;
    read_only(name);
    return 0;
}

int variable_set_item(const char *name, Value index, int op, Value value, double *old, double *now)
{
    Value *variable = symbol_ref(name);
    if (variable) return value_set_item(variable, index, op, value, old, now);
    if (symbol_exists(name)) read_only(name);
    else report_error("%s no está definida: cree antes la lista, p. ej. %s = [1, 2]", name, name);
    value_release(index);
    value_release(value);
    return 0;
}

/* Copia `begin..end` sin ningún espacio; NULL si no hay memoria. */
static char *copy_without_spaces(const char *begin, const char *end)
{
    char *out = malloc((size_t)(end - begin) + 1);
    size_t n = 0;
    if (!out) return NULL;
    for (; begin < end; begin++)
        if (!isspace((unsigned char)*begin)) out[n++] = *begin;
    out[n] = '\0';
    return out;
}

/* Las predefinidas tienen prioridad: avisa si la definición no se va a usar. */
static void warn_if_builtin(const char *name, const char *params)
{
    double zeros[MAX_ARGS] = { 0 }, ignored;
    int count = 1;
    for (const char *p = params; *p; p++) count += *p == ',';
    /* "decimales(" e "imaginarios(" son comandos (ver lexer.l). */
    if (strcasecmp(name, "decimales") == 0 || strcasecmp(name, "imaginarios") == 0
        || (count <= MAX_ARGS && evaluate_builtin(name, zeros, count, &ignored)))
        printf("%sAviso:%s %s(%s) ya existe como predefinida y se usará esa.\n",
               NAMARILLO, NORMAL, name, params);
}

void function_define_from_text(const char *text)
{
    /* text = nombre '(' p1 , p2 ... ')' ('=' | '=>' | '->') cuerpo; el lexer
       garantiza la cabecera. */
    const char *open = strchr(text, '('), *close = strchr(open, ')');
    const char *body = close + 1 + strspn(close + 1, " \t") + 1;
    if (*body == '>') body++;
    while (isspace((unsigned char)*body)) body++;

    char *name = copy_without_spaces(text, open);
    char *params = copy_without_spaces(open + 1, close);
    if (name && params) {
        if (*body == '\0') {
            report_error("Función sin cuerpo: %s(%s)", name, params);
        } else {
            function_define(name, params, body);
            if (!format_is_plain())
                printf("%sFunción registrada:%s %s(%s) => %s\n", NVERDE, NORMAL, name, params, body);
            warn_if_builtin(name, params);
        }
    }
    free(name);
    free(params);
}

/*
 * Analiza `source` con una sub-llamada al parser sobre un buffer nuevo de
 * flex y vuelve al buffer anterior al terminar (así se pueden anidar: una
 * función que llama a otra, un for dentro de una función...).
 */
void source_run(const char *source, ParserContext *ctx)
{
    size_t len = strlen(source);
    char *text = malloc(len + 2);
    if (!text) {
        ctx->errors++;
        context_set_result(ctx, value_number(NAN));
        return;
    }
    memcpy(text, source, len);
    text[len] = '\n'; /* toda línea debe terminar en salto de línea */
    text[len + 1] = '\0';

    YY_BUFFER_STATE previous = lexer_current_buffer();
    YY_BUFFER_STATE buffer = yy_scan_string(text);
    if (yyparse(ctx) != 0 && ctx->errors == 0) ctx->errors++;
    yy_delete_buffer(buffer);
    if (previous) yy_switch_to_buffer(previous);
    free(text);
}

void source_eval(const char *source, int is_sub_eval, int *errors)
{
    ParserContext ctx = { .is_sub_eval = is_sub_eval };
    if (is_sub_eval == EVAL_SESSION) symbol_get("ans", &ctx.last_result);
    long before = errors_reported();
    source_run(source, &ctx);
    /* Los errores de un for, una función o un cargar() no llegan a ctx. */
    if (errors) *errors += ctx.errors ? ctx.errors : errors_reported() > before;
    context_release(&ctx);
}

static long calls_made = 0;
/* Se superó el límite o un cuerpo tiene errores: hasta el final de la línea
   las llamadas devuelven NaN (sin repetir el mensaje en cada una). */
static int line_aborted = 0;

void function_budget_reset(void)
{
    calls_made = 0;
    line_aborted = 0;
}

static long max_calls(void)
{
    static long limit = 0;
    if (limit == 0) {
#ifdef __wasi__
        const char *env = NULL; /* en el navegador no hay variables de entorno */
#else
        const char *env = getenv("CALC_MAX_CALLS");
#endif
        limit = env ? strtol(env, NULL, 10) : 0;
        if (limit <= 0) limit = DEFAULT_MAX_CALLS;
    }
    return limit;
}

static int depth = 0;
/* Al superar un límite se aborta toda la cadena de llamadas, no solo la
   más profunda: con f(x) => f(x) + f(x) cada nivel volvería a llamar
   hasta el límite y serían 2^128 llamadas. */
static int aborting = 0;

int function_aborted(void)
{
    return aborting || line_aborted;
}

/* Cuenta una llamada; 0 (con un mensaje la primera vez) si no se puede hacer. */
static int call_begin(const char *name)
{
    if (function_aborted()) return 0;
    if (depth >= MAX_DEPTH) {
        report_error("Recursión demasiado profunda en %s()", name);
        aborting = 1;
        return 0;
    }
    if (++calls_made > max_calls()) {
        report_error("Cálculo detenido en %s(): más de %ld llamadas en una línea", name, max_calls());
        line_aborted = 1;
        return 0;
    }
    depth++;
    return 1;
}

/* `body` es el contexto con el que se evaluó lo llamado; se libera aquí. */
static Value call_end(ParserContext *body)
{
    if (body->errors) line_aborted = 1;
    if (--depth == 0) aborting = 0;
    Value result = line_aborted ? value_number(NAN) /* lo calculado a medias no es un resultado */
                 : value_copy(body->jump == JUMP_RETURN ? &body->jump_value : &body->last_result);
    context_release(body);
    return result;
}

static Value call_user_function(const char *name, const char *def, const ArgList *args)
{
    /* def = "p1,p2|cuerpo" (los parámetros no pueden contener '|') */
    size_t params_len = strcspn(def, "|");
    char *params = malloc(params_len + 1);
    if (!params) return value_number(NAN);
    memcpy(params, def, params_len);
    params[params_len] = '\0';
    if (!call_begin(name)) {
        free(params);
        return value_number(NAN);
    }

    symbol_scope_push();
    int count = 0;
    for (char *param = strtok(params, ","); param && count < args->count; param = strtok(NULL, ","))
        symbol_set_local(param, &args->vals[count++]);
    free(params);

    ParserContext body = { .is_sub_eval = EVAL_BODY, .in_function = 1 };
    source_run(def + params_len + 1, &body);
    symbol_scope_pop();
    return call_end(&body);
}

Value expression_eval(const char *name, const char *source, const char *var, double value, int *errors)
{
    if (!call_begin(name)) return value_number(NAN);
    if (var) symbol_scope_push_inner(var, value);
    ParserContext body = { .is_sub_eval = EVAL_BODY };
    source_run(source, &body);
    if (var) symbol_scope_pop();
    *errors += body.errors;
    return call_end(&body);
}

Value function_call(const char *name, const ArgList *args)
{
    Value result;
    if (args->count > MAX_ARGS) {
        report_error("%s: demasiados argumentos (máximo %d)", name, MAX_ARGS);
        return value_number(NAN);
    }
    if (evaluate_builtin_values(name, args, &result)) return result;

    const char *def = function_get(name);
    if (def) return call_user_function(name, def, args);

    /* Con una variable que se llame así, media(3) sigue siendo media * 3. */
    int exists = symbol_exists(name);
    int not_real = args->count > 0 && (args->vals[0].list || value_is_complex(&args->vals[0]));
    if (!exists || not_real) {
        if (evaluate_list_function(name, args, &result)) return result;
        if (args->count == 1 && complex_function_exists(name)) {
            if (args->vals[0].list) {
                report_error("%s: se esperaba un número, no una lista", name);
                return value_number(NAN);
            }
            complex_evaluate(name, args->vals[0], &result);
            return result;
        }
    }

    if (!exists && higher_order_usage(name)) return value_number(NAN);
    if (!exists && (builtin_exists(name) || list_function_exists(name) || complex_function_exists(name))) {
        report_error("%s: no admite %d argumento%s", name,
                     args->count, args->count == 1 ? "" : "s");
        return value_number(NAN);
    }
    if (args->count == 0) {
        report_error("%s() no es una función sin argumentos", name);
        return value_number(NAN);
    }
    symbol_get(name, &result);
    return value_operate('*', result, value_copy(&args->vals[0]));
}
