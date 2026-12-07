#include <stdio.h>
#include "grammar.tab.h"
#include "ui/colors.h"

int main(void)
{
    setbuf(stdout, NULL);
    printf("\t\t%sRECONOCEDOR DE EXPRESIONES MATEMÁTICAS%s\n", SCELESTE, NORMAL);

    ParserContext ctx = { .last_result = 0, .is_sub_eval = 0, .nlines = 0 };
    yyparse(&ctx);

    printf("Se han analizado %s%d%s líneas.\n", NVERDE, ctx.nlines, NORMAL);
    return 0;
}
