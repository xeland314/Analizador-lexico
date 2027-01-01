#ifndef REPORT_H
#define REPORT_H

/**
 * @file report.h
 * @brief Mensajes de error. Todos pasan por aquí para que el código de salida
 *        sea 1 si se mostró alguno.
 */

/** Muestra un error en stderr, en rojo y con salto de línea final, y lo cuenta. */
#ifdef __GNUC__
__attribute__((format(printf, 1, 2)))
#endif
void report_error(const char *format, ...);

/** Errores mostrados desde que empezó el programa. */
long errors_reported(void);

#endif
