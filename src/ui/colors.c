#include <stdlib.h>
#include "ui/colors.h"

static int enabled = -1; /* -1: aún no se ha consultado NO_COLOR */

int colors_enabled(void)
{
    if (enabled < 0) {
#ifdef __wasi__
        enabled = 1; /* getenv añadiría importaciones WASI que la página no ofrece */
#else
        const char *no_color = getenv("NO_COLOR");
        enabled = !(no_color && *no_color);
#endif
    }
    return enabled;
}

void colors_disable(void)
{
    enabled = 0;
}

const char *color(const char *code)
{
    return colors_enabled() ? code : "";
}
