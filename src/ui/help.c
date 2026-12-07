#include <stdio.h>
#include "ui/help.h"
#include "ui/colors.h"

void print_separator(void)
{
    printf("%s---------------------------------------------------------------------------%s\n", HCELESTE, NORMAL);
}

static void capacidadMaxima(void)
{
    printf("%sCapacidad máxima de la calculadora:%s\n", CCELESTE, NORMAL);
    printf("\tRANGO NUMÉRICO: %s[ 2^63 , -2^63 ]%s\n", NMORADO, NORMAL);
    printf("\tRANGO ROMANO: %s[ -(2^53 - 1) , 2^53 - 1 ] (±9 007 199 254 740 991)%s\n", NMORADO, NORMAL);
    printf("\t(Desde 4000: cada '_' apilado encima de una letra la multiplica por 1 000)\n");
}

static void sistemasNumericos(void)
{
    printf("%sSistemas numéricos soportados (Acotar entre comillas):%s\n", CCELESTE, NORMAL);
    printf("\t%sBIN%s: b\"[0-1]\"   | %sTRN%s: t\"[0-2]\"   | %sCTN%s: c\"[0-3]\"\n", NROJO, NORMAL, NROJO, NORMAL, NROJO, NORMAL);
    printf("\t%sQUI%s: q\"[0-4]\"   | %sSNR%s: x\"[0-5]\"   | %sHEP%s: s\"[0-6]\"\n", NROJO, NORMAL, NROJO, NORMAL, NROJO, NORMAL);
    printf("\t%sOCT%s: o\"[0-7]\"   | %sNNR%s: n\"[0-8]\"   | %sDEC%s: [0-9]\n", NROJO, NORMAL, NROJO, NORMAL, NROJO, NORMAL);
    printf("\t%sHEX%s: h\"[0-9a-f]\"| %sROM%s: r\"[i-y]\"\n", NROJO, NORMAL, NROJO, NORMAL);
    printf("\t%sEjemplo:%s b\"111.11\", H\"FF\", r\"mmmCCXIV\"\n", NAMARILLO, NORMAL);
}

static void funcionesMatematicas(void)
{
    printf("%sFunciones Matemáticas:%s\n", CCELESTE, NORMAL);
    printf("\t%sTrigonométricas:%s sen/sin, cos, tan, sec, csc, ctg\n", NVERDE, NORMAL);
    printf("\t%sInversas:%s asen/asin, acos, atan, atan2(y,x)\n", NVERDE, NORMAL);
    printf("\t%sHiperbólicas:%s senh/sinh, cosh, tanh, asenh, acosh, atanh\n", NVERDE, NORMAL);
    printf("\t%sLog/Exp:%s log/ln, log10, log2, exp\n", NVERDE, NORMAL);
    printf("\t%sOtras:%s sqrt, cbrt, abs, gamma, hypot(x,y), !\n", NVERDE, NORMAL);
    printf("\t%sNota:%s Ahora evaluadas como identificadores: %ssin(x)%s en lugar de\n", NVERDE, NORMAL, NAMARILLO, NORMAL);
    printf("\t      palabras reservadas. Case-insensitive: %sSIN(x)%s = %ssin(x)%s\n", NAMARILLO, NORMAL, NAMARILLO, NORMAL);
}

static void operadoresYAsignaciones(void)
{
    printf("%sOperadores y Variables:%s\n", CCELESTE, NORMAL);
    printf("\t%sBásicos:%s +, -, *, /, %%, ^, !, |, (), ? :\n", NAZUL, NORMAL);
    printf("\t%sFunciones Inline:%s f(x) => {x^2}  (Usar => o ->)\n", NAZUL, NORMAL);
    printf("\t%sComparación:%s ==, !=, <, <=, >, >=\n", NAZUL, NORMAL);
    printf("\t%sLógicos:%s &&, ||, !, XOR, NOR\n", NAZUL, NORMAL);
    printf("\t%sAsignación:%s = , += , -= , *= , /=\n", NAZUL, NORMAL);
    printf("\t%sInc/Dec:%s ++var, --var, var++, var--\n", NAZUL, NORMAL);
    printf("\t%sVariables:%s x = 10, y = b\"1010\"\n", NAZUL, NORMAL);
}

static void controlYCalculo(void)
{
    printf("%sControl de flujo:%s\n", CCELESTE, NORMAL);
    printf("\t%sif / else if:%s if (x < 0) {-1} else if (x == 0) {0} else {1}\n", NAZUL, NORMAL);
    printf("\t%sfor (índice):%s for (i = 0; i < 10; i++) { print(i) }\n", NAZUL, NORMAL);
    printf("\t%sfor (lista):%s for (x in [1, 4, 9]) { s += x }\n", NAZUL, NORMAL);
    printf("\t  El cuerpo puede ocupar varias líneas; la variable conserva su último\n");
    printf("\t  valor. Límite: 1 000 000 vueltas (contando los for anidados).\n");
    printf("%sCálculo (f = nombre de una función de una variable):%s\n", CCELESTE, NORMAL);
    printf("\t%sderiv(f, x)%s: derivada | %sintegral(f, a, b)%s: integral definida\n", NVERDE, NORMAL, NVERDE, NORMAL);
    printf("\t%ssum(f, a, b)%s: f(a) + ... + f(b) | %splot(f, a, b)%s: gráfica ASCII\n", NVERDE, NORMAL, NVERDE, NORMAL);
    printf("\t%sEjemplo:%s cuad(x) => x^2   integral(cuad, 0, 3)   plot(sin, -pi, pi)\n", NAMARILLO, NORMAL);
}

static void comandosEspeciales(void)
{
    printf("%sComandos y Conversiones:%s\n", CCELESTE, NORMAL);
    printf("\t%sexit%s: Salir | %stabla_de_valores%s: Ver variables | %sprintline()%s: Línea divisoria\n", NAMARILLO, NORMAL, NAMARILLO, NORMAL, NAMARILLO, NORMAL);
    printf("\t%sconvertir(n)%s: Muestra 'n' en todas las bases.\n", NAMARILLO, NORMAL);
    printf("\t%scargar(\"archivo.txt\")%s: Ejecuta un archivo como si se tecleara.\n", NAMARILLO, NORMAL);
    printf("\t%sTeclado:%s ← → mover, ↑ ↓ historial (~/.calc_history), Tab completar, Ctrl-C cancelar línea, Ctrl-D salir\n", NAMARILLO, NORMAL);
    printf("\t%sBIN(n), HEX(n), ROM(n), ...%s: Convierte 'n' a la base indicada.\n", NAMARILLO, NORMAL);
}

static void novedades(void)
{
    printf("%sNovedades - v3.3:%s\n", CCELESTE, NORMAL);
    printf("\t%sBucles:%s for (i = 0; i < 5; i++) { ... } y for (x in [1, 4, 9]) { ... }\n", NVERDE, NORMAL);
    printf("\t%sCondicionales:%s if (a) { ... } else if (b) { ... } else { ... }\n", NVERDE, NORMAL);
    printf("\t%sCálculo:%s deriv(f, x), integral(f, a, b), sum(f, a, b), plot(f, a, b)\n", NVERDE, NORMAL);
    printf("\t%sArchivos:%s cargar(\"funciones.txt\")\n", NVERDE, NORMAL);
    printf("\t%sConsola:%s Tab autocompleta, colores, historial en ~/.calc_history\n", NVERDE, NORMAL);
    printf("\t  y errores en español que señalan la columna con ^.\n");
}

void show_help(void)
{
    print_separator();
    printf("\t\t%sAYUDA - RECONOCEDOR DE EXPRESIONES%s\n", SCELESTE, NORMAL);
    print_separator();
    capacidadMaxima();
    print_separator();
    sistemasNumericos();
    print_separator();
    funcionesMatematicas();
    print_separator();
    operadoresYAsignaciones();
    print_separator();
    controlYCalculo();
    print_separator();
    comandosEspeciales();
    print_separator();
    novedades();
    print_separator();
}

