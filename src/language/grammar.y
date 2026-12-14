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
 *     (token FOR), cargar("archivo") (LOAD), la cabecera "deriv(f," o
 *     "plot(x^2," (HOF / PLOT), que lleva el NOMBRE de la función o la
 *     expresión, no su valor, y la llamada "sum(i, 1, n, expr)" (SUM) completa.
 *
 * Evaluación perezosa: como los valores se calculan al reducir, las dos
 * ramas de un if/?: se analizan siempre. La rama no elegida se analiza con
 * ctx->skip > 0, lo que anula sus efectos (asignaciones, ++/-- y llamadas a
 * funciones de usuario). Sin esto, una función recursiva nunca terminaría.
 * break, continue y return hacen lo mismo con ctx->jump: el resto del cuerpo se
 * analiza (y sus errores de sintaxis se detectan) pero no hace nada, y quien lo
 * evalúa (loop_run o call_user_function) mira después qué salto quedó pendiente.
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
    #include <string.h>
    #include <math.h>
    #include "core/symbols.h"
    #include "core/functions.h"
    #include "core/control.h"
    #include "math/calculus/calculus.h"
    #include "math/operators/operators.h" /* también define M_PI */
    #include "math/builtins/math_builtins.h"
    #include "math/base_conversion/base_conv.h"
    #include "ui/colors.h"
    #include "ui/format.h"
    #include "ui/help.h"

    int yylex(YYSTYPE *lval);
    void yyerror(ParserContext *ctx, const char *msg);
    int  lexer_cancelled(void);
    void lexer_clear_cancelled(void);

    static void   end_line(ParserContext *ctx);
    static void   show_result(ParserContext *ctx, double value);
    static void   set_decimals(double n);
    static void   run_file(ParserContext *ctx, const char *path);
    static void   print_value(ParserContext *ctx, double value);
    static void   jump(ParserContext *ctx, int kind, double value);
    static double assign(ParserContext *ctx, char *name, int op, double value);
    static double increment(ParserContext *ctx, char *name, int delta, int postfix);
}

%define api.pure full
%define api.token.prefix {TK_}
%define parse.error verbose
/* LAC: comprueba que el siguiente token encaja ANTES de las reducciones por
   defecto. Sin esto, "x = 1 ++ 2" asignaría x (o "1 ++ 2" mostraría 1) y solo
   después daría el error. */
%define parse.lac full
%parse-param { ParserContext *ctx }
%expect 0

%union {
    double  real;
    char   *id;
    int     op;    /* código de operador (ver operators.h) o +1/-1 en INCDEC */
    int     base;  /* base destino de las conversiones */
    ArgList args;
}

/* Los alias entre comillas son los nombres que aparecen en los errores. */
%token EXIT      "exit"
%token TABLE     "tabla_de_valores"
%token HELP      "help"
%token PRINT     "print"
%token PRINTLINE "printline"
%token IF        "if"
%token ELSE      "else"
%token BREAK     "break"
%token CONTINUE  "continue"
%token RETURN    "return"
%token ERROR     "símbolo no válido"
%token CANCEL    "Ctrl-C"
%token DEGREES   "grados (º)"
%token DECIMALS  "decimales"
%token <id>   HELP_TOPIC "tema de ayuda"
%token <real> NUM       "número"
%token <id>   ID        "identificador"
%token <id>   FUNCDEF   "definición de función"
%token <id>   FOR       "for"
%token <id>   LOAD      "cargar"
%token <id>   HOF       "deriv/integral/sum"
%token <id>   PLOT      "plot"
%token <id>   SUM       "sum"
%token <op>   ASSIGN    "asignación (= += -= *= /=)"
%token <op>   OROP      "operador || nor"
%token <op>   XOR       "xor"
%token <op>   AND       "operador &&"
%token <op>   EQOP      "operador == !="
%token <op>   RELOP     "operador < <= > >="
%token <op>   ADDOP     "operador + -"
%token <op>   MULOP     "operador * / %"
%token <op>   POWOP     "operador ^"
%token <op>   INCDEC    "operador ++ --"
%token <base> CONV      "conversión de base"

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

Input
    :   Program
    |   Program LineBody    { end_line(ctx); } /* última línea sin '\n' */
    ;

Program
    :   %empty
    |   Program Line
    ;

Line
    :   '\n'            { end_line(ctx); }
    |   LineBody '\n'   { end_line(ctx); }
    /* Un error dentro de una rama no elegida (if/?:) descarta la regla que
       debía restar su ctx->skip: al recuperarse, ya no queda ninguna abierta. */
    |   error '\n'      {
            end_line(ctx);
            ctx->errors++;
            ctx->skip = 0;
            yyerrok;
            /* El resto de un cuerpo a medias no es código suelto que ejecutar. */
            if (ctx->is_sub_eval == EVAL_BODY) YYABORT;
        }
    /* Ctrl-C: se olvida la línea, el bloque o la captura a medias. */
    |   CANCEL          { lexer_clear_cancelled(); }
    |   error CANCEL    { lexer_clear_cancelled(); ctx->skip = 0; ctx->jump = JUMP_NONE; yyerrok; }
    |   EXIT            { YYACCEPT; }
    ;

LineBody
    :   Assignment      { if (!context_idle(ctx)) ctx->last_result = $1; }
    |   Expr            { if (!context_idle(ctx)) show_result(ctx, $1); }
    |   Command
    ;

/* Los comandos también pueden ir dentro de un bloque (y por tanto en el
   cuerpo de un for o de una función): por eso respetan ctx->skip. Valen 0,
   salvo print, que vale lo que imprime, y for, que vale lo que valió su
   cuerpo en la última vuelta que llegó al final. */
Command
    :   TABLE                   { $$ = 0; if (!context_idle(ctx)) symbol_print_table(); }
    |   HELP                    { $$ = 0; if (!context_idle(ctx)) show_help(); }
    |   HELP_TOPIC              { $$ = 0; if (!context_idle(ctx)) show_help_topic($1); free($1); }
    |   DECIMALS ')'            { $$ = 0; if (!context_idle(ctx)) format_reset_decimals(); }
    |   DECIMALS Expr ')'       { $$ = 0; if (!context_idle(ctx)) set_decimals($2); }
    |   PRINTLINE '(' ')'       { $$ = 0; if (!context_idle(ctx)) print_separator(); }
    |   PRINT '(' Expr ')'      { $$ = $3; if (!context_idle(ctx)) print_value(ctx, $3); }
    |   CONV '(' Expr ')'       { $$ = 0; if (!context_idle(ctx)) print_conversion($1, $3); }
    |   FUNCDEF                 { $$ = 0; if (!context_idle(ctx)) function_define_from_text($1); free($1); }
    |   FOR                     { $$ = context_idle(ctx) ? 0 : loop_run(ctx, $1); free($1); }
    |   LOAD                    { $$ = 0; if (!context_idle(ctx)) run_file(ctx, $1); free($1); }
    |   PLOT Args ')'           { $$ = 0; if (!context_idle(ctx)) plot_function(ctx, $1, &$2); free($1); }
    |   BREAK                   { $$ = 0; jump(ctx, JUMP_BREAK, 0); }
    |   CONTINUE                { $$ = 0; jump(ctx, JUMP_CONTINUE, 0); }
    |   RETURN                  { $$ = 0; jump(ctx, JUMP_RETURN, 0); }
    |   RETURN Expr             { $$ = $2; jump(ctx, JUMP_RETURN, $2); }
    ;

Assignment
    :   ID ASSIGN Expr          { $$ = assign(ctx, $1, $2, $3); }
    ;

Expr
    :   NUM
    |   ID                      { $$ = symbol_get($1); free($1); }
    |   ID '(' Args ')'         { $$ = context_idle(ctx) ? 0 : function_call($1, &$3); free($1); }
    |   ID '(' ')'              {
            ArgList none = { .count = 0 };
            $$ = context_idle(ctx) ? 0 : function_call($1, &none);
            free($1);
        }
    |   HOF Args ')'            { $$ = context_idle(ctx) ? 0 : higher_order_call(ctx, $1, &$2); free($1); }
    |   SUM                     { $$ = context_idle(ctx) ? 0 : sum_expression(ctx, $1); free($1); }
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
            if ($$.count < MAX_ARGS) $$.vals[$$.count] = $3;
            if ($$.count <= MAX_ARGS) $$.count++;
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

/* Traduce el mensaje de bison ("syntax error, unexpected X, expecting Y or Z")
   al español: "no se esperaba X; se esperaba Y o Z". */
static void translate_error(const char *msg, char *out, size_t cap)
{
    static const struct { const char *en, *es; } words[] = {
        { "syntax error, ", "" },          { "syntax error", "error de sintaxis" },
        { "unexpected ", "no se esperaba " }, { ", expecting ", "; se esperaba " },
        { " or ", " o " },                 { "'\\n'", "fin de línea" },
        { "end of file", "fin de la entrada" }, { "memory exhausted", "memoria agotada" },
    };
    size_t n = 0;
    while (*msg && n + 1 < cap) {
        size_t i, k = sizeof words / sizeof *words;
        for (i = 0; i < k; i++) {
            size_t len = strlen(words[i].en);
            if (strncmp(msg, words[i].en, len) == 0) {
                size_t m = strlen(words[i].es);
                if (n + m >= cap) m = cap - n - 1;
                memcpy(out + n, words[i].es, m);
                n += m;
                msg += len;
                break;
            }
        }
        if (i == k) out[n++] = *msg++;
    }
    out[n] = '\0';
}

void yyerror(ParserContext *ctx, const char *msg)
{
    if (lexer_cancelled()) return; /* Ctrl-C no es un error de sintaxis */
    char *line = last_error_line;
    size_t col;
    size_t len = lexer_error_line(line, sizeof last_error_line, &col);
    last_error_col = col;
    int on_screen = !ctx->is_sub_eval && line_editor_is_interactive();

    if (on_screen) print_caret(line, col, line_editor_prompt_width());
    char text[512];
    translate_error(msg, text, sizeof text);
    fprintf(stderr, "%s>> Error de sintaxis: %s%s\n", PROJO, text, NORMAL);
    if (!on_screen && len > 0) {
        fprintf(stderr, "   %s\n", line);
        print_caret(line, col, 3);
    }
}

/* Los resultados de una función o de un bucle no cuentan como ans. */
static void end_line(ParserContext *ctx)
{
    ctx->nlines++;
    /* En un cuerpo el salto sigue pendiente hasta que lo atienda quien lo evalúa. */
    if (ctx->is_sub_eval != EVAL_BODY) ctx->jump = JUMP_NONE;
    if (ctx->is_sub_eval) return;
    symbol_set_ans(ctx->last_result);
    function_budget_reset();
}

static void run_file(ParserContext *ctx, const char *path)
{
    load_file(path, ctx->is_sub_eval ? EVAL_QUIET : EVAL_SESSION);
    /* El último resultado del archivo pasa a ser el de la sesión. */
    if (!ctx->is_sub_eval) ctx->last_result = symbol_get("ans");
}

static void set_decimals(double n)
{
    if (!format_set_decimals(n))
        fprintf(stderr, "%sdecimales: se esperaba un entero de 0 a %d%s\n", PROJO, FORMAT_MAX_DECIMALS, NORMAL);
}

static void show_result(ParserContext *ctx, double value)
{
    if (ctx->is_sub_eval) ctx->last_result = value;
    else                  print_value(ctx, value);
}

/* print() muestra el valor siempre, también dentro de funciones y bucles. */
static void print_value(ParserContext *ctx, double value)
{
    char text[FORMAT_BUFFER];
    ctx->last_result = value;
    if (format_is_plain()) {
        printf("%s\n", format_number(text, sizeof text, value));
        return;
    }
    printf("%s\t>>\t%s%s%s\n", NAMARILLO, CAZUL, format_number(text, sizeof text, value), NORMAL);
}

/* break, continue o return: solo se apunta; ver ParserContext.jump. */
static void jump(ParserContext *ctx, int kind, double value)
{
    if (context_idle(ctx)) return;
    if (kind == JUMP_RETURN ? ctx->in_function : ctx->in_loop) {
        ctx->jump = kind;
        ctx->jump_value = value;
        return;
    }
    fprintf(stderr, "%s%s%s\n", PROJO,
            kind == JUMP_RETURN   ? "return solo se puede usar en el cuerpo de una función"
            : kind == JUMP_BREAK  ? "break solo se puede usar en el cuerpo de un for"
                                  : "continue solo se puede usar en el cuerpo de un for",
            NORMAL);
    context_fail(ctx);
}

/* op es '=' para la asignación simple o el operador de +=, -=, *=, /=. */
static double assign(ParserContext *ctx, char *name, int op, double value)
{
    if (op != '=') value = apply_operator(op, symbol_get(name), value);
    if (!context_idle(ctx) && !variable_set(name, value)) {
        value = symbol_get(name);
        ctx->errors++;
    }
    free(name);
    return value;
}

/* x++ / x-- devuelven el valor previo; ++x / --x el nuevo. */
static double increment(ParserContext *ctx, char *name, int delta, int postfix)
{
    double old = symbol_get(name), value = old + delta;
    if (!context_idle(ctx) && !variable_set(name, value)) {
        value = old;
        ctx->errors++;
    }
    free(name);
    return postfix ? old : value;
}
