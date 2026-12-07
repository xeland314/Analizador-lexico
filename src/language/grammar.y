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
    #include "math/operators/operators.h" /* también define M_PI */
    #include "math/builtins/math_builtins.h"
    #include "math/base_conversion/base_conv.h"
    #include "ui/colors.h"
    #include "ui/help.h"

    int yylex(YYSTYPE *lval);
    void yyerror(ParserContext *ctx, const char *msg);

    static void   show_result(ParserContext *ctx, double value);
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
%token <id>   ID FUNCDEF
%token <op>   ASSIGN OROP XOR AND EQOP RELOP ADDOP MULOP POWOP INCDEC
%token <base> CONV

%type <real> Expr Assignment Statement Block StatementList IfHead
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
    |   error '\n'      { ctx->nlines++; ctx->skip = 0; yyerrok; }
    |   EXIT            { YYACCEPT; }
    ;

LineBody
    :   %empty
    |   Assignment      { ctx->last_result = $1; }
    |   Expr            { show_result(ctx, $1); }
    |   Command
    ;

Command
    :   TABLE                   { symbol_print_table(); }
    |   HELP                    { show_help(); }
    |   PRINTLINE '(' ')'       { print_separator(); }
    |   PRINT '(' Expr ')'      { show_result(ctx, $3); }
    |   CONV '(' Expr ')'       { print_conversion($1, $3); }
    |   FUNCDEF                 { function_define_from_text($1); free($1); }
    ;

Assignment
    :   ID ASSIGN Expr          { $$ = assign(ctx, $1, $2, $3); }
    ;

Expr
    :   NUM
    |   ID                      { $$ = symbol_get($1); free($1); }
    |   ID '(' Args ')'         { $$ = ctx->skip ? 0 : function_call($1, &$3); free($1); }
    |   ID INCDEC               { $$ = increment(ctx, $1, $2, 1); }
    |   INCDEC ID               { $$ = increment(ctx, $2, $1, 0); }
    |   '(' Expr ')'            { $$ = $2; }
    |   '[' Expr ']'            { $$ = $2; }
    |   '|' Expr '|'            { $$ = fabs($2); }
    |   Block
    |   IfHead Block            { ctx->skip -= !$1; $$ = $1 ? $2 : 0; }
    |   IfHead Block ELSE       { ctx->skip += (int)!!$1 - !$1; }
        Block                   { ctx->skip -= !!$1; $$ = $1 ? $2 : $5; }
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

size_t lexer_error_line(char *out, size_t cap, size_t *col);
int line_editor_is_interactive(void);
int line_editor_prompt_width(void);

/* Escribe `indent` espacios y un ^ bajo el byte `col` de `line`, copiando
   los tabuladores y contando cada carácter UTF-8 como una columna. */
static void print_caret(const char *line, size_t col, int indent)
{
    fprintf(stderr, "%*s", indent, "");
    for (size_t i = 0; i < col && line[i]; i++) {
        unsigned char c = (unsigned char)line[i];
        if (c == '\t') fputc('\t', stderr);
        else if ((c & 0xC0) != 0x80) fputc(' ', stderr);
    }
    fprintf(stderr, "%s^%s\n", NROJO, NORMAL);
}

/*
 * En modo interactivo la línea ya está en pantalla: basta un ^ bajo la
 * columna, alineado con el prompt. Leyendo de un archivo o dentro del
 * cuerpo de una función, se repite la línea y se señala debajo.
 */
static char   last_error_line[1024];
static size_t last_error_col;

/* Línea y columna (en bytes) del último error de sintaxis; para los tests. */
const char *parser_last_error(size_t *col)
{
    *col = last_error_col;
    return last_error_line;
}

void yyerror(ParserContext *ctx, const char *msg)
{
    char *line = last_error_line;
    size_t col;
    size_t len = lexer_error_line(line, sizeof last_error_line, &col);
    last_error_col = col;
    int on_screen = !ctx->is_sub_eval && line_editor_is_interactive();

    if (on_screen) print_caret(line, col, line_editor_prompt_width());
    fprintf(stderr, "%s>> Error de sintaxis: %s%s\n", PROJO, msg, NORMAL);
    if (!on_screen && len > 0) {
        fprintf(stderr, "   %s\n", line);
        print_caret(line, col, 3);
    }
}

static void show_result(ParserContext *ctx, double value)
{
    ctx->last_result = value;
    if (!ctx->is_sub_eval)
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
