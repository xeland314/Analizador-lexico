#ifndef CONTROL_H
#define CONTROL_H

#include "core/context.h"

/**
 * @file control.h
 * @brief Bucles for y carga de archivos: construcciones que necesitan
 *        volver a analizar un texto (el parser evalúa mientras reduce).
 */

/** Máximo de iteraciones de un for, contando las de sus for anidados.
    tests/sanitize/fuzz.sh lo baja, igual que los de calculus.c. */
#ifndef LOOP_MAX_ITERATIONS
#define LOOP_MAX_ITERATIONS 1000000
#endif

/** Máximo de for abiertos a la vez, contando los de las funciones llamadas:
    cada uno anida un yyparse y, sin límite, se acabaría la pila del proceso. */
#define LOOP_MAX_DEPTH 256

/**
 * Ejecuta un for completo tal como lo captura el lexer:
 *   "for (init; cond; paso) { ... }"  o  "for (x in lista) { ... }"
 * `ctx` es el contexto donde aparece el for: un return en el cuerpo lo termina
 * y queda pendiente en él.
 * @return el valor de la última vuelta que llegó al final del cuerpo, sin
 *         contar las que cortó break o continue (0 si no hubo ninguna).
 */
Value loop_run(ParserContext *ctx, const char *text);

/**
 * Ejecuta un archivo línea a línea, como si se tecleara. Con EVAL_QUIET
 * no se muestran los resultados. Un archivo que se carga a sí mismo (directa
 * o indirectamente) se rechaza.
 * @return 1 si se pudo leer y ejecutar, 0 en otro caso.
 */
int load_file(const char *path, int is_sub_eval);

/**
 * Ejecuta un archivo dado en la línea de órdenes: como load_file, pero sin el
 * aviso final.
 * @return 1 si se pudo leer y no se mostró ningún error.
 */
int run_script(const char *path);

#endif
