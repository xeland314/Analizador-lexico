#ifndef TEXT_H
#define TEXT_H

/**
 * @file text.h
 * @brief Recortes del texto que captura el lexer (cabeceras de for, llamadas a
 *        sum...), antes de volver a analizarlo por partes.
 */

/* En todas, los # comentarios # cuentan como espacios y no se mira dentro de
   ellos ni de las "comillas". */

/** Copia [begin, end) sin espacios a los lados; NULL si no hay memoria. */
char *text_slice(const char *begin, const char *end);

/** Primera posición de [s, end) que no es un espacio; `end` si no hay. */
const char *text_skip_blank(const char *s, const char *end);

/**
 * Siguiente `sep` fuera de paréntesis, corchetes y llaves.
 * @return su posición, o `end` si no hay.
 */
const char *text_find(const char *s, const char *end, char sep);

/** El ')' que empareja el '(' en *open, o NULL. Como el lexer al capturar un
    for, no mira si corchetes y llaves cuadran: de eso avisa el parser. */
const char *text_matching_paren(const char *open);

/** Llaves abiertas menos cerradas. */
int text_brace_balance(const char *s);

/** Cambia por espacios los saltos de línea que no están entre llaves. */
void text_join_lines(char *s);

/** ¿[begin, end) son solo espacios? */
int text_is_blank(const char *begin, const char *end);

/** ¿[begin, end) es un identificador, con espacios a los lados o sin ellos? */
int text_is_name(const char *begin, const char *end);

#endif
