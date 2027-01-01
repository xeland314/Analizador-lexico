#include <ctype.h>
#include <stdlib.h>
#include <string.h>
#include "core/text.h"

/*
 * Todo lo que recorre texto capturado avanza igual que el lexer: un # comentario #
 * o un literal entre "comillas" cerrado en la misma línea cuenta como una sola
 * pieza, y todo lo demás va carácter a carácter. Ver formal/Calculadora/Texto.lean.
 */

/* Si en *s empieza un comentario o un literal entre comillas, la posición de
   su último carácter; si no, s. */
static const char *skip_quoted(const char *s, const char *end)
{
    if (*s != '#' && *s != '"') return s;
    const char *close = s + 1;
    while (close < end && *close != '\n' && *close != *s) close++;
    return close < end && *close == *s ? close : s;
}

const char *text_skip_blank(const char *s, const char *end)
{
    for (; s < end; s++) {
        if (isspace((unsigned char)*s)) continue;
        const char *close = skip_quoted(s, end);
        if (*s != '#' || close == s) break;
        s = close;
    }
    return s;
}

static void trim(const char **begin, const char **end)
{
    const char *s = *begin = text_skip_blank(*begin, *end), *last = s;
    while (s < *end) {
        last = skip_quoted(s, *end) + 1;
        s = text_skip_blank(last, *end);
    }
    *end = last;
}

char *text_slice(const char *begin, const char *end)
{
    trim(&begin, &end);
    char *out = malloc((size_t)(end - begin) + 1);
    if (!out) return NULL;
    memcpy(out, begin, (size_t)(end - begin));
    out[end - begin] = '\0';
    return out;
}

const char *text_find(const char *s, const char *end, char sep)
{
    int depth = 0;
    for (; s < end; s++) {
        s = skip_quoted(s, end);
        if (*s == '(' || *s == '[' || *s == '{') depth++;
        else if (*s == ')' || *s == ']' || *s == '}') depth--;
        else if (*s == sep && depth == 0) return s;
    }
    return end;
}

const char *text_matching_paren(const char *open)
{
    const char *end = open + strlen(open);
    int depth = 0;
    for (const char *s = open; s < end; s++) {
        s = skip_quoted(s, end);
        if (*s == '(') depth++;
        else if (*s == ')' && --depth == 0) return s;
    }
    return NULL;
}

int text_brace_balance(const char *s)
{
    const char *end = s + strlen(s);
    int depth = 0;
    for (; s < end; s++) {
        s = skip_quoted(s, end);
        depth += (*s == '{') - (*s == '}');
    }
    return depth;
}

void text_join_lines(char *s)
{
    const char *end = s + strlen(s);
    int braces = 0;
    for (; s < end; s++) {
        const char *close = skip_quoted(s, end);
        /* Un # o " sin cerrar es un error: al unir las líneas podría cerrarse
           con otro de más abajo y dejar de serlo. */
        if ((*s == '#' || *s == '"') && close == s) return;
        s += close - s;
        braces += (*s == '{') - (*s == '}');
        if (*s == '\n' && braces <= 0) *s = ' ';
    }
}

int text_is_blank(const char *begin, const char *end)
{
    trim(&begin, &end);
    return begin == end;
}

int text_is_name(const char *begin, const char *end)
{
    trim(&begin, &end);
    if (begin == end || !isalpha((unsigned char)*begin)) return 0;
    while (begin < end && (isalnum((unsigned char)*begin) || *begin == '_')) begin++;
    return begin == end;
}
