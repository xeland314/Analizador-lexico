#include <complex.h>
#include <math.h>
#include "math/complex/complex.h"
#include "core/symbols.h"
#include "math/builtins/math_builtins.h"
#include "math/operators/operators.h"
#include "ui/report.h"

/* C99 garantiza esta disposición. a + b*I no vale: con infinitos da NAN. */
typedef union {
    double parts[2];
    double complex z;
} Parts;

static double complex to_c(Value v)
{
    Parts p = { { v.number, v.imag } };
    return p.z;
}

static Value from_c(double complex z)
{
    Parts p;
    p.z = z;
    return value_complex(p.parts[0], p.parts[1]);
}

int complex_active(void)
{
    return symbol_imaginary_active();
}

/* --- Operadores --------------------------------------------------------------- */

static Value multiply(Value a, Value b)
{
    /* Con un factor real, por partes: (1 + inf*i) * 2 no da NAN. */
    if (a.imag == 0) return value_complex(a.number * b.number, a.number * b.imag);
    if (b.imag == 0) return value_complex(a.number * b.number, a.imag * b.number);
    return from_c(to_c(a) * to_c(b));
}

static Value divide(Value a, Value b)
{
    if (b.imag == 0) return value_complex(a.number / b.number, a.imag / b.number);
    return from_c(to_c(a) / to_c(b));
}

static Value power(Value a, Value b)
{
    /* Exponentes enteros: multiplicando, i^2 es -1 exacto. */
    if (b.imag == 0 && b.number == trunc(b.number) && fabs(b.number) <= 1024) {
        Value result = value_number(1), square = a;
        for (int n = (int)fabs(b.number); n > 0; n /= 2) {
            if (n % 2) result = multiply(result, square);
            if (n > 1) square = multiply(square, square);
        }
        return b.number < 0 ? divide(value_number(1), result) : result;
    }
    if (a.number == 0 && a.imag == 0) return value_number(b.number > 0 ? 0 : NAN);
    return from_c(cpow(to_c(a), to_c(b)));
}

Value complex_operate(int op, Value a, Value b)
{
    switch (op) {
        case '+':   return value_complex(a.number + b.number, a.imag + b.imag);
        case '-':   return value_complex(a.number - b.number, a.imag - b.imag);
        case '*':   return multiply(a, b);
        case '/':   return divide(a, b);
        case '^':   return power(a, b);
        case OP_EQ: return value_number(a.number == b.number && a.imag == b.imag);
        case OP_NE: return value_number(a.number != b.number || a.imag != b.imag);
        case OP_LT: case OP_LE: case OP_GT: case OP_GE:
            report_error("los números complejos no tienen orden: compare re(z), im(z) o abs(z)");
            break;
        case '%':
            report_error("%% no admite números complejos");
            break;
        default:
            report_error("los operadores lógicos no admiten números complejos");
    }
    return value_number(NAN);
}

/* --- Funciones ---------------------------------------------------------------- */

static Value fn_abs(Value z)  { return value_number(hypot(z.number, z.imag)); }
static Value fn_re(Value z)   { return value_number(z.number); }
static Value fn_im(Value z)   { return value_number(z.imag); }
static Value fn_conj(Value z) { return value_complex(z.number, -z.imag); }
static Value fn_arg(Value z)  { return value_number(atan2(z.imag, z.number)); }
static Value fn_exp(Value z)  { return from_c(cexp(to_c(z))); }
static Value fn_log(Value z)  { return from_c(clog(to_c(z))); }
static Value fn_sin(Value z)  { return from_c(csin(to_c(z))); }
static Value fn_cos(Value z)  { return from_c(ccos(to_c(z))); }
static Value fn_sqrt(Value z) { return from_c(csqrt(to_c(z))); }

static const struct {
    const char *names;
    int only_complex; /* no hay una predefinida real con ese nombre */
    Value (*fn)(Value z);
} FUNCTIONS[] = {
    { "sqrt",    0, fn_sqrt }, { "exp",  0, fn_exp }, { "log|ln", 0, fn_log },
    { "sin|sen", 0, fn_sin },  { "cos",  0, fn_cos }, { "abs",    0, fn_abs },
    { "re",      1, fn_re },   { "im",   1, fn_im },
    { "conj",    1, fn_conj }, { "arg",  1, fn_arg },
};
#define NFUNCTIONS (sizeof FUNCTIONS / sizeof *FUNCTIONS)

int complex_evaluate(const char *name, Value z, Value *out)
{
    for (size_t i = 0; i < NFUNCTIONS; i++) {
        if (!builtin_name_matches(name, FUNCTIONS[i].names)) continue;
        *out = FUNCTIONS[i].fn(z);
        return 1;
    }
    return 0;
}

int complex_function_exists(const char *name)
{
    for (size_t i = 0; i < NFUNCTIONS; i++)
        if (FUNCTIONS[i].only_complex && builtin_name_matches(name, FUNCTIONS[i].names)) return 1;
    return 0;
}
