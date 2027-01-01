#include <math.h>
#include <ctype.h>
#include <stddef.h>
#include <string.h>
#include <stdint.h>
#include "math_builtins.h"

double factorial(double x) { return tgamma(x + 1.0); }

static double sec(double x)   { return 1.0 / cos(x); }
static double csc(double x)   { return 1.0 / sin(x); }
static double cot(double x)   { return 1.0 / tan(x); }
static double fabs_(double x) { return fabs(x); }

#define ENTERO_MAX 9007199254740991.0 /* 2^53 - 1: mayor entero exacto en un double */

/* ¿`x` es un entero finito con |x| <= 2^53 - 1? */
static int es_entero_exacto(double x)
{
    return isfinite(x) && fabs(x) <= ENTERO_MAX && x == floor(x);
}

static double fn_floor(double x) { return floor(x); }
static double fn_ceil(double x)  { return ceil(x); }
static double fn_trunc(double x) { return trunc(x); }
static double fn_round(double x) { return round(x); }

/* round(x, n): redondea x a n decimales (n puede ser negativo). */
static double round_dec(double x, double n)
{
    if (!isfinite(n) || n != floor(n)) return NAN;
    if (!isfinite(x)) return x;
    if (n >= 0) {
        double escala = pow(10.0, n);
        double y = x * escala;
        /* Sin cifras decimales que redondear (o la escala desborda): x ya es exacto. */
        if (!isfinite(y) || fabs(y) >= 9007199254740992.0) return x;
        return round(y) / escala;
    }
    double escala = pow(10.0, -n);
    if (!isfinite(escala)) return copysign(0.0, x);
    return round(x / escala) * escala;
}

static double fn_min(const double *a, int n)
{
    double r = a[0];
    for (int i = 0; i < n; i++) {
        if (isnan(a[i])) return NAN;
        if (a[i] < r) r = a[i];
    }
    return r;
}

static double fn_max(const double *a, int n)
{
    double r = a[0];
    for (int i = 0; i < n; i++) {
        if (isnan(a[i])) return NAN;
        if (a[i] > r) r = a[i];
    }
    return r;
}

/* mcd de dos enteros exactos no negativos (fmod es exacto sobre doubles). */
static double mcd2(double a, double b)
{
    while (b != 0.0) {
        double t = fmod(a, b);
        a = b;
        b = t;
    }
    return a;
}

static double fn_gcd(const double *a, int n)
{
    double g = 0.0;
    for (int i = 0; i < n; i++) {
        if (!es_entero_exacto(a[i])) return NAN;
        g = mcd2(g, fabs(a[i]));
    }
    return g;
}

static double fn_lcm(const double *a, int n)
{
    double l = 1.0;
    for (int i = 0; i < n; i++)
        if (!es_entero_exacto(a[i])) return NAN;
    for (int i = 0; i < n; i++) {
        double v = fabs(a[i]);
        if (v == 0.0 || l == 0.0) { l = 0.0; continue; }
        l = l / mcd2(l, v) * v; /* la división es exacta */
        if (l > ENTERO_MAX) return NAN; /* si se pasa de 2^53 el producto redondea por encima */
    }
    return l;
}

/* Combinaciones C(n, r) y permutaciones P(n, r). Exactas mientras quepan en
 * 2^53; después se siguen aproximando y se corta al llegar a infinito. */
static int args_combinatoria(double n, double r)
{
    return isfinite(n) && isfinite(r) && n >= 0 && r >= 0 && n == floor(n) && r == floor(r);
}

static double fn_ncr(double n, double r)
{
    if (!args_combinatoria(n, r)) return NAN;
    if (r > n) return 0.0;
    if (r > n - r) r = n - r;
    double res = 1.0;
    int exacto = n <= ENTERO_MAX;
    for (double i = 1.0; i <= r; i += 1.0) {
        double m = n - r + i;
        if (exacto) {
            /* res * m / i sin pasar por un intermedio inexacto: i/g divide a res. */
            double g = mcd2(m, i);
            double sig = (res / (i / g)) * (m / g);
            if (sig <= ENTERO_MAX) { res = sig; continue; }
            exacto = 0;
        }
        /* El producto puede desbordar aunque el resultado quepa. */
        res = isinf(res * m) ? res / i * m : res * m / i;
        if (isinf(res)) return res;
    }
    return res;
}

static double fn_npr(double n, double r)
{
    if (!args_combinatoria(n, r)) return NAN;
    if (r > n) return 0.0;
    double res = 1.0;
    for (double i = 0.0; i < r; i += 1.0) {
        res *= n - i;
        if (isinf(res)) return res;
    }
    return res;
}

uint64_t system_entropy(void); /* del sistema operativo; en core/symbols.zig */

/* PRNG propio (splitmix64), sembrado la primera vez que se usa. */
static uint64_t rng_estado;
static int rng_sembrado;

static double aleatorio01(void)
{
    if (!rng_sembrado) {
        rng_estado = system_entropy();
        rng_sembrado = 1;
    }
    uint64_t z = (rng_estado += 0x9E3779B97F4A7C15ULL);
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
    z ^= z >> 31;
    return (double)(z >> 11) * (1.0 / 9007199254740992.0); /* [0, 1) */
}

static double fn_random0(void) { return aleatorio01(); }

/* random(a, b): uniforme en [a, b); si a > b se intercambian. */
static double fn_random2(double a, double b)
{
    if (!isfinite(a) || !isfinite(b)) return NAN;
    if (a > b) { double t = a; a = b; b = t; }
    if (a == b) return a;
    double u = aleatorio01();
    double r = a * (1.0 - u) + b * u; /* no desborda aunque b - a sí */
    if (r >= b) r = nextafter(b, a);
    if (r < a) r = a;
    return r;
}

/* Cada entrada: alias separados por '|', aridad y la función de C.
 * aridad -1 = variádica (1..MAX_ARGS valores). */
typedef struct {
    const char *names;
    int arity;
    union {
        double (*f0)(void);
        double (*f1)(double);
        double (*f2)(double, double);
        double (*fv)(const double *, int);
    } fn;
} Builtin;

#define F0(names, f) { names, 0, { .f0 = f } }
#define F1(names, f) { names, 1, { .f1 = f } }
#define F2(names, f) { names, 2, { .f2 = f } }
#define FV(names, f) { names, -1, { .fv = f } }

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
    F1("floor", fn_floor),        F1("ceil", fn_ceil),
    F1("trunc", fn_trunc),
    F1("round|redondear", fn_round), F2("round|redondear", round_dec),
    FV("min", fn_min),            FV("max", fn_max),
    FV("gcd|mcd", fn_gcd),        FV("lcm|mcm", fn_lcm),
    F2("ncr", fn_ncr),            F2("npr", fn_npr),
    F0("random|aleatorio", fn_random0), F2("random|aleatorio", fn_random2),
};

/* ¿`name` coincide (sin mayúsculas) con alguno de los alias de `names`? */
int builtin_name_matches(const char *name, const char *names)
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
        if (!builtin_name_matches(name, b->names)) continue;
        if (b->arity == -1) {
            if (count < 1) continue;
            *out = b->fn.fv(args, count);
        } else if (b->arity != count) {
            continue;
        } else if (count == 0) {
            *out = b->fn.f0();
        } else if (count == 1) {
            *out = b->fn.f1(args[0]);
        } else {
            *out = b->fn.f2(args[0], args[1]);
        }
        return 1;
    }
    return 0;
}

int builtin_exists(const char *name)
{
    for (size_t i = 0; i < sizeof BUILTINS / sizeof *BUILTINS; i++)
        if (builtin_name_matches(name, BUILTINS[i].names)) return 1;
    return 0;
}

int builtin_is_variadic(const char *name)
{
    for (size_t i = 0; i < sizeof BUILTINS / sizeof *BUILTINS; i++)
        if (BUILTINS[i].arity == -1 && builtin_name_matches(name, BUILTINS[i].names)) return 1;
    return 0;
}

const char *builtin_names_at(size_t i)
{
    return i < sizeof BUILTINS / sizeof *BUILTINS ? BUILTINS[i].names : NULL;
}
