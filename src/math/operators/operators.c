#include <math.h>
#include "operators.h"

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
        case OP_AND: return (int)a && (int)b;
        case OP_OR:  return (int)a || (int)b;
        case OP_XOR: return (int)a ^ (int)b;
        case OP_NOR: return !((int)a || (int)b);
        default:     return NAN;
    }
}
