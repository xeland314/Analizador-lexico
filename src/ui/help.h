#ifndef HELP_H
#define HELP_H

/**
 * @file help.h
 * @brief Texto de ayuda de la calculadora.
 */

#include <stddef.h>

void print_separator(void);

/** Resumen con ejemplos y la lista de temas (`help`). */
void show_help(void);

/** Ayuda de un tema (`help bases`); acepta un prefijo, "todo" o una palabra
 *  del lenguaje (`help for`, `help sin`, `help +`).
 *  @return 1 si existía el tema; 0 si no (y muestra la lista). */
int show_help_topic(const char *topic);

/** Nombre del i-ésimo tema, o NULL al pasar del final. */
const char *help_topic_name(size_t i);

#endif
