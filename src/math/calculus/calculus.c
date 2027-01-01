#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <ctype.h>
#include <math.h>
#include <float.h>
#include "math/calculus/calculus.h"
#include "math/builtins/math_builtins.h"
#include "core/functions.h"
#include "core/symbols.h"
#include "core/text.h"
#include "ui/colors.h"
#include "ui/report.h"

#ifndef SUM_MAX_TERMS
#define SUM_MAX_TERMS  1000000
#endif
#define SUM_MAX_BOUND  9007199254740991.0 /* 2^53 - 1 */
#define SIMPSON_DEPTH  50
#ifndef SIMPSON_EVALS
#define SIMPSON_EVALS  200000   /* tope de evaluaciones de f por integral */
#endif
#define SIMPSON_EPS    1e-10
#define PLOT_WIDTH     60
#define PLOT_HEIGHT    20

static double error_nan(const char *kind, const char *msg, const char *name)
{
    report_error("%s: %s%s", kind, msg, name ? name : "");
    return NAN;
}

int higher_order_usage(const char *kind)
{
    static const struct { const char *kind, *usage; } USAGE[] = {
        { "deriv",    "deriv(f, x) o deriv(x^2, x)" },
        { "integral", "integral(f, a, b) o integral(x^2, a, b)" },
        { "sum",      "sum(f, a, b), sum(i, a, b, i^2) o sum(lista)" },
        { "plot",     "plot(f, a, b) o plot(x^2, a, b)" },
    };
    for (size_t i = 0; i < sizeof USAGE / sizeof *USAGE; i++) {
        if (strcasecmp(kind, USAGE[i].kind) != 0) continue;
        report_error("uso: %s", USAGE[i].usage);
        return 1;
    }
    return 0;
}

/* --- La función que se deriva, integra, suma o dibuja ----------------------- */

typedef struct {
    ParserContext *ctx;
    char  kind[16];      /* "deriv", "integral"... */
    char *name;          /* como la escribió el usuario, para los mensajes */
    char *source;        /* NULL: función con nombre; si no, la expresión */
    const char *var;     /* variable de la expresión */
    long  evals;
    int   errors;        /* de la expresión, ya explicados */
} Target;

/* "deriv ( x^2 ," -> "deriv" */
static void read_kind(const char *text, char *kind, size_t cap)
{
    size_t n = 0;
    while (isalpha((unsigned char)*text) && n + 1 < cap)
        kind[n++] = (char)tolower((unsigned char)*text++);
    kind[n] = '\0';
}

/* Entre paréntesis solo cabe una expresión: ni asignaciones, ni comandos, ni exit. */
static char *parenthesize(const char *expr)
{
    size_t len = strlen(expr);
    char *out = malloc(len + 3);
    if (!out) return NULL;
    out[0] = '(';
    memcpy(out + 1, expr, len);
    memcpy(out + 1 + len, ")", 2);
    return out;
}

/* ¿Es `name` una función de una variable (predefinida o de usuario)? */
static int callable(const char *name)
{
    double x = 0, out;
    return function_get(name) != NULL || evaluate_builtin(name, &x, 1, &out);
}

/* Un nombre suelto que no es una función, ¿tiene sentido como expresión? */
static int has_value(const char *name)
{
    return strcmp(name, "x") == 0 || symbol_exists(name)
        || strcasecmp(name, "pi") == 0 || strcasecmp(name, "euler") == 0;
}

/* Prepara la expresión y detecta sus errores de sintaxis antes de evaluarla
   (con skip, sin efectos): así el mensaje sale una vez y no hay cálculos a
   medias. 0 si no se puede usar. */
static int target_expression(Target *t, const char *var)
{
    t->var = var;
    t->source = parenthesize(t->name);
    if (!t->source) return 0;
    /* Para los mensajes, en una sola línea. */
    for (char *s = t->name; *s; s++)
        if (isspace((unsigned char)*s)) *s = ' ';
    ParserContext check = { .is_sub_eval = EVAL_BODY, .skip = 1 };
    source_run(t->source, &check);
    t->errors = check.errors;
    return t->errors == 0;
}

/* Interpreta la cabecera "deriv(f," o "deriv(x^2,". 0 (con mensaje) si no vale. */
static int target_init(Target *t, ParserContext *ctx, const char *head)
{
    memset(t, 0, sizeof *t);
    t->ctx = ctx;
    read_kind(head, t->kind, sizeof t->kind);
    const char *begin = strchr(head, '(') + 1, *end = strrchr(head, ',');
    t->name = text_slice(begin, end);
    if (!t->name) return 0;
    if (!text_is_name(begin, end)) return target_expression(t, "x");
    if (callable(t->name)) return 1;
    if (has_value(t->name)) return target_expression(t, "x");
    error_nan(t->kind, "no es una función de una variable: ", t->name);
    return 0;
}

/* Libera y, si la expresión tenía errores, anula el resto de la línea. */
static void target_end(Target *t)
{
    free(t->name);
    free(t->source);
    if (t->errors) context_fail(t->ctx);
}

static double call(Target *f, double x)
{
    if (f->errors) return NAN;
    f->evals++;
    Value y;
    if (f->source) {
        y = expression_eval(f->kind, f->source, f->var, x, &f->errors);
    } else {
        ArgList args = { .vals = { value_number(x) }, .count = 1 };
        y = function_call(f->name, &args);
    }
    if (y.list) { /* el mensaje, una vez y no por cada punto */
        error_nan(f->kind, "el resultado debe ser un número, no una lista: ", f->name);
        f->errors++;
    }
    if (value_is_complex(&y)) {
        if (strcmp(f->kind, "plot") == 0) return NAN; /* solo se dibuja lo real */
        error_nan(f->kind, "el resultado debe ser un número real, no complejo: ", f->name);
        f->errors++;
        return NAN;
    }
    value_release(y);
    return y.number;
}

/* ------------------------------------------------------------------------- */

static double derivative(Target *f, double x)
{
    /* Diferencias centradas de 5 puntos: error O(h^4). Con el redondeo, el
       paso óptimo es del orden de eps^(1/5), escalado con |x|. */
    volatile double xh = x + pow(DBL_EPSILON, 0.2) * fmax(1.0, fabs(x));
    double h = xh - x; /* paso exactamente representable respecto a x */
    return (call(f, x - 2 * h) - 8 * call(f, x - h) + 8 * call(f, x + h) - call(f, x + 2 * h)) / (12 * h);
}

static double simpson(Target *f, double a, double b, double fa, double fm, double fb,
                      double whole, double eps, int depth)
{
    double m = (a + b) / 2, lm = (a + m) / 2, rm = (m + b) / 2;
    double flm = call(f, lm), frm = call(f, rm);
    double left = (m - a) / 6 * (fa + 4 * flm + fm);
    double right = (b - m) / 6 * (fm + 4 * frm + fb);
    double delta = left + right - whole;
    if (depth <= 0 || !isfinite(delta) || fabs(delta) <= 15 * eps || f->evals > SIMPSON_EVALS)
        return left + right + delta / 15;
    return simpson(f, a, m, fa, flm, fm, left, eps / 2, depth - 1)
         + simpson(f, m, b, fm, frm, fb, right, eps / 2, depth - 1);
}

static double integral(Target *f, double a, double b)
{
    if (a == b) return 0;
    if (!isfinite(a) || !isfinite(b)) return error_nan("integral", "límites no finitos", NULL);
    double fa = call(f, a), fb = call(f, b), fm = call(f, (a + b) / 2);
    double whole = (b - a) / 6 * (fa + 4 * fm + fb);
    double result = simpson(f, a, b, fa, fm, fb, whole, SIMPSON_EPS, SIMPSON_DEPTH);
    if (f->evals > SIMPSON_EVALS)
        fprintf(stderr, "%sintegral: precisión no garantizada (%s oscila o diverge)%s\n", PROJO, f->name, NORMAL);
    return result;
}

static double sum(Target *f, double a, double b)
{
    if (!isfinite(a) || !isfinite(b)) return error_nan("sum", "límites no finitos", NULL);
    /* Por encima de 2^53, i + 1 puede ser i: el bucle no acabaría nunca. */
    if (fabs(a) > SUM_MAX_BOUND || fabs(b) > SUM_MAX_BOUND)
        return error_nan("sum", "los límites no pueden pasar de 2^53", NULL);
    double first = ceil(a), last = floor(b);
    if (last - first + 1 > SUM_MAX_TERMS) return error_nan("sum", "demasiados términos (máximo 1000000)", NULL);
    double total = 0;
    for (double i = first; i <= last; i++) total += call(f, i);
    return total;
}

/* Un argumento de sum(i, a, b, expr), evaluado donde está escrita la llamada.
   0 si tiene errores. */
static int eval_bound(Target *t, const char *begin, const char *end, double *value)
{
    char *text = text_slice(begin, end), *source = text ? parenthesize(text) : NULL;
    *value = source ? value_to_number(expression_eval(t->kind, source, NULL, 0, &t->errors), t->kind) : NAN;
    free(text);
    free(source);
    return source && !t->errors && !function_aborted();
}

double sum_expression(ParserContext *ctx, const char *call_text)
{
    if (function_aborted()) return NAN;
    /* call_text = "sum(" i "," a "," b "," expr ")"; el lexer garantiza las comas. */
    const char *open = strchr(call_text, '('), *end = strrchr(call_text, ')');
    const char *first = text_find(open + 1, end, ',');
    const char *second = text_find(first + 1, end, ',');
    const char *third = text_find(second + 1, end, ',');
    if (third == end || !text_is_name(open + 1, first)) {
        higher_order_usage("sum");
        return NAN;
    }

    Target t = { .ctx = ctx, .kind = "sum" };
    char *var = text_slice(open + 1, first);
    t.name = text_slice(third + 1, end);
    double a, b, result = NAN;
    if (var && t.name && target_expression(&t, var)
        && eval_bound(&t, first + 1, second, &a) && eval_bound(&t, second + 1, third, &b))
        result = sum(&t, a, b);
    free(var);
    target_end(&t);
    return result;
}

/* Los límites ya evaluados: 1 si son `count` números. Si no, un mensaje y 0. */
static int numbers(const char *kind, const ArgList *args, int count, double *out)
{
    if (args->count != count) return !higher_order_usage(kind);
    for (int i = 0; i < count; i++) {
        if (args->vals[i].list) {
            error_nan(kind, "se esperaba un número, no una lista", NULL);
            return 0;
        }
        if (value_is_complex(&args->vals[i])) {
            error_nan(kind, "se esperaba un número real", NULL);
            return 0;
        }
        out[i] = args->vals[i].number;
    }
    return 1;
}

double higher_order_call(ParserContext *ctx, const char *head, const ArgList *args)
{
    if (function_aborted()) return NAN;
    Target t;
    double result = NAN;
    if (target_init(&t, ctx, head)) {
        int is_deriv = strcmp(t.kind, "deriv") == 0;
        double x[2];
        if (!numbers(t.kind, args, is_deriv ? 1 : 2, x)) result = NAN;
        else if (is_deriv)                               result = derivative(&t, x[0]);
        else if (strcmp(t.kind, "integral") == 0)        result = integral(&t, x[0], x[1]);
        else                                             result = sum(&t, x[0], x[1]);
    }
    target_end(&t);
    return result;
}

/* ------------------------------------------------------------------------- */

static void draw(Target *f, const ArgList *args)
{
    double limits[2];
    if (!numbers("plot", args, 2, limits)) return;
    double a = fmin(limits[0], limits[1]), b = fmax(limits[0], limits[1]);
    if (!isfinite(a) || !isfinite(b) || a == b) {
        error_nan("plot", "el intervalo [a, b] debe ser finito y no vacío", NULL);
        return;
    }

    double y[PLOT_WIDTH];
    double ymin = INFINITY, ymax = -INFINITY, xmin = a, xmax = a;
    int undefined = 0;
    for (int j = 0; j < PLOT_WIDTH; j++) {
        double x = a + (b - a) * j / (PLOT_WIDTH - 1);
        y[j] = call(f, x);
        if (!isfinite(y[j])) {
            undefined++;
            continue;
        }
        if (y[j] < ymin) { ymin = y[j]; xmin = x; }
        if (y[j] > ymax) { ymax = y[j]; xmax = x; }
    }
    if (f->errors || function_aborted()) return;
    if (undefined == PLOT_WIDTH) {
        error_nan("plot", "sin valores finitos en el intervalo para ", f->name);
        return;
    }

    /* Rango vertical: el de los datos (si es plano, se abre ±1). */
    double top = ymax, bottom = ymin;
    if (top == bottom) {
        top += 1;
        bottom -= 1;
    }

    char grid[PLOT_HEIGHT][PLOT_WIDTH + 1];
    for (int r = 0; r < PLOT_HEIGHT; r++) {
        memset(grid[r], ' ', PLOT_WIDTH);
        grid[r][PLOT_WIDTH] = '\0';
    }
#define ROW(v) ((int)lround((top - (v)) / (top - bottom) * (PLOT_HEIGHT - 1)))
    int axis_row = (bottom <= 0 && 0 <= top) ? ROW(0.0) : -1;
    int axis_col = (a <= 0 && 0 <= b) ? (int)lround(-a / (b - a) * (PLOT_WIDTH - 1)) : -1;
    if (axis_row >= 0) memset(grid[axis_row], '-', PLOT_WIDTH);
    if (axis_col >= 0)
        for (int r = 0; r < PLOT_HEIGHT; r++) grid[r][axis_col] = (r == axis_row) ? '+' : '|';
    for (int j = 0; j < PLOT_WIDTH; j++) {
        if (!isfinite(y[j])) continue;
        int r = ROW(y[j]);
        if (r >= 0 && r < PLOT_HEIGHT) grid[r][j] = '*';
    }
#undef ROW

    printf("%splot %s%s, x en [%g, %g]%s\n", NVERDE, f->name, f->source ? "" : "(x)", a, b, NORMAL);
    for (int r = 0; r < PLOT_HEIGHT; r++) {
        if (r == 0)                    printf("%11.4g |", top);
        else if (r == PLOT_HEIGHT - 1) printf("%11.4g |", bottom);
        else if (r == axis_row)        printf("%11d |", 0);
        else                           printf("%11s |", "");
        printf("%s\n", grid[r]);
    }
    printf("%11s +", "");
    for (int j = 0; j < PLOT_WIDTH; j++) putchar('-');
    printf("\n%13s%-*.4g%*.4g\n", "", PLOT_WIDTH / 2, a, PLOT_WIDTH / 2, b);
    printf("mín = %.10g (x = %.6g)   máx = %.10g (x = %.6g)\n", ymin, xmin, ymax, xmax);
    if (undefined) printf("%d de %d puntos sin valor finito (NaN/inf)\n", undefined, PLOT_WIDTH);
}

void plot_function(ParserContext *ctx, const char *head, const ArgList *args)
{
    if (function_aborted()) return;
    Target t;
    if (target_init(&t, ctx, head)) draw(&t, args);
    target_end(&t);
}
