#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "core/value.h"
#include "math/operators/operators.h"
#include "ui/colors.h"
#include "ui/format.h"

static Value fail(const char *msg)
{
    fprintf(stderr, "%s%s%s\n", PROJO, msg, NORMAL);
    return value_number(NAN);
}

/* --- Listas ----------------------------------------------------------------- */

static size_t list_size(size_t cap)
{
    return sizeof(List) + cap * sizeof(double);
}

/* NULL si no hay memoria. */
static List *list_new(size_t count)
{
    if (count > (SIZE_MAX - sizeof(List)) / sizeof(double)) return NULL;
    List *list = malloc(list_size(count));
    if (!list) return NULL;
    list->refs = 1;
    list->count = list->cap = count;
    return list;
}

List *list_retain(List *list)
{
    if (list) list->refs++;
    return list;
}

void list_release(List *list)
{
    if (list && --list->refs == 0) free(list);
}

static Value from_list(List *list)
{
    Value v = { NAN, list };
    return v;
}

Value value_new_list(size_t count)
{
    return from_list(list_new(count));
}

/* El número que va a ser elemento de una lista (NAN, con un mensaje, si no lo es). */
static double take_item(Value item)
{
    if (item.list) fail("los elementos de una lista deben ser números, no listas");
    value_release(item);
    return item.number;
}

Value value_pair(Value a, Value b)
{
    List *list = list_new(2);
    double first = take_item(a), second = take_item(b);
    if (list) {
        list->items[0] = first;
        list->items[1] = second;
    }
    return from_list(list);
}

Value value_append(Value v, Value item)
{
    List *list = v.list;
    double number = take_item(item);
    if (!list) return v; /* faltó memoria */
    if (list->count == list->cap) {
        size_t cap = list->cap * 2;
        List *grown = realloc(list, list_size(cap));
        if (!grown) {
            list_release(list);
            return value_number(NAN);
        }
        list = grown;
        list->cap = cap;
    }
    list->items[list->count++] = number;
    return from_list(list);
}

/* --- Operaciones ------------------------------------------------------------ */

double value_to_number(Value v, const char *what)
{
    if (v.list) fprintf(stderr, "%s%s: se esperaba un número, no una lista%s\n", PROJO, what, NORMAL);
    value_release(v);
    return v.number;
}

int value_truth(Value v)
{
    if (!v.list) return v.number != 0;
    value_release(v);
    fail("una lista no puede ser una condición: use min(...) (todos) o max(...) (alguno)");
    return 0;
}

Value value_map(Value v, double (*f)(double))
{
    if (!v.list) return value_number(f(v.number));
    List *out = list_new(v.list->count);
    if (out)
        for (size_t i = 0; i < out->count; i++) out->items[i] = f(v.list->items[i]);
    value_release(v);
    return from_list(out);
}

Value value_operate(int op, Value a, Value b)
{
    if (!a.list && !b.list) return value_number(apply_operator(op, a.number, b.number));
    Value result;
    if (a.list && b.list && a.list->count != b.list->count) {
        char msg[128];
        snprintf(msg, sizeof msg, "las listas tienen distinta longitud: %zu y %zu", a.list->count, b.list->count);
        result = fail(msg);
    } else {
        List *out = list_new(a.list ? a.list->count : b.list->count);
        if (out)
            for (size_t i = 0; i < out->count; i++)
                out->items[i] = apply_operator(op, a.list ? a.list->items[i] : a.number,
                                                   b.list ? b.list->items[i] : b.number);
        result = from_list(out);
    }
    value_release(a);
    value_release(b);
    return result;
}

/* --- Elementos -------------------------------------------------------------- */

/* Posición válida de `v` en *position, o 0 con un mensaje. */
static int find_item(const Value *v, const Value *index, size_t *position)
{
    size_t count = value_count(v);
    double i = index->number;
    if (index->list || i != trunc(i)) { /* también NaN */
        fail("el índice de una lista debe ser un entero");
    } else if (i < 0 || i >= (double)count) {
        char number[FORMAT_BUFFER], msg[FORMAT_BUFFER + 96];
        format_number(number, sizeof number, i);
        if (count == 0)
            snprintf(msg, sizeof msg, "índice fuera de rango: %s (la lista está vacía)", number);
        else if (count == 1)
            snprintf(msg, sizeof msg, "índice fuera de rango: %s (es un solo número)", number);
        else
            snprintf(msg, sizeof msg, "índice fuera de rango: %s (va de 0 a %zu)", number, count - 1);
        fail(msg);
    } else {
        *position = (size_t)i;
        return 1;
    }
    return 0;
}

Value value_index(Value list, Value index)
{
    size_t i;
    double item = find_item(&list, &index, &i) ? value_items(&list)[i] : NAN;
    value_release(list);
    value_release(index);
    return value_number(item);
}

/* Si la lista está compartida, la cambia por una copia propia. */
static int make_unique(Value *v)
{
    if (!v->list || v->list->refs == 1) return 1;
    List *own = list_new(v->list->count);
    if (!own) return 0;
    memcpy(own->items, v->list->items, own->count * sizeof *own->items);
    list_release(v->list);
    v->list = own;
    return 1;
}

int value_set_item(Value *list, Value index, int op, Value value, double *old, double *now)
{
    size_t i;
    int ok = find_item(list, &index, &i);
    if (ok && value.list) {
        fail("los elementos de una lista deben ser números, no listas");
        ok = 0;
    }
    ok = ok && make_unique(list);
    if (ok) {
        double *item = list->list ? &list->list->items[i] : &list->number;
        *old = *item;
        *now = *item = op == '=' ? value.number : apply_operator(op, *item, value.number);
    }
    value_release(index);
    value_release(value);
    return ok;
}

void value_print(const Value *v)
{
    char text[FORMAT_BUFFER];
    if (!v->list) {
        printf("%s", format_number(text, sizeof text, v->number));
        return;
    }
    putchar('[');
    for (size_t i = 0; i < v->list->count; i++)
        printf("%s%s", i ? ", " : "", format_number(text, sizeof text, v->list->items[i]));
    putchar(']');
}
