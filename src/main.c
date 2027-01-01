#include <stdio.h>
#include <string.h>
#include "grammar.tab.h"
#include "core/control.h"
#include "core/functions.h"
#include "ui/colors.h"
#include "ui/format.h"
#include "ui/report.h"

#ifdef _WIN32
#include <io.h>
#define isatty _isatty
#elif !defined(__wasi__)
#include <unistd.h>
#endif

/* 1 si se mostró algún error, 0 si no. */
static int run_console(void)
{
    printf("\t\t%sRECONOCEDOR DE EXPRESIONES MATEMÁTICAS%s\n", SCELESTE, NORMAL);

    ParserContext ctx = { .is_sub_eval = EVAL_SESSION };
    int failed = yyparse(&ctx) != 0;
    context_release(&ctx);

    printf("Se han analizado %s%d%s líneas.\n", NVERDE, ctx.nlines, NORMAL);
    return failed || ctx.errors || errors_reported() > 0;
}

#ifdef __wasi__

/* Sin argumentos: leerlos añadiría importaciones WASI que la página no ofrece. */
int main(void)
{
    setbuf(stdout, NULL);
    run_console();
    return 0;
}

#else

static void usage(FILE *out)
{
    fputs("Uso: calculadora [opciones] [archivo...]\n"
          "\n"
          "Sin archivos ni -e, lee expresiones de la terminal o de la entrada estándar.\n"
          "Los archivos y las expresiones se ejecutan en orden y en la misma sesión.\n"
          "\n"
          "  -e EXPRESIÓN    evalúa la expresión y muestra solo el resultado, sin\n"
          "                  colores ni adornos (se puede repetir)\n"
          "      --no-color  sin colores (también con la variable NO_COLOR)\n"
          "  -V, --version   muestra la versión\n"
          "  -h, --help      muestra esta ayuda\n"
          "\n"
          "Código de salida: 1 si se mostró algún error con -e, un archivo o la entrada\n"
          "redirigida (en la terminal es siempre 0); 2 si las opciones no son válidas.\n"
          "\n"
          "Ejemplos:\n"
          "  calculadora -e 'sqrt(2) * 3'\n"
          "  calculadora funciones.txt -e 'f(3)'\n", out);
}

static int usage_error(const char *msg, const char *arg)
{
    fprintf(stderr, "calculadora: %s%s\n\n", msg, arg);
    usage(stderr);
    return 2;
}

int main(int argc, char **argv)
{
    setbuf(stdout, NULL);

    /* Primera pasada: las opciones valen para todo, estén donde estén. */
    int jobs = 0, only_files = 0;
    for (int i = 1; i < argc; i++) {
        const char *arg = argv[i];
        if (only_files || arg[0] != '-') {
            jobs++;
        } else if (strcmp(arg, "--") == 0) {
            only_files = 1;
        } else if (strcmp(arg, "-e") == 0) {
            if (++i == argc) return usage_error("falta la expresión tras ", arg);
            jobs++;
            format_set_plain();
            colors_disable();
        } else if (strcmp(arg, "--no-color") == 0) {
            colors_disable();
        } else if (strcmp(arg, "-V") == 0 || strcmp(arg, "--version") == 0) {
            printf("calculadora %s\n", CALC_VERSION);
            return 0;
        } else if (strcmp(arg, "-h") == 0 || strcmp(arg, "--help") == 0) {
            usage(stdout);
            return 0;
        } else {
            return usage_error("opción desconocida: ", arg);
        }
    }
    if (jobs == 0) {
        int failed = run_console();
        /* Quien escribe en la terminal ya vio sus errores: no son un fallo. */
        return failed && !isatty(0);
    }

    int errors = 0;
    only_files = 0;
    for (int i = 1; i < argc; i++) {
        const char *arg = argv[i];
        if (only_files || arg[0] != '-') errors += !run_script(arg);
        else if (strcmp(arg, "--") == 0) only_files = 1;
        else if (strcmp(arg, "-e") == 0) source_eval(argv[++i], EVAL_SESSION, &errors);
    }
    return errors != 0;
}

#endif
