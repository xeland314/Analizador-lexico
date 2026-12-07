#include <limits.h>
#include <math.h>
#include "operators.h"

int to_int(double x)
{
    /* (int)x solo está definido si trunc(x) cabe en un int. */
    if (x > -((double)INT_MAX + 1.0) - 1.0 && x < (double)INT_MAX + 1.0) return (int)x;
    return INT_MIN;
}

double apply_operator(int op, double a, double b)
{
    switch (op) {
        case '+':    return a + b;
        case '-':    return a - b;
        case '*':    return a * b;
        case '/':    return a / b;
        case '%':    return fmod(a, b);
        case '^':    return pow(a, b);
        case OP_EQ:  return a == b;
        case OP_NE:  return a != b;
        case OP_LT:  return a < b;
        case OP_LE:  return a <= b;
        case OP_GT:  return a > b;
        case OP_GE:  return a >= b;
        case OP_AND: return to_int(a) && to_int(b);
        case OP_OR:  return to_int(a) || to_int(b);
        case OP_XOR: return to_int(a) ^ to_int(b);
        case OP_NOR: return !(to_int(a) || to_int(b));
        default:     return NAN;
    }
}
