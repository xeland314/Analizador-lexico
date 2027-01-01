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
 *   - La cabecera "f(a, b) = cuerpo" la reconoce el lexer completa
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
    #include <ctype.h>
    #include "core/symbols.h"
    #include "core/functions.h"
    #include "core/control.h"
    #include "math/calculus/calculus.h"
    #include "math/operators/operators.h" /* también define M_PI */
    #include "math/builtins/math_builtins.h"
    #include "math/base_conversion/base_conv.h"
    #include "ui/colors.h"
    #include "ui/report.h"
    #include "ui/format.h"
    #include "ui/help.h"

    int yylex(YYSTYPE *lval);
    void yyerror(ParserContext *ctx, const char *msg);
    int  lexer_cancelled(void);
    void lexer_clear_cancelled(void);

    static void   end_line(ParserContext *ctx);
    static void   show_result(ParserContext *ctx, Value value);
    static void   set_decimals(double n);
    static void   set_imaginary(char *name);
    static void   run_file(ParserContext *ctx, const char *path);
    static void   print_value(ParserContext *ctx, const Value *value);
    static void   convert(int base, const Value *value);
    static void   jump(ParserContext *ctx, int kind, Value value);
    static int    condition(ParserContext *ctx, const Value *value);
    static Value  real_if_idle(ParserContext *ctx, Value value);
    static Value  choose(int first, Value a, Value b);
    static Value  pair(ParserContext *ctx, Value a, Value b);
    static Value  variable(ParserContext *ctx, char *name);
    static Value  item(ParserContext *ctx, Value list, Value index);
    static Value  call(ParserContext *ctx, char *name, const ArgList *args);
    static Value  assign(ParserContext *ctx, char *name, int op, Value value);
    static Value  assign_item(ParserContext *ctx, char *name, Value index, int op, Value value);
    static Value  increment(ParserContext *ctx, char *name, int delta, int postfix);
    static Value  increment_item(ParserContext *ctx, char *name, Value index, int delta, int postfix);
    static double negate(double x);
    static double logical_not(double x);
    static double to_radians(double x);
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
    Value   value; /* quien lo reduce es su dueño: ver value.h */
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
%token IMAGINARY "imaginarios"
%token <id>   HELP_TOPIC "tema de ayuda"
%token <real> NUM       "número"
%token <real> IMAG      "número imaginario"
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

%type <value> Expr Items Assignment Statement Block StatementList IfExpr ElseBranch Command
%type <op>    IfHead
%type <args>  Args

%destructor { free($$); } <id>
%destructor { value_release($$); } <value>
%destructor { args_release(&$$); } <args>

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
/* "v [": el índice se lee con el nombre, para poder asignar v[i] = x. */
%precedence NAME
%precedence '['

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
    :   Assignment      { if (context_idle(ctx)) value_release($1); else context_set_result(ctx, $1); }
    |   Expr            { if (context_idle(ctx)) value_release($1); else show_result(ctx, $1); }
    |   Command         { value_release($1); }
    ;

/* Los comandos también pueden ir dentro de un bloque (y por tanto en el
   cuerpo de un for o de una función): por eso respetan ctx->skip. Valen 0,
   salvo print, que vale lo que imprime, y for, que vale lo que valió su
   cuerpo en la última vuelta que llegó al final. */
Command
    :   TABLE                   { $$ = value_number(0); if (!context_idle(ctx)) symbol_print_table(); }
    |   HELP                    { $$ = value_number(0); if (!context_idle(ctx)) show_help(); }
    |   HELP_TOPIC              { $$ = value_number(0); if (!context_idle(ctx)) show_help_topic($1); free($1); }
    |   DECIMALS ')'            { $$ = value_number(0); if (!context_idle(ctx)) format_reset_decimals(); }
    |   DECIMALS Expr ')'       { $$ = value_number(0); if (!context_idle(ctx)) set_decimals(value_is_complex(&$2) ? NAN : $2.number); value_release($2); }
    |   IMAGINARY ')'           { $$ = value_number(0); if (!context_idle(ctx)) symbol_set_imaginary(NULL); }
    |   IMAGINARY ID ')'        { $$ = value_number(0); if (context_idle(ctx)) free($2); else set_imaginary($2); }
    |   PRINTLINE '(' ')'       { $$ = value_number(0); if (!context_idle(ctx)) print_separator(); }
    |   PRINT '(' Expr ')'      { $$ = $3; if (!context_idle(ctx)) print_value(ctx, &$3); }
    |   CONV '(' Expr ')'       { $$ = value_number(0); if (!context_idle(ctx)) convert($1, &$3); value_release($3); }
    |   FUNCDEF                 { $$ = value_number(0); if (!context_idle(ctx)) function_define_from_text($1); free($1); }
    |   FOR                     { $$ = context_idle(ctx) ? value_number(0) : loop_run(ctx, $1); free($1); }
    |   LOAD                    { $$ = value_number(0); if (!context_idle(ctx)) run_file(ctx, $1); free($1); }
    |   PLOT Args ')'           { $$ = value_number(0); if (!context_idle(ctx)) plot_function(ctx, $1, &$2); free($1); args_release(&$2); }
    |   BREAK                   { $$ = value_number(0); jump(ctx, JUMP_BREAK, $$); }
    |   CONTINUE                { $$ = value_number(0); jump(ctx, JUMP_CONTINUE, $$); }
    |   RETURN                  { $$ = value_number(0); jump(ctx, JUMP_RETURN, $$); }
    |   RETURN Expr             { $$ = value_number(0); jump(ctx, JUMP_RETURN, $2); }
    ;

Assignment
    :   ID ASSIGN Expr                  { $$ = assign(ctx, $1, $2, $3); }
    |   ID '[' Expr ']' ASSIGN Expr     { $$ = assign_item(ctx, $1, $3, $5, $6); }
    ;

/* Sin ejecutar (context_idle) no se crea ninguna lista: todo lo que se calcula
   son números reales, y así las operaciones no pueden dar errores de tipos. */
Expr
    :   NUM                     { $$ = value_number($1); }
    |   IMAG                    { $$ = real_if_idle(ctx, value_complex(0, $1)); }
    |   ID %prec NAME           { $$ = variable(ctx, $1); }
    |   ID '[' Expr ']'         { $$ = item(ctx, variable(ctx, $1), $3); }
    |   Expr '[' Expr ']'       { $$ = item(ctx, $1, $3); }
    |   ID '(' Args ')'         { $$ = call(ctx, $1, &$3); args_release(&$3); }
    |   ID '(' ')'              { ArgList none = { .count = 0 }; $$ = call(ctx, $1, &none); }
    |   HOF Args ')'            {
            $$ = value_number(context_idle(ctx) ? 0 : higher_order_call(ctx, $1, &$2));
            free($1);
            args_release(&$2);
        }
    |   SUM                     { $$ = value_number(context_idle(ctx) ? 0 : sum_expression(ctx, $1)); free($1); }
    |   ID INCDEC               { $$ = increment(ctx, $1, $2, 1); }
    |   INCDEC ID %prec NAME    { $$ = increment(ctx, $2, $1, 0); }
    |   ID '[' Expr ']' INCDEC  { $$ = increment_item(ctx, $1, $3, $5, 1); }
    |   INCDEC ID '[' Expr ']'  { $$ = increment_item(ctx, $2, $4, $1, 0); }
    |   '(' Expr ')'            { $$ = $2; }
    |   '[' Expr ']'            { $$ = $2; } /* agrupa; también es la lista de un elemento */
    |   '[' Items ']'           { $$ = $2; }
    |   '[' ']'                 { $$ = context_idle(ctx) ? value_number(0) : value_new_list(0); }
    |   '|' Expr '|'            { $$ = value_abs($2); }
    |   Block
    |   IfExpr
    |   ADDOP Expr %prec UNARY  { $$ = $1 == '-' ? value_map_linear($2, negate) : $2; }
    |   '!' Expr %prec UNARY    { $$ = value_map($2, logical_not); }
    |   Expr '!'                { $$ = value_map($1, factorial); }
    |   Expr DEGREES            { $$ = value_map_linear($1, to_radians); }
    |   Expr OROP  Expr         { $$ = value_operate($2, $1, $3); }
    |   Expr XOR   Expr         { $$ = value_operate($2, $1, $3); }
    |   Expr AND   Expr         { $$ = value_operate($2, $1, $3); }
    |   Expr EQOP  Expr         { $$ = value_operate($2, $1, $3); }
    |   Expr RELOP Expr         { $$ = value_operate($2, $1, $3); }
    |   Expr ADDOP Expr         { $$ = value_operate($2, $1, $3); }
    |   Expr MULOP Expr         { $$ = value_operate($2, $1, $3); }
    |   Expr POWOP Expr         { $$ = real_if_idle(ctx, value_operate($2, $1, $3)); }
    |   Expr '?' <op>{ $$ = condition(ctx, &$1); ctx->skip += !$$; }[yes]
        Expr ':'                { ctx->skip += $yes - !$yes; }
        Expr                    { ctx->skip -= $yes; value_release($1); $$ = choose($yes, $4, $7); }
    ;

/* Dos o más elementos. */
Items
    :   Expr ',' Expr           { $$ = pair(ctx, $1, $3); }
    |   Items ',' Expr          { $$ = value_append($1, $3); }
    ;

/* if (c) {..} [else {..} | else if (d) {..} ...]: la rama else se analiza
   con ctx->skip si la condición fue cierta; un "else if" encadenado abre su
   propio IfHead dentro de ella. */
IfExpr
    :   IfHead Block            { ctx->skip -= !$1; $$ = choose($1, $2, value_number(0)); }
    |   IfHead Block ELSE       { ctx->skip += $1 - !$1; }
        ElseBranch              { ctx->skip -= $1; $$ = choose($1, $2, $5); }
    ;

ElseBranch
    :   Block
    |   IfExpr
    ;

/* Evalúa la condición (0 o 1) y, si es falsa, desactiva los efectos del bloque "then". */
IfHead
    :   IF '(' Expr ')'         { $$ = condition(ctx, &$3); ctx->skip += !$$; value_release($3); }
    ;

Args
    :   Expr                    { $$.vals[0] = $1; $$.count = 1; }
    |   Args ',' Expr           {
            $$ = $1;
            if ($$.count < MAX_ARGS) $$.vals[$$.count] = $3;
            else                     value_release($3);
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
    |   StatementList Separator Statement   { $$ = $3; value_release($1); }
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
int line_editor_mark_error(const char *line, size_t col, char *out, size_t cap);

static void print_caret(int col)
{
    fprintf(stderr, "%*s%s^%s\n", col, "", NROJO, NORMAL);
}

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

/* ¿Hay en line[col] un "=" tras una llamada, como en f(3) = 2? */
static int assigns_call(const char *line, size_t col)
{
    if (line[col] != '=' || line[col + 1 + strspn(line + col + 1, " \t\r")] == '\0') return 0;
    while (col > 0 && isspace((unsigned char)line[col - 1])) col--;
    if (col == 0 || line[col - 1] != ')') return 0;
    int depth = 0;
    do {
        col--;
        depth += (line[col] == ')') - (line[col] == '(');
    } while (col > 0 && depth > 0);
    while (col > 0 && isspace((unsigned char)line[col - 1])) col--;
    return depth == 0 && col > 0 && (isalnum((unsigned char)line[col - 1]) || line[col - 1] == '_');
}

void yyerror(ParserContext *ctx, const char *msg)
{
    if (lexer_cancelled()) return; /* Ctrl-C no es un error de sintaxis */
    char *line = last_error_line;
    size_t col;
    size_t len = lexer_error_line(line, sizeof last_error_line, &col);
    last_error_col = col;

    /* Si la línea está en pantalla justo encima, basta un ^ bajo el error. Si
       no (un archivo, una función, o varias filas), se repite después. El
       editor de línea conoce el ancho de la terminal y de cada carácter. */
    char shown[sizeof last_error_line + 8];
    int caret = line_editor_mark_error(line, col, shown, sizeof shown);
    int on_screen = shown[0] == '\0' && len > 0;

    if (on_screen) print_caret(caret);
    char text[512];
    translate_error(msg, text, sizeof text);
    report_error(">> Error de sintaxis: %s", text);
    if (!on_screen && len > 0) {
        fprintf(stderr, "   %s\n", shown);
        print_caret(caret);
    }
    if (assigns_call(line, col))
        fprintf(stderr, "Para definir una función, entre paréntesis solo van nombres: f(x) = x^2\n");
}

/* Los resultados de una función o de un bucle no cuentan como ans. */
static void end_line(ParserContext *ctx)
{
    ctx->nlines++;
    /* En un cuerpo el salto sigue pendiente hasta que lo atienda quien lo evalúa. */
    if (ctx->is_sub_eval != EVAL_BODY) ctx->jump = JUMP_NONE;
    if (ctx->is_sub_eval) return;
    symbol_set_ans(&ctx->last_result);
    function_budget_reset();
}

static void run_file(ParserContext *ctx, const char *path)
{
    load_file(path, ctx->is_sub_eval ? EVAL_QUIET : EVAL_SESSION);
    /* El último resultado del archivo pasa a ser el de la sesión. */
    if (ctx->is_sub_eval) return;
    Value ans;
    symbol_get("ans", &ans);
    context_set_result(ctx, ans);
}

static void set_decimals(double n)
{
    if (!format_set_decimals(n))
        report_error("decimales: se esperaba un entero de 0 a %d", FORMAT_MAX_DECIMALS);
}

static void set_imaginary(char *name)
{
    if (!symbol_set_imaginary(name)) report_error("imaginarios: %s no puede ser la unidad imaginaria", name);
    free(name);
}

static void show_result(ParserContext *ctx, Value value)
{
    if (!ctx->is_sub_eval) print_value(ctx, &value);
    context_set_result(ctx, value);
}

/* print() muestra el valor siempre, también dentro de funciones y bucles. */
static void print_value(ParserContext *ctx, const Value *value)
{
    context_set_result(ctx, value_copy(value));
    if (!format_is_plain()) printf("%s\t>>\t%s", NAMARILLO, CAZUL);
    value_print(value);
    printf("%s\n", format_is_plain() ? "" : NORMAL);
}

static void convert(int base, const Value *value)
{
    if (value_is_complex(value)) {
        report_error("las conversiones de base no admiten números complejos");
        return;
    }
    for (size_t i = 0; i < value_count(value); i++) print_conversion(base, value_items(value)[i]);
}

/* break, continue o return: solo se apunta; ver ParserContext.jump. */
static void jump(ParserContext *ctx, int kind, Value value)
{
    if (!context_idle(ctx)) {
        if (kind == JUMP_RETURN ? ctx->in_function : ctx->in_loop) {
            ctx->jump = kind;
            ctx->jump_value = value;
            return;
        }
        report_error("%s",
                kind == JUMP_RETURN   ? "return solo se puede usar en el cuerpo de una función"
                : kind == JUMP_BREAK  ? "break solo se puede usar en el cuerpo de un for"
                                      : "continue solo se puede usar en el cuerpo de un for");
        context_fail(ctx);
    }
    value_release(value);
}

static int condition(ParserContext *ctx, const Value *value)
{
    return context_idle(ctx) ? 0 : value_truth(value_copy(value));
}

/* Ver la nota de Expr. */
static Value real_if_idle(ParserContext *ctx, Value value)
{
    if (!context_idle(ctx) || !value_is_complex(&value)) return value;
    return value_number(0);
}

static Value choose(int first, Value a, Value b)
{
    value_release(first ? b : a);
    return first ? a : b;
}

static Value pair(ParserContext *ctx, Value a, Value b)
{
    Value list = value_pair(a, b);
    if (!context_idle(ctx)) return list;
    value_release(list);
    return value_number(0);
}

static Value variable(ParserContext *ctx, char *name)
{
    Value value = value_number(0);
    if (!context_idle(ctx)) symbol_get(name, &value);
    free(name);
    return value;
}

static Value item(ParserContext *ctx, Value list, Value index)
{
    if (!context_idle(ctx)) return value_index(list, index);
    value_release(list);
    value_release(index);
    return value_number(0);
}

static Value call(ParserContext *ctx, char *name, const ArgList *args)
{
    Value result = context_idle(ctx) ? value_number(0) : function_call(name, args);
    free(name);
    return result;
}

/* op es '=' para la asignación simple o el operador de +=, -=, *=, /=. */
static Value assign(ParserContext *ctx, char *name, int op, Value value)
{
    if (!context_idle(ctx)) {
        if (op != '=') {
            Value old;
            symbol_get(name, &old);
            value = value_operate(op, old, value);
        }
        if (!variable_set(name, &value)) {
            value_release(value);
            symbol_get(name, &value);
            ctx->errors++;
        }
    }
    free(name);
    return value;
}

/* Cambia name[index] (ver value_set_item); *old y *now son NAN si no se pudo. */
static void change_item(ParserContext *ctx, char *name, Value index, int op, Value value, double *old, double *now)
{
    *old = *now = NAN;
    if (context_idle(ctx)) {
        value_release(index);
        value_release(value);
    } else {
        ctx->errors += !variable_set_item(name, index, op, value, old, now);
    }
    free(name);
}

static Value assign_item(ParserContext *ctx, char *name, Value index, int op, Value value)
{
    double old, now;
    change_item(ctx, name, index, op, value, &old, &now);
    return value_number(now);
}

static Value increment_item(ParserContext *ctx, char *name, Value index, int delta, int postfix)
{
    double old, now;
    change_item(ctx, name, index, '+', value_number(delta), &old, &now);
    return value_number(postfix ? old : now);
}

/* x++ / x-- devuelven el valor previo; ++x / --x el nuevo. */
static Value increment(ParserContext *ctx, char *name, int delta, int postfix)
{
    Value old = value_number(0), now = old;
    if (!context_idle(ctx)) {
        symbol_get(name, &old);
        now = value_operate('+', value_copy(&old), value_number(delta));
        if (!variable_set(name, &now)) {
            value_release(now);
            now = value_copy(&old);
            ctx->errors++;
        }
    }
    free(name);
    return choose(postfix, old, now);
}

static double negate(double x)      { return -x; }
static double logical_not(double x) { return !to_int(x); }
static double to_radians(double x)  { return x * M_PI / 180.0; }
