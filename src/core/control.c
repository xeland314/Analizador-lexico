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
#include "core/text.h"
#include "ui/colors.h"
#include "ui/report.h"
#include "ui/format.h"

#define MAX_LOAD_DEPTH 16          /* cargar() dentro de cargar() */
#define MAX_FILE_SIZE  (1 << 20)   /* 1 MiB */

static void report(const char *msg, const char *detail)
{
    report_error("%s%s", msg, detail ? detail : "");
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
    ctx->jump_value = value_copy(&inner->jump_value);
    return 1;
}

/* Evalúa un trozo de la cabecera; 0 (y *value sin nada que liberar) si hay que
   parar el bucle. */
static int eval_piece(ParserContext *ctx, const char *text, Value *value)
{
    /* Sin in_loop: la cabecera no es parte del cuerpo de ningún for. */
    ParserContext piece = { .is_sub_eval = EVAL_BODY, .in_function = ctx->in_function };
    source_run(text, &piece);
    int ok = piece.errors == 0 && !pass_return(ctx, &piece);
    *value = ok ? value_copy(&piece.last_result) : value_number(0);
    context_release(&piece);
    if (piece.errors) {
        report("for detenido: error en la cabecera: ", text);
        loop_aborting = 1;
    }
    return ok;
}

/* Una iteración del cuerpo; 0 si hay que parar el bucle. *last solo cambia si
   la vuelta llega al final: el valor de una cortada a medias no significa nada. */
static int run_body(ParserContext *ctx, const char *body, Value *last)
{
    if (loop_aborting) return 0;
    if (++loop_iterations > LOOP_MAX_ITERATIONS) {
        report_error("for detenido: más de %d iteraciones", LOOP_MAX_ITERATIONS);
        loop_aborting = 1;
        return 0;
    }
    /* Un cuerpo vacío "{ }" no es un bloque válido: no hay nada que analizar. */
    if (text_is_blank(body + 1, body + strlen(body) - 1)) return 1;
    ParserContext turn = { .is_sub_eval = EVAL_BODY, .in_loop = 1, .in_function = ctx->in_function };
    source_run(body, &turn);
    int stop = 1;
    if (turn.errors) {
        report("for detenido: error en el cuerpo", NULL);
        loop_aborting = 1;
    } else if (turn.jump != JUMP_BREAK && !pass_return(ctx, &turn)) {
        stop = loop_aborting;
        if (turn.jump == JUMP_NONE) {
            value_release(*last);
            *last = value_copy(&turn.last_result);
        }
    }
    context_release(&turn);
    return !stop;
}

/* for (init; cond; paso) { ... } — cualquier parte puede ir vacía. */
static Value loop_classic(ParserContext *ctx, const char *init, const char *cond, const char *step, const char *body)
{
    Value last = value_number(0), value;
    if (*init) {
        if (!eval_piece(ctx, init, &value)) return last;
        value_release(value);
    }
    for (;;) {
        if (*cond && (!eval_piece(ctx, cond, &value) || !value_truth(value))) break;
        if (!run_body(ctx, body, &last)) break;
        if (*step) {
            if (!eval_piece(ctx, step, &value)) break;
            value_release(value);
        }
    }
    return last;
}

/* for (x in lista) { ... } — la lista se evalúa entera antes de empezar, y
   cambiarla en el cuerpo no altera las vueltas. */
static Value loop_elements(ParserContext *ctx, const char *header, const char *body)
{
    Value last = value_number(0);
    const char *end = header + strlen(header);
    const char *s = text_skip_blank(header, end);

    /* Variable: [a-zA-Z][a-zA-Z0-9_]* */
    const char *name_begin = s;
    if (isalpha((unsigned char)*s))
        while (isalnum((unsigned char)*s) || *s == '_') s++;
    const char *name_end = s;
    s = text_skip_blank(s, end);

    int has_in = tolower((unsigned char)s[0]) == 'i' && tolower((unsigned char)s[1]) == 'n'
              && !isalnum((unsigned char)s[2]) && s[2] != '_';
    if (name_end == name_begin || !has_in || text_is_blank(s + 2, end)) {
        report("for: se esperaba (i = 0; i < n; i++) o (x in lista): ", header);
        return last;
    }

    char *name = text_slice(name_begin, name_end);
    char *source = text_slice(s + 2, end);
    Value list;
    if (name && source) {
        /* La lista puede ocupar varias líneas, pero en una expresión un salto
           de línea solo vale entre llaves. */
        text_join_lines(source);
        if (eval_piece(ctx, source, &list)) {
            for (size_t i = 0; i < value_count(&list); i++) {
                /* Un número, quizá complejo, es una lista de uno. */
                Value item = list.list ? value_number(list.list->items[i]) : list;
                if (!variable_set(name, &item) || !run_body(ctx, body, &last)) break;
            }
            value_release(list);
        }
    }
    free(source);
    free(name);
    return last;
}

Value loop_run(ParserContext *ctx, const char *text)
{
    /* text = "for" espacios "(" cabecera ")" espacios "{" ... "}" */
    const char *open = strchr(text, '(');
    const char *close = open ? text_matching_paren(open) : NULL;
    const char *body = close ? text_skip_blank(close + 1, close + strlen(close)) : NULL;
    if (!body || *body != '{') return value_number(0); /* no pasa: ver formal/, captura_ok */

    if (loop_depth == 0) {
        loop_iterations = 0;
        loop_aborting = 0;
    }
    if (loop_aborting) return value_number(0);
    if (loop_depth >= LOOP_MAX_DEPTH) {
        report_error("for detenido: más de %d for anidados", LOOP_MAX_DEPTH);
        loop_aborting = 1;
        return value_number(0);
    }
    loop_depth++;

    Value last = value_number(0);
    const char *first = text_find(open + 1, close, ';');
    if (first == close) {
        char *header = text_slice(open + 1, close);
        if (header) last = loop_elements(ctx, header, body);
        free(header);
    } else {
        const char *second = text_find(first + 1, close, ';');
        if (second == close || text_find(second + 1, close, ';') != close) {
            report("for: la cabecera clásica lleva exactamente dos ';'", NULL);
        } else {
            char *init = text_slice(open + 1, first);
            char *cond = text_slice(first + 1, second);
            char *step = text_slice(second + 1, close);
            if (init && cond && step) last = loop_classic(ctx, init, cond, step, body);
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
