/*
 * Entradas aleatorias con ASan, UBSan y libFuzzer (ver fuzz.sh y `make fuzz-asan`).
 *
 * El primer byte dice cómo se lee el resto:
 *   '@'    texto tal cual;
 *   impar  cada byte es una pieza de PIECES: expresiones a medias o mal anidadas;
 *   par    cada byte es una decisión de un generador que sigue la gramática
 *          (ver expr): programas casi siempre correctos, con saltos y ramas no
 *          elegidas en medio de las expresiones, y algún error de vez en cuando.
 *
 * Además de lo que detectan los sanitizers, tras cada entrada se comprueba que
 *   - no se ha perdido memoria (referencias a listas sin soltar, textos...);
 *   - las variables cumplen las reglas de value.h;
 *   - la calculadora sigue funcionando: un error no deja nada a medias.
 *
 * Con FUZZ_SHOW=1 se escribe en stderr el texto de cada entrada.
 */
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sanitizer/allocator_interface.h>
#include "grammar.tab.h"
#include "core/functions.h"
#include "core/symbols.h"
#include "ui/format.h"

typedef struct yy_buffer_state *YY_BUFFER_STATE;
YY_BUFFER_STATE yy_scan_string(const char *str);
void yy_delete_buffer(YY_BUFFER_STATE buffer);
void symbol_for_each_name(void (*callback)(const char *, size_t, int, void *), void *ctx);

/* Lo que pone el editor de línea (Zig), que aquí no se usa. */
size_t line_editor_read(char *buf, size_t max) { (void)buf; (void)max; return 0; }
int line_editor_take_cancel(void) { return 0; }
int line_editor_mark_error(const char *line, size_t col, char *out, size_t cap)
{
    snprintf(out, cap, "%s", line);
    return 3 + (int)col;
}

static const char *const PIECES[] = {
    "\n", "\n", "\n", ";", ";", " ", "(", "(", ")", ")", ")", "[", "[", "]", "]", "]",
    "{", "{", "}", "}", "}", ",", ",", ",", "|", "!", "?", ":", "=", "=", "+=", "-=",
    "*=", "/=", "+", "-", "*", "/", "%", "^", "++", "--", "==", "!=", "<", ">=",
    "&&", "||", " xor ", " nor ", "º", "0", "1", "2", "3", "0.5", "-1", "1e300", "9999999999999999999",
    "0/0", "i", "2i", "x", "v", "w", "v", "w", "ans", "x = ", "v = ", "w = ",
    "v = [1, 2, 3]", "w = [4, 5]", "w = v", "v[0] = ", "v[1]++", "--w[", "[1, 2]", "[]", "[1, 2, 3]",
    "f(", "g(", "f(x) => ", "g(x, v) = ", "f(v) => { ", "g(x) -> ", "f([1, 2])", "g(v, w)",
    "if (", "if (1) { ", "if (0) { ", "} else { ", "} else if (", "0 ? ", "1 ? ", " : ",
    "for (", "for (x in ", "for (v in ", "for (i = 0; i < 3; i++) { ", "for (x in v) { ", "; i < 2; i++) { ",
    ") { ", "break", "continue", "return ", "return v", "{ return [1, 2] }", "return",
    "sum(", "sum(i, 1, 3, ", "sum(f, ", "sum(v)", "deriv(", "deriv(f, ", "integral(", "integral(x^2, 0, ", "plot(", "plot(f, 0, 1)",
    "len(", "media(", "ordenar(", "min(", "max(", "gcd(", "sqrt(", "sin(", "round(", "re(", "conj(", "arg(",
    "imaginarios(i)", "imaginarios()", "imaginarios(", "decimales(3)", "decimales(",
    "print(", "printline()", "bin(", "hex(", "rom(", "b\"101\"", "r\"XIV\"", "h\"Z\"", "\"", "#", "# nota #",
    "cargar(\"no-existe.txt\")", "cargar(\"", "tabla_de_valores", "help for", "exit", "@", "\x03\n", "_",
};
#define NPIECES (sizeof PIECES / sizeof *PIECES)
_Static_assert(NPIECES <= 256, "cada pieza tiene que caber en un byte");

#define MAX_TEXT 65536

/* --- Generador ------------------------------------------------------------- */

typedef struct {
    const uint8_t *data, *end; /* decisiones que quedan */
    char  *out;
    size_t len;
} Gen;

static void put(Gen *g, const char *text)
{
    size_t n = strlen(text);
    if (g->len + n >= MAX_TEXT) return;
    memcpy(g->out + g->len, text, n + 1);
    g->len += n;
}

/* Una de `count` opciones; la 0 cuando no quedan datos, para que termine. */
static unsigned pick(Gen *g, unsigned count)
{
    return g->data < g->end ? *g->data++ % count : 0;
}

#define PICK(g, ...) do {                                            \
        static const char *const options[] = { __VA_ARGS__ };        \
        put(g, options[pick(g, sizeof options / sizeof *options)]);  \
    } while (0)

static void block(Gen *g, int depth);

/* `format`, con E: expresión, L: lo mismo, pero casi siempre una lista,
   V: variable, B: bloque. Lo demás se copia. */
static void expr(Gen *g, int depth);
static void list(Gen *g, int depth);

static void build(Gen *g, int depth, const char *format)
{
    for (; *format; format++) {
        /* Un error de vez en cuando: una pieza de más o una de menos. */
        if (g->data < g->end && *g->data >= 254) {
            if (*g->data++ == 255) continue;
            put(g, PIECES[pick(g, NPIECES)]);
        }
        char c[2] = { *format, '\0' };
        switch (*format) {
        case 'E': expr(g, depth - 1); break;
        case 'L': list(g, depth - 1); break;
        case 'B': block(g, depth - 1); break;
        case 'V': PICK(g, "v", "w", "x", "ans", "i"); break;
        default:  put(g, c);
        }
    }
}

#define BUILD(g, depth, ...) do {                                             \
        static const char *const forms[] = { __VA_ARGS__ };                   \
        build(g, depth, forms[pick(g, sizeof forms / sizeof *forms)]);        \
    } while (0)

static void list(Gen *g, int depth)
{
    if (depth <= 0) { PICK(g, "[1, 2]", "v", "[]", "w", "[3, 4, 5]"); return; }
    BUILD(g, depth, "V", "[E, E]", "[E, E, E]", "[L, E]", "[E, B]", "[E, E, B]", "(L * E)", "(E - L)", "(L + L)",
          "(-L)", "(!L)", "|L|", "(L^E)", "(E ? L : L)", "(B ? L : E)", "ordenar(L)", "sqrt(L)", "f(L)", "g(L, E)",
          "B", "{ V = L }", "{ return L }", "if (E) B else B", "(L < L)", "(Lº)", "[]");
}

static void expr(Gen *g, int depth)
{
    if (depth <= 0) { PICK(g, "1", "x", "0", "2.5", "v", "i", "(0/0)"); return; }
    BUILD(g, depth, "V", "L", "L[E]", "V[E]", "V[B]", "L[B]", "(E + E)", "(E / E)", "(E == E)", "(E && E)",
          "(E ? E : E)", "(E ? B : E)", "{ V[E] = E }", "{ V[E] += L }", "V[E]++", "--V[E]", "V++", "++V", "B",
          "{ V -= E }", "f(E)", "g(E, L)", "g(L, B)", "f()", "len(L)", "media(L)", "min(E, L)", "max(L, L, E)",
          "round(E, E)", "sum(L)", "sum(f, E, E)", "sum(i, E, E, E)", "sum(x, 1, 2, L)", "deriv(E, E)", "deriv(f, B)",
          "integral(E, 0, E)", "E!", "-E", "re(E)", "conj(E)", "print(L)", "min(L, E, E, E, E, E, E, E, E, E, L, E)",
          "if (E) B", "if (L) B else if (E) B else B");
}

static void statement(Gen *g, int depth)
{
    BUILD(g, depth, "E", "V = L", "V = E", "V[E] = E", "V += L", "V[E] *= E", "print(L)", "return L", "return E",
          "return", "break", "continue", "if (E) B", "if (E) B else B", "for (V in L) B", "for (V in L) B",
          "for (i = E; i < 3; i++) B", "for (; V < E; V++) B", "for (V in B) B", "f(x) = E", "g(x, v) => B",
          "plot(E, 0, E)", "imaginarios(i)", "imaginarios()", "bin(L)", "E; exit", "decimales(E)", "tabla_de_valores");
}

static void block(Gen *g, int depth)
{
    put(g, "{ ");
    for (unsigned n = depth <= 0 ? 0 : pick(g, 3); n > 0; n--) {
        statement(g, depth);
        PICK(g, "; ", "\n", " ;\n ");
    }
    /* La última sentencia es la que da el valor; un salto deja lo de fuera a medias. */
    if (depth <= 0) PICK(g, "1", "[1, 2]", "return v", "break", "return", "continue", "return [1, 2]");
    else statement(g, depth);
    put(g, " }");
}

static void program(Gen *g)
{
    put(g, "v = [1, 2, 3]\nw = v\n");
    if (pick(g, 4) == 1) put(g, "imaginarios(i)\n");
    for (int line = 0; line < 12 && g->data < g->end; line++) {
        switch (pick(g, 6)) {
        case 0: case 1: put(g, "f(v) => "); block(g, 4); put(g, "\nf([1, 2])"); break;
        case 2:         put(g, "g(x, w) = "); block(g, 4); put(g, "\ng(v, [3, 4])"); break;
        default:        statement(g, 5);
        }
        put(g, "\n");
    }
}

static void decode(const uint8_t *data, size_t size, char *out)
{
    Gen g = { .data = data + 1, .end = data + size, .out = out };
    out[0] = '\0';
    if (size == 0) return;
    if (data[0] == '@') {
        while (g.data < g.end) {
            char c[2] = { *g.data ? (char)*g.data : ' ', '\0' };
            put(&g, c);
            g.data++;
        }
    } else if (data[0] % 2) {
        while (g.data < g.end) put(&g, PIECES[*g.data++ % NPIECES]);
    } else {
        program(&g);
    }
}

static void run(const char *source)
{
    YY_BUFFER_STATE buffer = yy_scan_string(source);
    ParserContext ctx = { .is_sub_eval = EVAL_SESSION };
    yyparse(&ctx);
    context_release(&ctx);
    yy_delete_buffer(buffer);
}

static FILE *messages; /* stderr, aunque -close_fd_mask lo silencie */

static void fail(const char *what, const char *source)
{
    fprintf(messages, "\n=== %s. Entrada:\n%s\n===\n", what, source);
    fflush(messages);
    abort();
}

typedef struct { char *names[512]; size_t count; } Names;

static void add_name(const char *name, size_t len, int kind, void *ctx)
{
    Names *list = ctx;
    if (kind != 0 || list->count == 512) return;
    char *copy = malloc(len + 1);
    memcpy(copy, name, len);
    copy[len] = '\0';
    list->names[list->count++] = copy;
}

/* Vuelve al estado inicial, salvo las funciones, que se dejan en "0". */
static void reset(const char *source)
{
    static const Value zero;
    Names list = { .count = 0 };
    symbol_set_imaginary(NULL);
    symbol_for_each_name(add_name, &list);
    for (size_t i = 0; i < list.count; i++) {
        Value v;
        symbol_get(list.names[i], &v);
        int ok = v.list ? v.list->count != 1 && v.list->count <= v.list->cap && v.list->refs >= 2 && v.imag == 0
                        : !isnan(v.imag) && !(isnan(v.number) && v.imag != 0);
        value_release(v);
        if (!ok) fail("Variable con un valor que no cumple value.h", source);
        symbol_remove(list.names[i]);
        free(list.names[i]);
    }
    symbol_set_ans(&zero);
    function_define("f", "x", "0");
    function_define("g", "x", "0");
    format_reset_decimals();
}

/* ¿Queda algo a medias (saltos, ámbitos, límites, una captura del lexer...)?
   Sin len, media..., que la entrada puede haber redefinido. */
static void check_alive(const char *source)
{
    static const char PROBE[] =
        "zf(x) => { zl = [x, 1]; zl[1] = zl[0] + 1; return zl }\n"
        "zs = 0; \nfor (zi = 0; zi < 3; zi++) { zv = zf(zi); zs += zv[0] + zv[1] }\nzs += sum(zk, 1, 3, zk)\n";
    Value v;
    run(PROBE);
    symbol_get("zs", &v);
    if (v.list || v.number != 15) fail("La calculadora no funciona bien después de esta entrada", source);
    if (symbol_exists("zl") || symbol_exists("zk")) fail("Un ámbito quedó abierto", source);
}

int LLVMFuzzerInitialize(int *argc, char ***argv)
{
    (void)argc; (void)argv;
    messages = fdopen(dup(2), "w");
    setenv("CALC_MAX_CALLS", "300", 1);
    if (!freopen("/dev/null", "w", stdout)) return 1;
    return 0;
}

static size_t memory_after(const char *source)
{
    run(source);
    run("\n");      /* límites por línea a cero, como en la sesión */
    reset(source);
    check_alive(source);
    reset(source);
    return __sanitizer_get_current_allocated_bytes();
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
    static char text[MAX_TEXT];
    static size_t before;
    decode(data, size, text);
    if (getenv("FUZZ_SHOW")) fprintf(stderr, "--- entrada:\n%s\n---\n", text);

    size_t now = memory_after(text);
    if (now > before) {
        /* Puede ser una tabla que creció o una función nueva: eso pasa una vez.
           Lo que crece en cada repetición es memoria perdida. */
        size_t second = memory_after(text), third = memory_after(text), fourth = memory_after(text);
        if (second > now && third > second && fourth > third) fail("Memoria perdida", text);
        now = fourth;
    }
    before = now;
    return 0;
}
