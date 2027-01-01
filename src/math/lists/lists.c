#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <strings.h>
#include "math/lists/lists.h"
#include "math/builtins/math_builtins.h"
#include "math/complex/complex.h"
#include "ui/report.h"

static Value fail(const char *name, const char *msg)
{
    report_error("%s: %s", name, msg);
    return value_number(NAN);
}

/* Todos los elementos de todos los argumentos, seguidos. NULL si no hay memoria. */
static double *flatten(const ArgList *args, size_t *count)
{
    *count = 0;
    for (int i = 0; i < args->count; i++) *count += value_count(&args->vals[i]);
    double *all = malloc((*count + 1) * sizeof *all);
    if (!all) return NULL;
    size_t n = 0;
    for (int i = 0; i < args->count; i++)
        for (size_t j = 0; j < value_count(&args->vals[i]); j++) all[n++] = value_items(&args->vals[i])[j];
    return all;
}

/* ------------------------------------------------------------------------- */

static Value apply_to_all(const char *name, const ArgList *args)
{
    size_t count;
    double *all = flatten(args, &count), result = NAN;
    if (all && count == 0) fail(name, "la lista está vacía");
    else if (all) evaluate_builtin(name, all, (int)count, &result);
    free(all);
    return value_number(result);
}

/* f(v), f(v, x), f(x, v) o f(v, w): un número se combina con cada elemento. */
static Value apply_to_each(const char *name, const ArgList *args)
{
    const List *shape = NULL;
    for (int i = 0; i < args->count; i++) {
        const List *list = args->vals[i].list;
        if (list && shape && list->count != shape->count) return fail(name, "las listas tienen distinta longitud");
        if (list) shape = list;
    }
    Value out = value_new_list(shape->count);
    if (!out.list) return out;
    for (size_t i = 0; i < shape->count; i++) {
        double row[MAX_ARGS];
        for (int j = 0; j < args->count; j++)
            row[j] = args->vals[j].list ? args->vals[j].list->items[i] : args->vals[j].number;
        evaluate_builtin(name, row, args->count, &out.list->items[i]);
    }
    return out;
}

static int has_complex(const ArgList *args)
{
    for (int i = 0; i < args->count; i++)
        if (value_is_complex(&args->vals[i])) return 1;
    return 0;
}

int evaluate_builtin_values(const char *name, const ArgList *args, Value *out)
{
    double numbers[MAX_ARGS], result;
    int lists = 0, complex = has_complex(args);
    if (complex && args->count == 1 && builtin_exists(name) && complex_evaluate(name, args->vals[0], out)) return 1;
    for (int i = 0; i < args->count; i++) {
        lists += args->vals[i].list != NULL;
        numbers[i] = args->vals[i].number; /* NAN si es una lista */
    }
    /* Con listas, esta llamada solo dice si la función existe. */
    if (!evaluate_builtin(name, numbers, args->count, &result)) return 0;
    if (complex)                        *out = fail(name, "no admite números complejos");
    /* Sin resultado real: con imaginarios(i), sqrt(-1) es i. */
    else if (args->count == 1 && !lists && isnan(result) && !isnan(numbers[0]) && complex_active()
             && complex_evaluate(name, args->vals[0], out)) return 1;
    else if (!lists)                    *out = value_number(result);
    else if (builtin_is_variadic(name)) *out = apply_to_all(name, args);
    else                                *out = apply_to_each(name, args);
    return 1;
}

/* ------------------------------------------------------------------------- */

static Value fn_len(const char *name, const ArgList *args)
{
    (void)name;
    return value_number((double)value_count(&args->vals[0]));
}

static double total(const double *x, size_t count)
{
    double sum = 0;
    for (size_t i = 0; i < count; i++) sum += x[i];
    return sum;
}

static Value fn_sum(const char *name, const ArgList *args)
{
    (void)name;
    return value_number(total(value_items(&args->vals[0]), value_count(&args->vals[0])));
}

static Value fn_mean(const char *name, const ArgList *args)
{
    size_t count;
    double *all = flatten(args, &count), result = NAN;
    if (all && count == 0) fail(name, "la lista está vacía");
    else if (all) result = total(all, count) / (double)count;
    free(all);
    return value_number(result);
}

/* De menor a mayor; los NaN, al final. */
static int compare(const void *a, const void *b)
{
    double x = *(const double *)a, y = *(const double *)b;
    if (isnan(x) || isnan(y)) return !!isnan(x) - !!isnan(y);
    return (x > y) - (x < y);
}

static Value fn_sort(const char *name, const ArgList *args)
{
    (void)name;
    const Value *v = &args->vals[0];
    if (!v->list) return *v;
    Value out = value_new_list(v->list->count);
    if (!out.list) return out;
    for (size_t i = 0; i < out.list->count; i++) out.list->items[i] = v->list->items[i];
    qsort(out.list->items, out.list->count, sizeof(double), compare);
    return out;
}

static const struct {
    const char *name;
    int variadic;
    Value (*fn)(const char *name, const ArgList *args);
} FUNCTIONS[] = {
    { "len",     0, fn_len },
    { "ordenar", 0, fn_sort },
    { "sum",     0, fn_sum },
    { "media",   1, fn_mean },
};
#define NFUNCTIONS (sizeof FUNCTIONS / sizeof *FUNCTIONS)

/* Posición en FUNCTIONS, o NFUNCTIONS si no está. */
static size_t find(const char *name)
{
    size_t i = 0;
    while (i < NFUNCTIONS && strcasecmp(name, FUNCTIONS[i].name) != 0) i++;
    return i;
}

int list_function_exists(const char *name)
{
    return find(name) < NFUNCTIONS;
}

int evaluate_list_function(const char *name, const ArgList *args, Value *out)
{
    size_t i = find(name);
    if (i == NFUNCTIONS || args->count == 0 || (args->count > 1 && !FUNCTIONS[i].variadic)) return 0;
    *out = has_complex(args) ? fail(name, "no admite números complejos") : FUNCTIONS[i].fn(name, args);
    return 1;
}
