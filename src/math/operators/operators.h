#ifndef OPERATORS_H
#define OPERATORS_H

/**
 * @file operators.h
 * @brief Operadores binarios de la calculadora.
 *
 * El lexer agrupa los operadores que comparten nivel de precedencia en un
 * mismo token (ADDOP, MULOP, RELOP, ...) y entrega en yylval el código del
 * operador concreto. Así la gramática tiene una sola regla por nivel y toda
 * la aritmética se resuelve aquí.
 *
 * Los operadores de un carácter usan su propio código ASCII ('+', '-', '*',
 * '/', '%', '^'); los de varios caracteres usan los valores de OpCode.
 */
#ifndef M_PI
    #define M_PI 3.14159265358979323846
#endif
#ifndef M_E
    #define M_E 2.71828182845904523536
#endif

typedef enum {
    OP_EQ = 256, /* == */
    OP_NE,       /* != */
    OP_LT,       /* <  */
    OP_LE,       /* <= */
    OP_GT,       /* >  */
    OP_GE,       /* >= */
    OP_AND,      /* && */
    OP_OR,       /* || */
    OP_XOR,      /* xor */
    OP_NOR       /* nor */
} OpCode;

/**
 * Trunca `x` a int como el cast (int)x, pero sin comportamiento indefinido:
 * NaN y los valores fuera de rango dan INT_MIN, igual que la instrucción de
 * conversión de x86 (así el resultado no cambia en la plataforma habitual).
 */
int to_int(double x);

/** Aplica el operador `op` a `a` y `b`. */
double apply_operator(int op, double a, double b);

#endif
