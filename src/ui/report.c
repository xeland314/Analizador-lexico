#include <stdarg.h>
#include <stdio.h>
#include "ui/report.h"
#include "ui/colors.h"

static long reported = 0;

void report_error(const char *format, ...)
{
    reported++;
    va_list args;
    va_start(args, format);
    fputs(PROJO, stderr);
    vfprintf(stderr, format, args);
    fprintf(stderr, "%s\n", NORMAL);
    va_end(args);
}

long errors_reported(void)
{
    return reported;
}
