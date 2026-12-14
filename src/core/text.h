#ifndef TEXT_H
#define TEXT_H

/**
 * @file text.h
 * @brief Recortes del texto que captura el lexer (cabeceras de for, llamadas a
 *        sum...), antes de volver a analizarlo por partes.
 */

/** Copia [begin, end) sin espacios a los lados; NULL si no hay memoria. */
char *text_slice(const char *begin, const char *end);

/**
 * Siguiente `sep` fuera de paréntesis, corchetes y llaves, sin mirar dentro de
 * # comentarios # ni de "comillas".
 * @return su posición, o `end` si no hay.
 */
const char *text_find(const char *s, const char *end, char sep);

/** Cierre que empareja la apertura en *open, o NULL. */
const char *text_matching_close(const char *open);

/** ¿[begin, end) son solo espacios? */
int text_is_blank(const char *begin, const char *end);

/** ¿[begin, end) es un identificador, con espacios a los lados o sin ellos? */
int text_is_name(const char *begin, const char *end);

#endif
