#include <ctype.h>
#include <stdlib.h>
#include <string.h>
#include "core/text.h"

static void trim(const char **begin, const char **end)
{
    while (*begin < *end && isspace((unsigned char)**begin)) (*begin)++;
    while (*end > *begin && isspace((unsigned char)(*end)[-1])) (*end)--;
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

/* Si en *s empieza un comentario o un literal entre comillas (en la misma
   línea), la posición de su último carácter; si no, s. */
static const char *skip_quoted(const char *s)
{
    if (*s != '#' && *s != '"') return s;
    const char *close = s + 1;
    while (*close && *close != '\n' && *close != *s) close++;
    return *close == *s ? close : s;
}

const char *text_find(const char *s, const char *end, char sep)
{
    int depth = 0;
    for (; s < end; s++) {
        s = skip_quoted(s);
        if (*s == '(' || *s == '[' || *s == '{') depth++;
        else if (*s == ')' || *s == ']' || *s == '}') depth--;
        else if (*s == sep && depth == 0) return s;
    }
    return end;
}

const char *text_matching_close(const char *open)
{
    int depth = 0;
    for (const char *s = open; *s; s++) {
        s = skip_quoted(s);
        if (*s == '(' || *s == '[' || *s == '{') depth++;
        else if ((*s == ')' || *s == ']' || *s == '}') && --depth == 0) return s;
    }
    return NULL;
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
