/*
 * Gramática de la calculadora.
 *
 * LALR(1) sin conflictos (%expect 0). Las claves para no necesitar GLR:
 *   - El lexer agrupa los operadores de un mismo nivel de precedencia en un
 *     solo token (ADDOP = + -, MULOP = * / %, RELOP = < <= > >=, ...) y pasa
 *     el operador concreto en yylval. Cada nivel es UNA regla y toda la
 *     aritmética vive en apply_operator() (src/math/operators).
 *   - ADDOP sirve también como signo unario, así que no hay reglas
 *     separadas para '+'/'-' unarios.
 *   - Las asignaciones (=, +=, -=, *=, /=) son un único token ASSIGN.
 *   - La cabecera "f(a, b) => cuerpo" la reconoce el lexer completa
 *     (token FUNCDEF), eliminando el conflicto R/R entre definir y llamar.
 *   - '{' ... '}' es siempre un bloque; un bloque con una sola expresión
 *     cubre el antiguo uso de llaves como agrupación.
 *   - "else if" no necesita precedencias: un if solo va seguido de ELSE
 *     cuando su "then" es un Block, nunca un Expr, así que no hay "dangling
 *     else" que resolver.
 *   - Lo que se ejecuta varias veces o en otro momento se captura como texto
 *     en el lexer y se vuelve a analizar con un yyparse anidado: el for entero
 *     (token FOR), cargar("archivo") (LOAD) y la cabecera "deriv(f," / "plot(f,"
 *     (HOF / PLOT), que lleva el NOMBRE de la función, no su valor.
 *
 * Evaluación perezosa: como los valores se calculan al reducir, las dos
 * ramas de un if/?: se analizan siempre. La rama no elegida se analiza con
 * ctx->skip > 0, lo que anula sus efectos (asignaciones, ++/-- y llamadas a
 * funciones de usuario). Sin esto, una función recursiva nunca terminaría.
 */

%code top {
    /* Pila inicial pequeña: cada llamada a una función de usuario anida un
       yyparse, y bison la agranda en el heap si una expresión la necesita. */
    #define YYINITDEPTH 16
}

%code requires {
    #include "core/context.h"
}

%code {
    #include <stdio.h>
    #include <stdlib.h>
    #include <math.h>
    #include "core/symbols.h"
    #include "core/functions.h"
    #include "core/control.h"
    #include "math/calculus/calculus.h"
    #include "math/operators/operators.h" /* también define M_PI */
    #include "math/builtins/math_builtins.h"
    #include "math/base_conversion/base_conv.h"
    #include "ui/colors.h"
    #include "ui/help.h"

    int yylex(YYSTYPE *lval);
    void yyerror(ParserContext *ctx, const char *msg);

    static void   show_result(ParserContext *ctx, double value);
    static void   print_value(ParserContext *ctx, double value);
    static double assign(ParserContext *ctx, char *name, int op, double value);
    static double increment(ParserContext *ctx, char *name, int delta, int postfix);
}

%define api.pure full
%define api.token.prefix {TK_}
%define parse.error verbose
%parse-param { ParserContext *ctx }
%expect 0

%union {
    double  real;
    char   *id;
    int     op;    /* código de operador (ver operators.h) o +1/-1 en INCDEC */
    int     base;  /* base destino de las conversiones */
    ArgList args;
}

%token EXIT TABLE HELP PRINT PRINTLINE IF ELSE ERROR DEGREES
%token <real> NUM
%token <id>   ID FUNCDEF FOR LOAD HOF PLOT
%token <op>   ASSIGN OROP XOR AND EQOP RELOP ADDOP MULOP POWOP INCDEC
%token <base> CONV

%type <real> Expr Assignment Statement Block StatementList IfHead IfExpr ElseBranch Command
%type <args> Args

%destructor { free($$); } <id>

/* De menor a mayor precedencia */
%right '?' ':'
%left  OROP
%left  XOR
%left  AND
%left  EQOP
%left  RELOP
%left  ADDOP
%left  MULOP
%precedence UNARY
%right POWOP
%precedence '!' DEGREES

%%

Program
    :   %empty
    |   Program Line
    ;

Line
    :   LineBody '\n'   { ctx->nlines++; }
    /* Un error dentro de una rama no elegida (if/?:) descarta la regla que
       debía restar su ctx->skip: al recuperarse, ya no queda ninguna abierta. */
    |   error '\n'      { ctx->nlines++; ctx->errors++; ctx->skip = 0; yyerrok; }
    |   EXIT            { YYACCEPT; }
    ;

LineBody
    :   %empty
    |   Assignment      { ctx->last_result = $1; }
    |   Expr            { show_result(ctx, $1); }
    |   Command
    ;

/* Los comandos también pueden ir dentro de un bloque (y por tanto en el
   cuerpo de un for o de una función): por eso respetan ctx->skip. Valen 0,
   salvo print, que vale lo que imprime, y for, que vale lo que valió su
   cuerpo en la última vuelta. */
Command
    :   TABLE                   { $$ = 0; if (!ctx->skip) symbol_print_table(); }
    |   HELP                    { $$ = 0; if (!ctx->skip) show_help(); }
    |   PRINTLINE '(' ')'       { $$ = 0; if (!ctx->skip) print_separator(); }
    |   PRINT '(' Expr ')'      { $$ = $3; if (!ctx->skip) print_value(ctx, $3); }
    |   CONV '(' Expr ')'       { $$ = 0; if (!ctx->skip) print_conversion($1, $3); }
    |   FUNCDEF                 { $$ = 0; if (!ctx->skip) function_define_from_text($1); free($1); }
    |   FOR                     { $$ = ctx->skip ? 0 : loop_run($1); free($1); }
    |   LOAD                    { $$ = 0; if (!ctx->skip) load_file($1, ctx->is_sub_eval); free($1); }
    |   PLOT Args ')'           { $$ = 0; if (!ctx->skip) plot_function($1, &$2); free($1); }
    ;

Assignment
    :   ID ASSIGN Expr          { $$ = assign(ctx, $1, $2, $3); }
    ;

Expr
    :   NUM
    |   ID                      { $$ = symbol_get($1); free($1); }
    |   ID '(' Args ')'         { $$ = ctx->skip ? 0 : function_call($1, &$3); free($1); }
    |   HOF Args ')'            { $$ = ctx->skip ? 0 : higher_order_call($1, &$2); free($1); }
    |   ID INCDEC               { $$ = increment(ctx, $1, $2, 1); }
    |   INCDEC ID               { $$ = increment(ctx, $2, $1, 0); }
    |   '(' Expr ')'            { $$ = $2; }
    |   '[' Expr ']'            { $$ = $2; }
    |   '|' Expr '|'            { $$ = fabs($2); }
    |   Block
    |   IfExpr
    |   ADDOP Expr %prec UNARY  { $$ = ($1 == '-') ? -$2 : $2; }
    |   '!' Expr %prec UNARY    { $$ = !to_int($2); }
    |   Expr '!'                { $$ = factorial($1); }
    |   Expr DEGREES            { $$ = $1 * M_PI / 180.0; }
    |   Expr OROP  Expr         { $$ = apply_operator($2, $1, $3); }
    |   Expr XOR   Expr         { $$ = apply_operator($2, $1, $3); }
    |   Expr AND   Expr         { $$ = apply_operator($2, $1, $3); }
    |   Expr EQOP  Expr         { $$ = apply_operator($2, $1, $3); }
    |   Expr RELOP Expr         { $$ = apply_operator($2, $1, $3); }
    |   Expr ADDOP Expr         { $$ = apply_operator($2, $1, $3); }
    |   Expr MULOP Expr         { $$ = apply_operator($2, $1, $3); }
    |   Expr POWOP Expr         { $$ = apply_operator($2, $1, $3); }
    |   Expr '?'                { ctx->skip += !$1; }
        Expr ':'                { ctx->skip += (int)!!$1 - !$1; }
        Expr                    { ctx->skip -= !!$1; $$ = $1 ? $4 : $7; }
    ;

/* if (c) {..} [else {..} | else if (d) {..} ...]: la rama else se analiza
   con ctx->skip si la condición fue cierta; un "else if" encadenado abre su
   propio IfHead dentro de ella. */
IfExpr
    :   IfHead Block            { ctx->skip -= !$1; $$ = $1 ? $2 : 0; }
    |   IfHead Block ELSE       { ctx->skip += (int)!!$1 - !$1; }
        ElseBranch              { ctx->skip -= !!$1; $$ = $1 ? $2 : $5; }
    ;

ElseBranch
    :   Block
    |   IfExpr
    ;

/* Evalúa la condición y, si es falsa, desactiva los efectos del bloque "then". */
IfHead
    :   IF '(' Expr ')'         { $$ = ($3 != 0); ctx->skip += !$$; }
    ;

Args
    :   Expr                    { $$.vals[0] = $1; $$.count = 1; }
    |   Args ',' Expr           {
            $$ = $1;
            if ($$.count < MAX_ARGS) $$.vals[$$.count++] = $3;
        }
    ;

/* Un bloque vale lo que su última sentencia. */
Block
    :   '{' Separators StatementList '}'    { $$ = $3; }
    ;

StatementList
    :   Statement                           { $$ = $1; }
    |   StatementList Separator             { $$ = $1; }
    |   StatementList Separator Statement   { $$ = $3; }
    ;

Statement
    :   Assignment
    |   Expr
    |   Command
    ;

Separators
    :   %empty
    |   Separators Separator
    ;

Separator
    :   ';'
    |   '\n'
    ;

%%

void yyerror(ParserContext *ctx, const char *msg)
{
    (void)ctx;
    fprintf(stderr, "%s>> Error de sintaxis: %s%s\n", PROJO, msg, NORMAL);
}

static void show_result(ParserContext *ctx, double value)
{
    ctx->last_result = value;
    if (!ctx->is_sub_eval)
        printf("%s\t>>\t%s%.16f%s\n", NAMARILLO, CAZUL, value, NORMAL);
}

/* print() muestra el valor siempre, también dentro de funciones y bucles. */
static void print_value(ParserContext *ctx, double value)
{
    ctx->last_result = value;
    printf("%s\t>>\t%s%.16f%s\n", NAMARILLO, CAZUL, value, NORMAL);
}

/* op es '=' para la asignación simple o el operador de +=, -=, *=, /=. */
static double assign(ParserContext *ctx, char *name, int op, double value)
{
    if (op != '=') value = apply_operator(op, symbol_get(name), value);
    if (!ctx->skip) symbol_set(name, value);
    free(name);
    return value;
}

/* x++ / x-- devuelven el valor previo; ++x / --x el nuevo. */
static double increment(ParserContext *ctx, char *name, int delta, int postfix)
{
    double old = symbol_get(name);
    if (!ctx->skip) symbol_set(name, old + delta);
    free(name);
    return postfix ? old : old + delta;
}
