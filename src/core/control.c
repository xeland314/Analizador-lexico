#define _POSIX_C_SOURCE 200809L /* stat() con -std=c99 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <math.h>
#include <sys/stat.h>
#include "core/control.h"
#include "core/functions.h"
#include "core/symbols.h"
#include "ui/colors.h"
#include "ui/format.h"

#define MAX_LOAD_DEPTH 16          /* cargar() dentro de cargar() */
#define MAX_FILE_SIZE  (1 << 20)   /* 1 MiB */

static void report(const char *msg, const char *detail)
{
    fprintf(stderr, "%s%s%s%s\n", PROJO, msg, detail ? detail : "", NORMAL);
}

/* ------------------------------------------------------------------------- */
/* Utilidades de texto                                                       */
/* ------------------------------------------------------------------------- */

/* Copia [begin, end) sin espacios a los lados. */
static char *slice(const char *begin, const char *end)
{
    while (begin < end && isspace((unsigned char)*begin)) begin++;
    while (end > begin && isspace((unsigned char)end[-1])) end--;
    char *out = malloc((size_t)(end - begin) + 1);
    if (!out) return NULL;
    memcpy(out, begin, (size_t)(end - begin));
    out[end - begin] = '\0';
    return out;
}

/* Siguiente `sep` fuera de paréntesis, corchetes y llaves (o el final). */
static const char *find_top_level(const char *s, const char *end, char sep)
{
    int depth = 0;
    for (; s < end; s++) {
        if (*s == '(' || *s == '[' || *s == '{') depth++;
        else if (*s == ')' || *s == ']' || *s == '}') depth--;
        else if (*s == sep && depth == 0) return s;
    }
    return end;
}

/* Cierre que empareja la apertura en *open (el lexer garantiza que existe). */
static const char *matching_close(const char *open)
{
    int depth = 0;
    for (const char *s = open; *s; s++) {
        if (*s == '(' || *s == '[' || *s == '{') depth++;
        else if ((*s == ')' || *s == ']' || *s == '}') && --depth == 0) return s;
    }
    return NULL;
}

static int is_blank_range(const char *s, const char *end)
{
    while (s < end && isspace((unsigned char)*s)) s++;
    return s == end;
}

static int is_blank(const char *s)
{
    return is_blank_range(s, s + strlen(s));
}

/* ------------------------------------------------------------------------- */
/* for                                                                       */
/* ------------------------------------------------------------------------- */

/* Presupuesto de iteraciones compartido por un for y todos sus for anidados
   (también los que se ejecutan dentro de funciones llamadas desde el cuerpo). */
static int loop_depth = 0;
static long loop_iterations = 0;
static int loop_aborting = 0;

/* Un return dentro del for termina también a quien lo contiene. */
static int pass_return(ParserContext *ctx, const ParserContext *inner)
{
    if (inner->jump != JUMP_RETURN) return 0;
    ctx->jump = JUMP_RETURN;
    ctx->jump_value = inner->jump_value;
    return 1;
}

/* Evalúa un trozo de la cabecera; 0 si hay que parar el bucle. */
static int eval_piece(ParserContext *ctx, const char *text, double *value)
{
    /* Sin in_loop: la cabecera no es parte del cuerpo de ningún for. */
    ParserContext piece = { .is_sub_eval = EVAL_BODY, .in_function = ctx->in_function };
    source_run(text, &piece);
    *value = piece.last_result;
    if (piece.errors) {
        report("for detenido: error en la cabecera: ", text);
        loop_aborting = 1;
        return 0;
    }
    return !pass_return(ctx, &piece);
}

/* Una iteración del cuerpo; 0 si hay que parar el bucle. *last solo cambia si
   la vuelta llega al final: el valor de una cortada a medias no significa nada. */
static int run_body(ParserContext *ctx, const char *body, double *last)
{
    if (loop_aborting) return 0;
    if (++loop_iterations > LOOP_MAX_ITERATIONS) {
        fprintf(stderr, "%sfor detenido: más de %d iteraciones%s\n", PROJO, LOOP_MAX_ITERATIONS, NORMAL);
        loop_aborting = 1;
        return 0;
    }
    /* Un cuerpo vacío "{ }" no es un bloque válido: no hay nada que analizar. */
    if (is_blank_range(body + 1, body + strlen(body) - 1)) return 1;
    ParserContext turn = { .is_sub_eval = EVAL_BODY, .in_loop = 1, .in_function = ctx->in_function };
    source_run(body, &turn);
    if (turn.errors) {
        report("for detenido: error en el cuerpo", NULL);
        loop_aborting = 1;
        return 0;
    }
    if (turn.jump == JUMP_BREAK || pass_return(ctx, &turn)) return 0;
    if (turn.jump == JUMP_NONE) *last = turn.last_result;
    return !loop_aborting;
}

/* for (init; cond; paso) { ... } — cualquier parte puede ir vacía. */
static double loop_classic(ParserContext *ctx, const char *init, const char *cond, const char *step, const char *body)
{
    double last = 0, value;
    if (!is_blank(init) && !eval_piece(ctx, init, &value)) return last;
    for (;;) {
        if (!is_blank(cond)) {
            if (!eval_piece(ctx, cond, &value)) break;
            if (value == 0) break;
        }
        if (!run_body(ctx, body, &last)) break;
        if (!is_blank(step) && !eval_piece(ctx, step, &value)) break;
    }
    return last;
}

/* for (x in [a, b, c]) { ... } — la lista se evalúa entera antes de empezar. */
static double loop_elements(ParserContext *ctx, const char *header, const char *body)
{
    double last = 0;
    const char *s = header;
    while (isspace((unsigned char)*s)) s++;

    /* Variable: [a-zA-Z][a-zA-Z0-9_]* */
    const char *name_begin = s;
    if (isalpha((unsigned char)*s))
        while (isalnum((unsigned char)*s) || *s == '_') s++;
    const char *name_end = s;
    while (isspace((unsigned char)*s)) s++;

    int has_in = tolower((unsigned char)s[0]) == 'i' && tolower((unsigned char)s[1]) == 'n'
              && (isspace((unsigned char)s[2]) || s[2] == '[');
    if (name_end == name_begin || !has_in) {
        report("for: se esperaba (i = 0; i < n; i++) o (x in [a, b, ...]): ", header);
        return last;
    }
    s += 2;
    while (isspace((unsigned char)*s)) s++;
    const char *close = (*s == '[') ? matching_close(s) : NULL;
    if (!close || !is_blank(close + 1)) {
        report("for: la lista debe ir entre corchetes: ", header);
        return last;
    }

    char *name = slice(name_begin, name_end);
    double *values = NULL;
    int count = 0, ok = name != NULL;

    /* Evalúa todos los elementos. Una lista vacía da cero iteraciones. */
    const char *item = s + 1;
    while (ok && !(count == 0 && is_blank_range(item, close))) {
        const char *comma = find_top_level(item, close, ',');
        char *text = slice(item, comma);
        double *grown = realloc(values, sizeof *values * (size_t)(count + 1));
        ok = text && grown;
        if (grown) values = grown;
        if (ok && *text == '\0') {
            report("for: elemento vacío en la lista: ", header);
            ok = 0;
        }
        if (ok) ok = eval_piece(ctx, text, &values[count++]);
        free(text);
        if (comma == close) break;
        item = comma + 1;
    }

    for (int i = 0; ok && i < count; i++) {
        if (!variable_set(name, values[i])) break;
        if (!run_body(ctx, body, &last)) break;
    }
    free(values);
    free(name);
    return last;
}

double loop_run(ParserContext *ctx, const char *text)
{
    /* text = "for" espacios "(" cabecera ")" espacios "{" ... "}" */
    const char *open = strchr(text, '(');
    const char *close = open ? matching_close(open) : NULL;
    const char *body = close ? strchr(close, '{') : NULL;
    if (!body) return 0; /* el lexer garantiza la forma; por si acaso */

    if (loop_depth == 0) {
        loop_iterations = 0;
        loop_aborting = 0;
    }
    loop_depth++;

    double last;
    const char *first = find_top_level(open + 1, close, ';');
    if (first == close) {
        char *header = slice(open + 1, close);
        last = header ? loop_elements(ctx, header, body) : 0;
        free(header);
    } else {
        const char *second = find_top_level(first + 1, close, ';');
        if (second == close || find_top_level(second + 1, close, ';') != close) {
            report("for: la cabecera clásica lleva exactamente dos ';'", NULL);
            last = 0;
        } else {
            char *init = slice(open + 1, first);
            char *cond = slice(first + 1, second);
            char *step = slice(second + 1, close);
            last = (init && cond && step) ? loop_classic(ctx, init, cond, step, body) : 0;
            free(init);
            free(cond);
            free(step);
        }
    }

    loop_depth--;
    return last;
}

/* ------------------------------------------------------------------------- */
/* cargar("archivo")                                                         */
/* ------------------------------------------------------------------------- */

static char *read_file(const char *path)
{
    /* Solo archivos normales: /dev/stdin o una FIFO bloquearían la sesión. */
    struct stat info;
    if (stat(path, &info) != 0 || !S_ISREG(info.st_mode)) return NULL;
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    size_t cap = 4096, len = 0, n;
    char *data = malloc(cap);
    while (data && (n = fread(data + len, 1, cap - len - 1, f)) > 0) {
        len += n;
        if (len > MAX_FILE_SIZE) {
            free(data);
            data = NULL;
            break;
        }
        if (cap - len <= 1) {
            char *grown = realloc(data, cap *= 2);
            if (!grown) free(data);
            data = grown;
        }
    }
    fclose(f);
    if (data) {
        data[len] = '\0';
        /* Un NUL cortaría la cadena: se trata como espacio. */
        for (size_t i = 0; i < len; i++)
            if (data[i] == '\0') data[i] = ' ';
    }
    return data;
}

/* Devuelve 0 si no se pudo ejecutar; en *errors, las líneas con errores. */
static int run_source_file(const char *path, int is_sub_eval, int *errors)
{
    /* Archivos que se están cargando ahora mismo (cargar dentro de cargar). */
    static const char *loading[MAX_LOAD_DEPTH];
    static int depth = 0;

    for (int i = 0; i < depth; i++) {
        if (strcmp(loading[i], path) == 0) {
            report("cargar: carga recursiva de ", path);
            return 0;
        }
    }
    if (depth >= MAX_LOAD_DEPTH) {
        report("cargar: demasiados archivos anidados en ", path);
        return 0;
    }

    char *source = read_file(path);
    if (!source) {
        report("cargar: no se pudo leer el archivo ", path);
        return 0;
    }

    loading[depth++] = path;
    /* Lo que define el archivo es global aunque se cargue desde una función. */
    symbol_scope_push_global();
    source_eval(source, is_sub_eval, errors);
    symbol_scope_pop();
    depth--;
    free(source);
    return 1;
}

int run_script(const char *path)
{
    int errors = 0;
    return run_source_file(path, EVAL_SESSION, &errors) && errors == 0;
}

int load_file(const char *path, int is_sub_eval)
{
    int errors = 0;
    if (!run_source_file(path, is_sub_eval, &errors)) return 0;
    if (!format_is_plain())
        printf("%sArchivo cargado:%s %s%s\n", NVERDE, NORMAL, path,
               errors ? " (con errores)" : "");
    return 1;
}
