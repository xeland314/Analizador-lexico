#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <math.h>
#include <float.h>
#include "math/calculus/calculus.h"
#include "math/builtins/math_builtins.h"
#include "core/functions.h"
#include "core/symbols.h"
#include "ui/colors.h"

#define NAME_MAX_LEN   128
#define SUM_MAX_TERMS  1000000
#define SIMPSON_DEPTH  50
#define SIMPSON_EVALS  200000   /* tope de evaluaciones de f por integral */
#define SIMPSON_EPS    1e-10
#define PLOT_WIDTH     60
#define PLOT_HEIGHT    20

/* Separa "deriv ( f ," en tipo ("deriv") y nombre de la función ("f"). */
static void split_head(const char *head, char *kind, char *name)
{
    size_t n = 0;
    while (isalpha((unsigned char)*head) && n < NAME_MAX_LEN - 1)
        kind[n++] = (char)tolower((unsigned char)*head++);
    kind[n] = '\0';
    head = strchr(head, '(');
    head = head ? head + 1 : "";
    while (isspace((unsigned char)*head)) head++;
    n = 0;
    while ((isalnum((unsigned char)*head) || *head == '_') && n < NAME_MAX_LEN - 1)
        name[n++] = *head++;
    name[n] = '\0';
}

static double error_nan(const char *kind, const char *msg, const char *name)
{
    fprintf(stderr, "%s%s: %s%s%s\n", PROJO, kind, msg, name ? name : "", NORMAL);
    return NAN;
}

/* ¿Es `name` una función de una variable (predefinida o de usuario)? */
static int callable(const char *name)
{
    double x = 0, out;
    return function_get(name) != NULL || evaluate_builtin(name, &x, 1, &out);
}

static double call(const char *name, double x)
{
    ArgList args = { .vals = { x }, .count = 1 };
    return function_call(name, &args);
}

/* ------------------------------------------------------------------------- */

static double derivative(const char *f, double x)
{
    /* Diferencias centradas de 5 puntos: error O(h^4). Con el redondeo, el
       paso óptimo es del orden de eps^(1/5), escalado con |x|. */
    volatile double xh = x + pow(DBL_EPSILON, 0.2) * fmax(1.0, fabs(x));
    double h = xh - x; /* paso exactamente representable respecto a x */
    return (call(f, x - 2 * h) - 8 * call(f, x - h) + 8 * call(f, x + h) - call(f, x + 2 * h)) / (12 * h);
}

static long simpson_evals;

static double simpson(const char *f, double a, double b, double fa, double fm, double fb,
                      double whole, double eps, int depth)
{
    double m = (a + b) / 2, lm = (a + m) / 2, rm = (m + b) / 2;
    double flm = call(f, lm), frm = call(f, rm);
    simpson_evals += 2;
    double left = (m - a) / 6 * (fa + 4 * flm + fm);
    double right = (b - m) / 6 * (fm + 4 * frm + fb);
    double delta = left + right - whole;
    if (depth <= 0 || !isfinite(delta) || fabs(delta) <= 15 * eps || simpson_evals > SIMPSON_EVALS)
        return left + right + delta / 15;
    return simpson(f, a, m, fa, flm, fm, left, eps / 2, depth - 1)
         + simpson(f, m, b, fm, frm, fb, right, eps / 2, depth - 1);
}

static double integral(const char *f, double a, double b)
{
    if (a == b) return 0;
    if (!isfinite(a) || !isfinite(b)) return error_nan("integral", "límites no finitos", NULL);
    double fa = call(f, a), fb = call(f, b), fm = call(f, (a + b) / 2);
    double whole = (b - a) / 6 * (fa + 4 * fm + fb);
    simpson_evals = 3;
    double result = simpson(f, a, b, fa, fm, fb, whole, SIMPSON_EPS, SIMPSON_DEPTH);
    if (simpson_evals > SIMPSON_EVALS)
        fprintf(stderr, "%sintegral: precisión no garantizada (%s oscila o diverge)%s\n", PROJO, f, NORMAL);
    return result;
}

static double sum(const char *f, double a, double b)
{
    if (!isfinite(a) || !isfinite(b)) return error_nan("sum", "límites no finitos", NULL);
    double first = ceil(a), last = floor(b);
    if (last - first + 1 > SUM_MAX_TERMS) return error_nan("sum", "demasiados términos (máximo 1000000)", NULL);
    double total = 0;
    for (double i = first; i <= last; i++) total += call(f, i);
    return total;
}

double higher_order_call(const char *head, const ArgList *args)
{
    char kind[NAME_MAX_LEN], name[NAME_MAX_LEN];
    split_head(head, kind, name);
    if (!callable(name)) return error_nan(kind, "no es una función de una variable: ", name);

    int is_deriv = strcmp(kind, "deriv") == 0;
    if (args->count != (is_deriv ? 1 : 2))
        return error_nan(kind, is_deriv ? "uso: deriv(f, x)" : "uso: (f, a, b)", NULL);
    if (is_deriv)                      return derivative(name, args->vals[0]);
    if (strcmp(kind, "integral") == 0) return integral(name, args->vals[0], args->vals[1]);
    return sum(name, args->vals[0], args->vals[1]);
}

/* ------------------------------------------------------------------------- */

void plot_function(const char *head, const ArgList *args)
{
    char kind[NAME_MAX_LEN], name[NAME_MAX_LEN];
    split_head(head, kind, name);
    if (!callable(name)) {
        error_nan("plot", "no es una función de una variable: ", name);
        return;
    }
    if (args->count != 2) {
        error_nan("plot", "uso: plot(f, a, b)", NULL);
        return;
    }
    double a = fmin(args->vals[0], args->vals[1]), b = fmax(args->vals[0], args->vals[1]);
    if (!isfinite(a) || !isfinite(b) || a == b) {
        error_nan("plot", "el intervalo [a, b] debe ser finito y no vacío", NULL);
        return;
    }

    double y[PLOT_WIDTH];
    double ymin = INFINITY, ymax = -INFINITY, xmin = a, xmax = a;
    int undefined = 0;
    for (int j = 0; j < PLOT_WIDTH; j++) {
        double x = a + (b - a) * j / (PLOT_WIDTH - 1);
        y[j] = call(name, x);
        if (!isfinite(y[j])) {
            undefined++;
            continue;
        }
        if (y[j] < ymin) { ymin = y[j]; xmin = x; }
        if (y[j] > ymax) { ymax = y[j]; xmax = x; }
    }
    if (undefined == PLOT_WIDTH) {
        error_nan("plot", "sin valores finitos en el intervalo para ", name);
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

    printf("%splot %s(x), x en [%g, %g]%s\n", NVERDE, name, a, b, NORMAL);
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
