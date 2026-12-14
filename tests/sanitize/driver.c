/*
 * Driver para ejecutar el parser con AddressSanitizer + UBSan (ver `make sanitize`).
 *
 * Uso: driver [-v] [archivo...]
 *   Cada archivo se analiza completo con yy_scan_string, igual que en los
 *   tests de Zig. Sin archivos lee stdin, igual que la calculadora.
 *   La salida normal va a /dev/null salvo con -v.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "grammar.tab.h"

typedef struct yy_buffer_state *YY_BUFFER_STATE;
YY_BUFFER_STATE yy_scan_string(const char *str);
void yy_delete_buffer(YY_BUFFER_STATE buffer);
int yylex_destroy(void);

/* El lexer lee stdin a través del editor de línea (Zig); aquí basta fread. */
size_t line_editor_read(char *buf, size_t max)
{
    return fread(buf, 1, max, stdin);
}

int line_editor_take_cancel(void) { return 0; }
int line_editor_mark_error(const char *line, size_t col, char *out, size_t cap)
{
    snprintf(out, cap, "%s", line);
    return 3 + (int)col;
}

static char *read_file(const char *path)
{
    FILE *f = fopen(path, "rb");
    if (!f) {
        perror(path);
        return NULL;
    }
    size_t cap = 4096, len = 0, n;
    char *data = malloc(cap);
    while (data && (n = fread(data + len, 1, cap - len - 1, f)) > 0) {
        len += n;
        if (cap - len <= 1) data = realloc(data, cap *= 2);
    }
    fclose(f);
    if (data) data[len] = '\0';
    return data;
}

int main(int argc, char **argv)
{
    int verbose = argc > 1 && strcmp(argv[1], "-v") == 0;
    if (verbose) {
        argv++;
        argc--;
    }
    if (!verbose && !freopen("/dev/null", "w", stdout)) return 1;

    if (argc == 1) {
        ParserContext ctx = { .is_sub_eval = 0 };
        yyparse(&ctx);
        context_release(&ctx);
    }
    for (int i = 1; i < argc; i++) {
        char *source = read_file(argv[i]);
        if (!source) return 1;
        YY_BUFFER_STATE buffer = yy_scan_string(source);
        ParserContext ctx = { .is_sub_eval = 0 };
        yyparse(&ctx);
        context_release(&ctx);
        yy_delete_buffer(buffer);
        free(source);
    }
    yylex_destroy();
    return 0;
}
