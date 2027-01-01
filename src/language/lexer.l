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
#include <strings.h>
#include <ctype.h>
#include "grammar.tab.h"
#include "core/functions.h"
#include "core/symbols.h"
#include "core/text.h"
#include "math/operators/operators.h"
#include "math/base_conversion/base_conv.h"
#include "math/romans/romans.h"

#define YY_DECL int yylex(YYSTYPE *lval)

/* La entrada pasa por el editor de línea (flechas, historial...) cuando
   stdin es una terminal; si no, se lee tal cual. Ver src/ui/line_editor.zig. */
size_t line_editor_read(char *buf, size_t max);
#define YY_INPUT(buf, result, max_size) ((result) = line_editor_read((buf), (max_size)))

/* 1 si lo último que entregó el editor es un Ctrl-C (y lo da por atendido). */
int line_editor_take_cancel(void);

#define OP(token, code)  do { lval->op = (code); return TK_##token; } while (0)
#define CONV_TO(b)       do { lval->base = (b); return TK_CONV; } while (0)

/*
 * Captura de textos que pueden ocupar varias líneas: un for completo o una
 * definición de función cuyas llaves siguen abiertas al acabar la línea.
 *
 * for: "for (cabecera) { cuerpo }". El cuerpo se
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
} capture;

static void capture_append(const char *s, size_t n)
{
    if (!capture.text) return; /* sin memoria: se sigue consumiendo el for */
    if (capture.len + n + 1 > capture.cap) {
        size_t cap = (capture.len + n + 1) * 2;
        char *grown = realloc(capture.text, cap);
        if (!grown) {
            free(capture.text);
            capture.text = NULL;
            return;
        }
        capture.text = grown;
        capture.cap = cap;
    }
    memcpy(capture.text + capture.len, s, n);
    capture.len += n;
    capture.text[capture.len] = '\0';
}

static void capture_begin(const char *s, size_t n)
{
    capture.cap = 128;
    capture.len = 0;
    capture.text = malloc(capture.cap);
    if (capture.text) capture.text[0] = '\0';
    capture.parens = 1; /* el '(' de "for (" */
    capture.braces = 0;
    capture.stage = LOOP_HEADER;
    capture_append(s, n);
}

/* Cede el texto capturado a quien llama (NULL si faltó memoria). */
static char *capture_take(void)
{
    char *text = capture.text;
    capture.text = NULL;
    return text;
}

static void capture_discard(void)
{
    free(capture.text);
    capture.text = NULL;
}

/* Tras el EOF a media captura se entrega un '\n': el error acaba ahí y no se
   lleva la línea siguiente (en la terminal se puede seguir tras Ctrl-D). */
static int pending_newline = 0;

/* El último token entregado es CANCEL: yyerror no debe decir nada. */
static int cancelled = 0;

/*
 * Primer argumento de deriv, integral, plot y sum: el nombre de una función o
 * una expresión, que se evalúa muchas veces y por eso se entrega como texto.
 * Se acumula en yytext con yymore() hasta saber qué es, y entonces yyless()
 * devuelve a la entrada lo que deba analizarse como siempre.
 */
static struct {
    int name_len; /* longitud de "deriv" */
    int depth;    /* paréntesis, corchetes y llaves abiertos */
    int braces;   /* solo llaves: con alguna abierta, se sigue en otra línea */
    int commas;   /* en el primer nivel */
    int head_len; /* hasta la primera coma, incluida */
} argument;

/* Decide el token de `text`, del que se conservan *keep bytes. `closed`: llega
   hasta el ')' que cierra la llamada. */
static int argument_token(const char *text, int len, int closed, int *keep)
{
    const char *begin = strchr(text, '(') + 1;
    const char *end = argument.commas ? text + argument.head_len - 1 : begin;
    char name[16];
    memcpy(name, text, (size_t)argument.name_len);
    name[argument.name_len] = '\0';

    /* "sum(2)" puede ser un producto, y "sum(2, 3)" una función del usuario. */
    if (text_is_blank(begin, end)
        || (!text_is_name(begin, end) && function_get(name))) {
        *keep = argument.name_len;
        return TK_ID;
    }
    if (closed && argument.commas >= 3) {
        *keep = len;
        return TK_SUM;
    }
    *keep = argument.head_len;
    return strcasecmp(name, "plot") == 0 ? TK_PLOT : TK_HOF;
}

#define END_ARGUMENT(closed) do {                                       \
        int keep, token = argument_token(yytext, yyleng, closed, &keep); \
        yyless(keep);                                                   \
        BEGIN(INITIAL);                                                 \
        lval->id = strdup(yytext);                                      \
        return lval->id ? token : TK_ERROR;                             \
    } while (0)

/* "help   tema" -> "tema" */
static char *help_topic(const char *text)
{
    text += strcspn(text, " \t");
    return strdup(text + strspn(text, " \t"));
}

/* Bytes de `text` que ocupa el DECIMAL con el que empieza. */
static int decimal_length(const char *text)
{
    static const char DIGITS[] = "0123456789";
    size_t n = strspn(text, DIGITS);
    if (text[n] == '.') n += 1 + strspn(text + n + 1, DIGITS);
    if (text[n] == 'e' || text[n] == 'E') {
        size_t sign = text[n + 1] == '+' || text[n + 1] == '-';
        size_t digits = strspn(text + n + 1 + sign, DIGITS);
        if (digits) n += 1 + sign + digits;
    }
    return (int)n;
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
%x CAPTURA_FOR CAPTURA_FUNCION CAPTURA_ARGUMENTO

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

/* El cero, tal como lo escribe rom(0). No choca con ROMANO: la A no es un símbolo */
NULLA           [rR]\"(?i:nulla)\"

/* Definición de función: f(a, b) = cuerpo, o con => o ->. Con "=" tiene que
   seguir algo que no sea otro "=": f(x) == 2 es una comparación. Si al final de la línea quedan
   llaves abiertas, el cuerpo sigue hasta cerrarlas (CAPTURA_FUNCION). */
CABECERA    {WS}"("{WS}{ID}({WS}","{WS}{ID})*{WS}")"{WS}
CUERPO      ("=>"|"->"|"="[^=\n])[^\n]*
FUNCDEF     {ID}{CABECERA}{CUERPO}

/* Palabras que no pueden ser el nombre de una función: nunca se la podría llamar */
RESERVADA   (?i:exit|close|end|help|info|print|printline|if|else|for|break|continue|return|pi|euler|deg|nor|xor|bin|trn|ctn|ptl|quin?|snr|hpt|hep|oct|nn[rl]|dec|hx[ld]|hex|rom)|convertir|convert|cambio_de_base

/* Funciones de orden superior: el primer argumento no se evalúa (ver argument) */
HOF         (?i:deriv|integral|sum|plot){WS}"("

/* help tema: admite también palabras reservadas y operadores (help for, help +) */
AYUDA       (?i:help|info)
TEMA        {AYUDA}[ \t]+[^ \t\r\n;}#]+

/* Solo es un comando seguido de '(': "decimales" sigue valiendo como variable */
DECIMALES   (?i:decimales){WS}"("

IMAGINARIOS (?i:imaginarios){WS}"("

/* cargar("archivo") */
LOAD        (?i:cargar){WS}"("{WS}\"[^\"\n]*\"{WS}")"

%%

    if (pending_newline) { pending_newline = 0; return '\n'; }

    /* Ctrl-C: el editor lo entrega como un byte 0x03 en su propia línea. Abandona
       lo que haya a medias: un for, una función o un bloque de varias líneas. */
<*>\x03\n                           {
        if (line_editor_take_cancel()) {
            capture_discard();
            BEGIN(INITIAL);
            cancelled = 1;
            return TK_CANCEL;
        }
        yyless(yyleng - 1); /* un 0x03 suelto en un archivo es un carácter más */
        if (YY_START == INITIAL) {
            printf("Carácter no reconocido: %s\n", yytext);
            return TK_ERROR;
        }
        if (YY_START == CAPTURA_ARGUMENTO) yymore();
        else capture_append(yytext, yyleng);
    }

"#"[^#\n]*"#"                       { /* comentario */ }
[ \t\r]+                            { /* espacios */ }
\n                                  { return '\n'; }

    /* --- Palabras reservadas --- */
[Ee][Xx][Ii][Tt]|[Cc][Ll][Oo][Ss][Ee]|[Ee][Nn][Dd]     { return TK_EXIT; }
{AYUDA}                             { return TK_HELP; }
{TEMA}                              { lval->id = help_topic(yytext); return lval->id ? TK_HELP_TOPIC : TK_ERROR; }
{DECIMALES}                         { return TK_DECIMALS; }
{IMAGINARIOS}                       { return TK_IMAGINARY; }
"tabla_de_valores"|"registro_de_valores"   { return TK_TABLE; }
[Pp][Rr][Ii][Nn][Tt]                { return TK_PRINT; }
[Pp][Rr][Ii][Nn][Tt][Ll][Ii][Nn][Ee]       { return TK_PRINTLINE; }
[Ii][Ff]                            { return TK_IF; }
[Ee][Ll][Ss][Ee]                    { return TK_ELSE; }
[Bb][Rr][Ee][Aa][Kk]                { return TK_BREAK; }
[Cc][Oo][Nn][Tt][Ii][Nn][Uu][Ee]    { return TK_CONTINUE; }
[Rr][Ee][Tt][Uu][Rr][Nn]            { return TK_RETURN; }
[Ff][Oo][Rr]{WS}"("                 { capture_begin(yytext, yyleng); BEGIN(CAPTURA_FOR); }
{LOAD}                              { lval->id = quoted_path(yytext); return lval->id ? TK_LOAD : TK_ERROR; }
{HOF}                               {
        memset(&argument, 0, sizeof argument);
        argument.name_len = (int)strcspn(yytext, " \t(");
        BEGIN(CAPTURA_ARGUMENTO);
        yymore();
    }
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
{DECIMAL}{ID}                       {
        /* 2i, solo con imaginarios(i). Si no, lo mismo que sin esta regla. */
        int n = decimal_length(yytext);
        if (symbol_imaginary_active() && strcmp(yytext + n, symbol_imaginary_name()) == 0) {
            /* Solo la parte numérica: strtod leería "0x1" en hexadecimal. */
            char first = yytext[n];
            yytext[n] = '\0';
            lval->real = strtod(yytext, NULL);
            yytext[n] = first;
            return TK_IMAG;
        }
        if ((int)strspn(yytext, "0123456789") == n) { /* "12abc" */
            printf("Secuencia no válida: %s\n", yytext);
            return TK_ERROR;
        }
        yyless(n);
        lval->real = strtod(yytext, NULL);
        return TK_NUM;
    }
{NULLA}                             { lval->real = 0; return TK_NUM; }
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
{RESERVADA}{CABECERA}{CUERPO}       {
        printf("Palabra reservada, no puede ser el nombre de una función: %.*s\n",
               (int)strcspn(yytext, " \t("), yytext);
        return TK_ERROR;
    }
{FUNCDEF}                           {
        int open = text_brace_balance(yytext);
        if (open <= 0) {
            lval->id = strdup(yytext);
            return lval->id ? TK_FUNCDEF : TK_ERROR;
        }
        capture_begin(yytext, yyleng);
        capture.braces = open;
        BEGIN(CAPTURA_FUNCION);
    }
{ID}                                { lval->id = strdup(yytext); return TK_ID; }

    /* --- Errores --- */
{DIGITO}+{ALFA}+{DIGITO}*|"_"|"."   { printf("Secuencia no válida: %s\n", yytext); return TK_ERROR; }
.                                   { printf("Carácter no reconocido: %s\n", yytext); return TK_ERROR; }

    /* --- Captura de un for (ver capture) --- */
<CAPTURA_FOR>{
"#"[^#\n]*"#"                       { capture_append(yytext, yyleng); }
[ \t\r\n]+                          { capture_append(yytext, yyleng); }
\"[^\"\n]*\"|.                        {
        char c = yytext[0];
        if (capture.stage == LOOP_BEFORE_BODY && c != '{') {
            /* Tras la cabecera solo puede venir el cuerpo entre llaves. */
            printf("Se esperaba '{' tras la cabecera del for\n");
            capture_discard();
            yyless(0);
            BEGIN(INITIAL);
            return TK_ERROR;
        }
        capture_append(yytext, yyleng);
        if (capture.stage == LOOP_HEADER) {
            capture.parens += (c == '(') - (c == ')');
            if (capture.parens == 0) capture.stage = LOOP_BEFORE_BODY;
        } else {
            capture.stage = LOOP_BODY;
            capture.braces += (c == '{') - (c == '}');
            if (capture.braces == 0) {
                BEGIN(INITIAL);
                lval->id = capture_take();
                return lval->id ? TK_FOR : TK_ERROR;
            }
        }
    }
<<EOF>>                             {
        printf("for sin cerrar: falta '}' o ')'\n");
        capture_discard();
        BEGIN(INITIAL);
        pending_newline = 1;
        return TK_ERROR;
    }
}

    /* --- Primer argumento de deriv, integral, plot o sum (ver argument) --- */
<CAPTURA_ARGUMENTO>{
"#"[^#\n]*"#"|\"[^\"\n]*\"         { yymore(); }
[^#"()\[\]{},\n]+|[#"]              { yymore(); }
[(\[{]                              {
        argument.depth++;
        argument.braces += yytext[yyleng - 1] == '{';
        yymore();
    }
[)\]}]                              {
        if (argument.depth == 0) END_ARGUMENT(yytext[yyleng - 1] == ')');
        argument.depth--;
        argument.braces -= yytext[yyleng - 1] == '}';
        yymore();
    }
","                                 {
        if (argument.depth == 0 && argument.commas++ == 0) {
            argument.head_len = (int)yyleng;
            /* Solo sum(i, 1, n, expr) lleva la expresión más adelante. */
            if (tolower((unsigned char)yytext[0]) != 's') END_ARGUMENT(0);
        }
        yymore();
    }
\n                                  {
        if (argument.braces <= 0) END_ARGUMENT(0);
        yymore();
    }
<<EOF>>                             {
        printf("Llamada sin cerrar: falta ')'\n");
        BEGIN(INITIAL);
        pending_newline = 1;
        return TK_ERROR;
    }
}

    /* --- Resto de una definición de función con llaves abiertas --- */
<CAPTURA_FUNCION>{
\n                                  { capture_append(yytext, yyleng); }
[^\n]+                              {
        capture_append(yytext, yyleng);
        capture.braces += text_brace_balance(yytext);
        if (capture.braces <= 0) {
            BEGIN(INITIAL);
            lval->id = capture_take();
            return lval->id ? TK_FUNCDEF : TK_ERROR;
        }
    }
<<EOF>>                             {
        printf("Función sin cerrar: falta '}'\n");
        capture_discard();
        BEGIN(INITIAL);
        pending_newline = 1;
        return TK_ERROR;
    }
}

%%

int lexer_cancelled(void)
{
    return cancelled;
}

void lexer_clear_cancelled(void)
{
    cancelled = 0;
}

YY_BUFFER_STATE lexer_current_buffer(void)
{
    return YY_CURRENT_BUFFER;
}

/*
 * Para los mensajes de error: copia en `out` la línea que contiene el último
 * token leído (el que provocó el error) y deja en *col su desplazamiento en
 * bytes dentro de `out`. Lee directamente del buffer de flex, así que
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
    /* Si la línea es tan larga que el token no cabe, solo lo que lo rodea, sin
       empezar a mitad de un carácter UTF-8. */
    if ((size_t)(yytext - start) + cap / 8 >= cap) {
        start = yytext - cap / 2;
        while (start < yytext && ((unsigned char)*start & 0xC0) == 0x80) start++;
    }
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
