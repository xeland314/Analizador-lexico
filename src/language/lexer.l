%{
/*
 * Analizador léxico de la calculadora.
 *
 * Los operadores que comparten nivel de precedencia salen como un mismo
 * token con el operador concreto en lval->op (ver grammar.y).
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "grammar.tab.h"
#include "math/operators/operators.h"
#include "math/base_conversion/base_conv.h"
#include "math/romans/romans.h"

#define YY_DECL int yylex(YYSTYPE *lval)

/* La entrada pasa por el editor de línea (flechas, historial...) cuando
   stdin es una terminal; si no, se lee tal cual. Ver src/ui/line_editor.zig. */
size_t line_editor_read(char *buf, size_t max);
#define YY_INPUT(buf, result, max_size) ((result) = line_editor_read((buf), (max_size)))

#define OP(token, code)  do { lval->op = (code); return TK_##token; } while (0)
#define CONV_TO(b)       do { lval->base = (b); return TK_CONV; } while (0)

/*
 * Captura de un for completo: "for (cabecera) { cuerpo }". El cuerpo se
 * ejecuta varias veces, así que no se puede evaluar al reducir: se guarda el
 * texto y src/core/control.c lo vuelve a analizar en cada vuelta. Se cuenta
 * la profundidad de paréntesis (cabecera) y de llaves (cuerpo), de modo que
 * el cuerpo puede ocupar varias líneas en modo interactivo.
 */
static struct {
    char  *text;
    size_t len, cap;
    int    parens, braces;
    enum { LOOP_HEADER, LOOP_BEFORE_BODY, LOOP_BODY } stage;
} loop;

static void loop_append(const char *s, size_t n)
{
    if (!loop.text) return; /* sin memoria: se sigue consumiendo el for */
    if (loop.len + n + 1 > loop.cap) {
        size_t cap = (loop.len + n + 1) * 2;
        char *grown = realloc(loop.text, cap);
        if (!grown) {
            free(loop.text);
            loop.text = NULL;
            return;
        }
        loop.text = grown;
        loop.cap = cap;
    }
    memcpy(loop.text + loop.len, s, n);
    loop.len += n;
    loop.text[loop.len] = '\0';
}

static void loop_begin(const char *s, size_t n)
{
    loop.cap = 128;
    loop.len = 0;
    loop.text = malloc(loop.cap);
    if (loop.text) loop.text[0] = '\0';
    loop.parens = 1;
    loop.braces = 0;
    loop.stage = LOOP_HEADER;
    loop_append(s, n);
}

static void loop_discard(void)
{
    free(loop.text);
    loop.text = NULL;
}

/* "help   tema" -> "tema" */
static char *help_topic(const char *text)
{
    text += strcspn(text, " \t");
    return strdup(text + strspn(text, " \t"));
}

/* "cargar ( \"ruta\" )" -> "ruta" */
static char *quoted_path(const char *text)
{
    const char *start = strchr(text, '"') + 1;
    const char *end = strchr(start, '"');
    char *path = malloc((size_t)(end - start) + 1);
    if (path) {
        memcpy(path, start, (size_t)(end - start));
        path[end - start] = '\0';
    }
    return path;
}
%}

%option noyywrap nounput noinput
%x CAPTURA_FOR

ALFA        [a-zA-Z]
DIGITO      [0-9]
WS          [ \t]*
ID          {ALFA}[a-zA-Z0-9_]*

/* Números decimales: 12, 1.5, 3e-2 */
ENTERO      {DIGITO}+
FRACCION    {ENTERO}\.{DIGITO}+
DECIMAL     ({ENTERO}|{FRACCION})([eE][-+]?{ENTERO})?

/* Literales en otra base: prefijo + dígitos entre comillas, p. ej. b"101.1".
   Los dígitos se validan contra la base en parse_based_literal(). */
PREFIJO     [bBtTcCqQpPxXsSoOnNhH]
DIGITOS     [0-9a-fA-F]+
BASADO      {PREFIJO}\"{DIGITOS}(\.{DIGITOS})?\"

/* Números romanos (con la extensión N..Y para millares y millones) */
romCienMillones ([yY]{0,3})
romMillonDecena ([uU][yY]|[uU][wW]|[wW]?[uU]{0,3})
romMillones     ([sS][uU]|[sS][tT]|[tT]?[sS]{0,3})
romMilCentenas  ([qQ][sS]|[qQ][rR]|[rR]?[qQ]{0,3})
romMilDecenas   ([oO][qQ]|[oO][pP]|[pP]?[oO]{0,3})
romMillares     ([mM][oO]|[mM][nN]|[nN]?[mM]{0,3})
romCentenas     ([cC][mM]|[cC][dD]|[dD]?[cC]{0,3})
romDecenas      ([xX][cC]|[xX][lL]|[lL]?[xX]{0,3})
romUnidades     ([iI][xX]|[iI][vV]|[vV]?[iI]{0,3})
ROMANO          [rR]\"{romCienMillones}{romMillonDecena}{romMillones}{romMilCentenas}{romMilDecenas}{romMillares}{romCentenas}{romDecenas}{romUnidades}\"

/* Definición de función completa: f(a, b) => cuerpo */
FUNCDEF     {ID}{WS}"("{WS}{ID}({WS}","{WS}{ID})*{WS}")"{WS}("=>"|"->")[^\n]*

/* Funciones de orden superior: el primer argumento es el NOMBRE de una función */
HOF         (?i:deriv|integral|sum){WS}"("{WS}{ID}{WS}","
PLOT        (?i:plot){WS}"("{WS}{ID}{WS}","

/* help tema: admite también palabras reservadas y operadores (help for, help +) */
AYUDA       (?i:help|info)
TEMA        {AYUDA}[ \t]+[^ \t\r\n;}#]+

/* Solo es un comando seguido de '(': "decimales" sigue valiendo como variable */
DECIMALES   (?i:decimales){WS}"("

/* cargar("archivo") */
LOAD        (?i:cargar){WS}"("{WS}\"[^\"\n]*\"{WS}")"

%%

"#"[^#\n]*"#"                       { /* comentario */ }
[ \t\r]+                            { /* espacios */ }
\n                                  { return '\n'; }

    /* --- Palabras reservadas --- */
[Ee][Xx][Ii][Tt]|[Cc][Ll][Oo][Ss][Ee]|[Ee][Nn][Dd]     { return TK_EXIT; }
{AYUDA}                             { return TK_HELP; }
{TEMA}                              { lval->id = help_topic(yytext); return lval->id ? TK_HELP_TOPIC : TK_ERROR; }
{DECIMALES}                         { return TK_DECIMALS; }
"tabla_de_valores"|"registro_de_valores"   { return TK_TABLE; }
[Pp][Rr][Ii][Nn][Tt]                { return TK_PRINT; }
[Pp][Rr][Ii][Nn][Tt][Ll][Ii][Nn][Ee]       { return TK_PRINTLINE; }
[Ii][Ff]                            { return TK_IF; }
[Ee][Ll][Ss][Ee]                    { return TK_ELSE; }
[Ff][Oo][Rr]{WS}"("                 { loop_begin(yytext, yyleng); BEGIN(CAPTURA_FOR); }
{LOAD}                              { lval->id = quoted_path(yytext); return lval->id ? TK_LOAD : TK_ERROR; }
{HOF}                               { lval->id = strdup(yytext); return TK_HOF; }
{PLOT}                              { lval->id = strdup(yytext); return TK_PLOT; }
[Pp][Ii]                            { lval->real = M_PI; return TK_NUM; }
[Ee][Uu][Ll][Ee][Rr]                { lval->real = M_E;  return TK_NUM; }
"º"|"°"|[Dd][Ee][Gg]                { return TK_DEGREES; }

    /* --- Conversiones: una sola regla gramatical, la base va en el token --- */
"convertir"|"convert"|"cambio_de_base"  { CONV_TO(BASE_ALL); }
[Bb][Ii][Nn]                        { CONV_TO(2); }
[Tt][Rr][Nn]                        { CONV_TO(3); }
[Cc][Tt][Nn]                        { CONV_TO(4); }
[Pp][Tt][Ll]|[Qq][Uu][Ii][Nn]?      { CONV_TO(5); }
[Ss][Nn][Rr]                        { CONV_TO(6); }
[Hh][Pp][Tt]|[Hh][Ee][Pp]           { CONV_TO(7); }
[Oo][Cc][Tt]                        { CONV_TO(8); }
[Nn][Nn][RrLl]                      { CONV_TO(9); }
[Dd][Ee][Cc]                        { CONV_TO(10); }
[Hh][Xx][LlDd]|[Hh][Ee][Xx]         { CONV_TO(16); }
[Rr][Oo][Mm]                        { CONV_TO(BASE_ROMAN); }

    /* --- Operadores agrupados por nivel de precedencia --- */
"="|"+="|"-="|"*="|"/="             { OP(ASSIGN, yytext[0]); }
"++"                                { OP(INCDEC, +1); }
"--"                                { OP(INCDEC, -1); }
"+"|"-"                             { OP(ADDOP, yytext[0]); }
"*"|"/"|"%"                         { OP(MULOP, yytext[0]); }
"^"                                 { OP(POWOP, '^'); }
"=="                                { OP(EQOP, OP_EQ); }
"!="                                { OP(EQOP, OP_NE); }
"<"                                 { OP(RELOP, OP_LT); }
"<="                                { OP(RELOP, OP_LE); }
">"                                 { OP(RELOP, OP_GT); }
">="                                { OP(RELOP, OP_GE); }
"&&"                                { OP(AND, OP_AND); }
"||"                                { OP(OROP, OP_OR); }
[Nn][Oo][Rr]                        { OP(OROP, OP_NOR); }
[Xx][Oo][Rr]                        { OP(XOR, OP_XOR); }
[()\[\]{}|!,?:;]                    { return yytext[0]; }

    /* --- Números --- */
{DECIMAL}                           { lval->real = strtod(yytext, NULL); return TK_NUM; }
{ROMANO}                            {
        /* Se acumula en 64 bits y solo se pasa a double si es exacto (< 2^53). */
        uint64_t n = roman_to_u64(yytext + 2);
        if (n <= ROMAN_MAX_SAFE) { lval->real = (double)n; return TK_NUM; }
        printf("Romano fuera de rango (máximo 2^53 - 1): %s\n", yytext);
        return TK_ERROR;
    }
{BASADO}                            {
        if (parse_based_literal(yytext, &lval->real)) return TK_NUM;
        printf("Dígito fuera de la base: %s\n", yytext);
        return TK_ERROR;
    }

    /* --- Identificadores y funciones --- */
{FUNCDEF}                           { lval->id = strdup(yytext); return TK_FUNCDEF; }
{ID}                                { lval->id = strdup(yytext); return TK_ID; }

    /* --- Errores --- */
{DIGITO}+{ALFA}+{DIGITO}*|"_"|"."   { printf("Secuencia no válida: %s\n", yytext); return TK_ERROR; }
.                                   { printf("Carácter no reconocido: %s\n", yytext); return TK_ERROR; }

    /* --- Captura de un for (ver loop_begin) --- */
<CAPTURA_FOR>{
"#"[^#\n]*"#"                       { loop_append(yytext, yyleng); }
[ \t\r\n]+                          { loop_append(yytext, yyleng); }
"{"                                 {
        if (loop.stage == LOOP_BEFORE_BODY) loop.stage = LOOP_BODY;
        if (loop.stage == LOOP_BODY) loop.braces++;
        loop_append(yytext, yyleng);
    }
"}"                                 {
        loop_append(yytext, yyleng);
        if (loop.stage == LOOP_BODY && --loop.braces == 0) {
            BEGIN(INITIAL);
            if (!loop.text) return TK_ERROR;
            lval->id = loop.text;
            loop.text = NULL;
            return TK_FOR;
        }
    }
[^{}]                               {
        if (loop.stage == LOOP_BEFORE_BODY) {
            /* Tras la cabecera solo puede venir el cuerpo entre llaves. */
            printf("Se esperaba '{' tras la cabecera del for\n");
            loop_discard();
            yyless(0);
            BEGIN(INITIAL);
            return TK_ERROR;
        }
        if (loop.stage == LOOP_HEADER) {
            if (yytext[0] == '(') loop.parens++;
            if (yytext[0] == ')' && --loop.parens == 0) loop.stage = LOOP_BEFORE_BODY;
        }
        loop_append(yytext, yyleng);
    }
<<EOF>>                             {
        printf("for sin cerrar: falta '}' o ')'\n");
        loop_discard();
        BEGIN(INITIAL);
        return TK_ERROR;
    }
}

%%

YY_BUFFER_STATE lexer_current_buffer(void)
{
    return YY_CURRENT_BUFFER;
}

/*
 * Para los mensajes de error: copia en `out` la línea que contiene el último
 * token leído (el que provocó el error) y deja en *col su desplazamiento en
 * bytes dentro de esa línea. Lee directamente del buffer de flex, así que
 * también funciona dentro de los cuerpos de funciones (yy_scan_string).
 */
size_t lexer_error_line(char *out, size_t cap, size_t *col)
{
    size_t n = 0;
    *col = 0;
    if (cap == 0) return 0;
    out[0] = '\0';
    if (!YY_CURRENT_BUFFER || !yytext) return 0;

    const char *base = YY_CURRENT_BUFFER->yy_ch_buf;
    const char *start = yytext;
    while (start > base && start[-1] != '\n') start--;
    *col = (size_t)(yytext - start);

    /* Lo que hay antes del token y el propio token (yytext acaba en NUL). */
    for (const char *p = start; *p && *p != '\n' && n + 1 < cap; p++) out[n++] = *p;
    /* Resto de la línea: flex guarda en yy_hold_char el carácter que tapó
       con el NUL de yytext; lo que sigue está a partir de yy_c_buf_p + 1. */
    if (yytext[0] != '\n' && yy_c_buf_p && yy_hold_char != '\n' && yy_hold_char != '\0') {
        if (n + 1 < cap) out[n++] = yy_hold_char;
        for (const char *p = yy_c_buf_p + 1; *p && *p != '\n' && n + 1 < cap; p++) out[n++] = *p;
    }
    out[n] = '\0';
    return n;
}
