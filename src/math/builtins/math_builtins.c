#include <math.h>
#include <ctype.h>
#include <stddef.h>
#include <string.h>
#include "math_builtins.h"

double factorial(double x) { return tgamma(x + 1.0); }

static double sec(double x)   { return 1.0 / cos(x); }
static double csc(double x)   { return 1.0 / sin(x); }
static double cot(double x)   { return 1.0 / tan(x); }
static double fabs_(double x) { return fabs(x); }

/* Cada entrada: alias separados por '|', aridad y la función de C. */
typedef struct {
    const char *names;
    int arity;
    union {
        double (*f1)(double);
        double (*f2)(double, double);
    } fn;
} Builtin;

#define F1(names, f) { names, 1, { .f1 = f } }
#define F2(names, f) { names, 2, { .f2 = f } }

static const Builtin BUILTINS[] = {
    F1("sin|sen", sin),           F1("cos", cos),
    F1("tan", tan),               F1("sec", sec),
    F1("csc|cosec", csc),         F1("ctg|cot|cotan", cot),
    F1("asin|asen|arcsen", asin), F1("acos|arccos", acos),
    F1("atan|arctan", atan),      F1("sinh|senh", sinh),
    F1("cosh", cosh),             F1("tanh", tanh),
    F1("asinh|asenh|arcsenh", asinh),
    F1("acosh|arccosh", acosh),   F1("atanh|arctanh", atanh),
    F1("sqrt", sqrt),             F1("cbrt", cbrt),
    F1("exp", exp),               F1("log|ln", log),
    F1("log10", log10),           F1("log2", log2),
    F1("abs", fabs_),             F1("gamma", tgamma),
    F2("atan2", atan2),           F2("hypot", hypot),
};

/* ¿`name` coincide (sin mayúsculas) con alguno de los alias de `names`? */
static int matches(const char *name, const char *names)
{
    size_t len = strlen(name);
    while (*names) {
        size_t alias = strcspn(names, "|");
        size_t i = 0;
        while (i < alias && i < len && tolower((unsigned char)name[i]) == names[i]) i++;
        if (i == alias && i == len) return 1;
        names += alias + (names[alias] == '|');
    }
    return 0;
}

int evaluate_builtin(const char *name, const double *args, int count, double *out)
{
    for (size_t i = 0; i < sizeof BUILTINS / sizeof *BUILTINS; i++) {
        const Builtin *b = &BUILTINS[i];
        if (b->arity != count || !matches(name, b->names)) continue;
        *out = (count == 1) ? b->fn.f1(args[0]) : b->fn.f2(args[0], args[1]);
        return 1;
    }
    return 0;
}

const char *builtin_names_at(size_t i)
{
    return i < sizeof BUILTINS / sizeof *BUILTINS ? BUILTINS[i].names : NULL;
}
