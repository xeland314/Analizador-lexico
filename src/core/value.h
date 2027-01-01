#ifndef VALUE_H
#define VALUE_H

/**
 * @file value.h
 * @brief Valores del lenguaje: un número o una lista de números reales.
 *
 * Un número es real si imag == 0 y complejo si no (ver math/complex/complex.h).
 * Se crean con value_complex, que mantiene esa regla: nunca hay un imag NAN.
 *
 * Un número y una lista de un elemento son lo mismo, y siempre se guardan como
 * número: así [ ] sigue sirviendo para agrupar ([1 + 2] * 3) y x[0] es x.
 * Ninguna List tiene, por tanto, un solo elemento (sí puede estar vacía).
 *
 * Una lista se comparte contando referencias y se copia solo al cambiar un
 * elemento (value_set_item), así que se comporta como una copia: tras w = v,
 * cambiar w[0] no altera v (demostrado en formal/Calculadora/Listas.lean).
 *
 * Quien tiene un Value es dueño de una referencia. Las funciones que reciben
 * un Value por valor se quedan con ella (la liberan o la devuelven); las que
 * reciben un `const Value *` no.
 */

#include <stddef.h>

typedef struct {
    int    refs;
    size_t count, cap;
    double items[];
} List;

/** Debe coincidir con Value en symbols.zig y en tests/helpers.zig. */
typedef struct {
    double number; /* NAN si es una lista; la parte real si es complejo */
    double imag;   /* 0 si es real o una lista */
    List  *list;   /* NULL si es un número */
} Value;

/* También las usa la tabla de símbolos (Zig). Aceptan NULL. */
List *list_retain(List *list);
void  list_release(List *list);

static inline Value value_number(double x)
{
    Value v = { x, 0, NULL };
    return v;
}

/** re + im·i. Si alguna parte es NAN, el número NAN. */
static inline Value value_complex(double re, double im)
{
    int undefined = re != re || im != im;
    Value v = { undefined ? re + im : re, undefined || im == 0 ? 0 : im, NULL };
    return v;
}

static inline int value_is_complex(const Value *v)
{
    return v->imag != 0;
}

/** Otra referencia al mismo valor. */
static inline Value value_copy(const Value *v)
{
    Value copy = { v->number, v->imag, list_retain(v->list) };
    return copy;
}

static inline void value_release(Value v)
{
    if (v.list) list_release(v.list);
}

/** Lista de `count` elementos (no 1) sin inicializar; el número NAN si no hay memoria. */
Value value_new_list(size_t count);

/** Cantidad de elementos y acceso a ellos, también para un número (1). De un
    complejo, value_items solo da la parte real. */
static inline size_t value_count(const Value *v)
{
    return v->list ? v->list->count : 1;
}
static inline const double *value_items(const Value *v)
{
    return v->list ? v->list->items : &v->number;
}

/** La lista [a, b]. Una lista como elemento es un error, y ese elemento, NAN. */
Value value_pair(Value a, Value b);

/** Añade `item` al final de una lista que no se comparte (la de value_pair). */
Value value_append(Value list, Value item);

/** El número real que es `v`. Si no lo es, error ("what: se esperaba...") y NAN. */
double value_to_number(Value v, const char *what);

/** ¿Es distinto de cero? Una lista como condición es un error y vale 0. */
int value_truth(Value v);

/** Aplica `f` al número o a cada elemento. Con un complejo, error y NAN. */
Value value_map(Value v, double (*f)(double));

/** Como value_map, para una `f` lineal: admite complejos (va por partes). */
Value value_map_linear(Value v, double (*f)(double));

/** |v|: valor absoluto, o módulo de un complejo. */
Value value_abs(Value v);

/**
 * Operador binario (ver operators.h). Con listas, elemento a elemento; un
 * número se combina con todos. Longitudes distintas: error y NAN.
 */
Value value_operate(int op, Value a, Value b);

/** list[index], desde 0. Error y NAN si no hay tal elemento. */
Value value_index(Value list, Value index);

/**
 * *list[index] = value; `op` es '=' o el operador de +=, -=, *= y /=.
 * @return 1 y los valores anterior y nuevo en *old y *now; 0 (con un mensaje)
 *         si no se pudo.
 */
int value_set_item(Value *list, Value index, int op, Value value, double *old, double *now);

/** Escribe el valor en stdout: 3, 1 + 2i o [1, 2, 3]. */
void value_print(const Value *v);

#endif
