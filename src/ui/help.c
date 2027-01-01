/*
 * Ayuda interna de la calculadora.
 *
 * `help` (o `info`) muestra un resumen con ejemplos y la lista de temas;
 * `help <tema>` muestra el detalle de uno (basta un prefijo: `help op`) y
 * `help todo` todos seguidos. Cada línea cabe en 80 columnas.
 */
#include <ctype.h>
#include <stdio.h>
#include <string.h>
#include <strings.h>
#include "ui/help.h"
#include "ui/colors.h"
#include "math/builtins/math_builtins.h"

#define TITULO(t)         printf("%s%s%s\n", CCELESTE, t, NORMAL)
#define ITEM(k, fmt, ...) do { clave(k); printf(fmt "\n", ##__VA_ARGS__); } while (0)
#define EJ(fmt, ...)      printf("    %s" fmt "%s\n", VERDE, ##__VA_ARGS__, NORMAL)
#define NOTA(fmt, ...)    printf("  " fmt "\n", ##__VA_ARGS__)

void print_separator(void)
{
    printf("%s---------------------------------------------------------------------------%s\n", HCELESTE, NORMAL);
}

/* Escribe la clave de un ITEM en una columna de 18 caracteres visibles
   (printf("%-18s") contaría bytes y desalinearía º, ←, ↑...). */
static void clave(const char *k)
{
    int cols = 0;
    for (const char *p = k; *p; p++)
        if (((unsigned char)*p & 0xC0) != 0x80) cols++;
    printf("  %s%s%s%*s ", NAMARILLO, k, NORMAL, cols < 18 ? 18 - cols : 0, "");
}

/* --- Temas ---------------------------------------------------------------- */

static void tema_bases(void)
{
    TITULO("Números y bases");
    NOTA("Decimales: 12, -3.5, 6.02e23. Constantes: pi, euler.");
    NOTA("Otras bases: prefijo + dígitos entre comillas (admiten parte decimal):");
    ITEM("b\"101.1\"", "binario (2)        t\"212\"   ternario (3)");
    ITEM("c\"321\"", "cuaternario (4)    q\"44\"    quinario (5), también p\"44\"");
    ITEM("x\"55\"", "senario (6)        s\"66\"    heptal (7)");
    ITEM("o\"777\"", "octal (8)          n\"88\"    nonario (9)");
    ITEM("h\"ff\"", "hexadecimal (16)   r\"XIV\"   romano (ver help romanos)");
    NOTA("Prefijo y dígitos no distinguen mayúsculas: H\"FF\" = h\"ff\".");
    TITULO("Conversiones (muestran el valor en otra base)");
    ITEM("convertir(n)", "en todas las bases (también convert, cambio_de_base)");
    ITEM("bin(n)  hex(n) ...", "en una base: bin, trn, ctn, qui/ptl, snr, hep/hpt,");
    NOTA("                     oct, nnr, dec, hex/hxl y rom");
    NOTA("La parte entera debe cumplir |n| < 2^64.");
    EJ("b\"1011\" + h\"FF\"        hex(255)        bin(2.5)");
}

static void tema_romanos(void)
{
    TITULO("Números romanos");
    NOTA("Literales: r\"XIV\", r\"mmxxvi\". Conversión: rom(n).");
    NOTA("Desde 4000, rom(n) usa el vínculo: cada raya '_' apilada encima de");
    NOTA("una letra la multiplica por 1000 (dos rayas: por un millón...).");
    NOTA("Rango de rom(n): |n| <= 2^53 - 1 = 9 007 199 254 740 991 (por encima");
    NOTA("un double ya no distingue enteros consecutivos).");
    NOTA("El 0 se escribe NULLA: rom(0), r\"nulla\".");
    NOTA("Los literales r\"...\" amplían el alfabeto hasta 399 999 999:");
    NOTA("  N=5 000  O=10 000  P=50 000  Q=100 000  R=500 000");
    NOTA("  S=1 000 000  T=5 000 000  U=10^7  W=5*10^7  Y=10^8");
    EJ("rom(4500)       rom(2026)       r\"MMXXVI\" + 1");
}

static void tema_operadores(void)
{
    TITULO("Operadores (de menor a mayor precedencia)");
    ITEM("c ? a : b", "condicional en línea");
    ITEM("||  nor", "o lógico, no-o");
    ITEM("xor", "o exclusivo");
    ITEM("&&", "y lógico");
    ITEM("==  !=", "igual, distinto");
    ITEM("<  <=  >  >=", "comparación");
    ITEM("+  -", "suma, resta");
    ITEM("*  /  %", "producto, cociente, resto");
    ITEM("-x  +x  !x", "signo y negación lógica");
    ITEM("^", "potencia (asocia a la derecha: 2^3^2 = 2^9)");
    ITEM("x!  90º", "factorial (gamma) y grados (º, ° o deg)");
    ITEM("v[i]", "elemento de una lista (ver help listas)");
    ITEM("( ) [ ] |x|", "agrupación y valor absoluto");
    TITULO("Variables");
    ITEM("x = 10", "asignación; también +=  -=  *=  /=");
    ITEM("x++  ++x", "incremento (x-- y --x: decremento)");
    ITEM("ans", "último resultado (solo lectura): 5 + 1, y luego ans * 2");
    NOTA("Una variable sin asignar vale 0. Comentarios: # texto #");
    EJ("r = 2   area = pi * r^2   5!   |-3|   sin(90º)");
}

static void tema_listas(void)
{
    TITULO("Listas de números");
    ITEM("v = [1, 2, 3]", "crea una lista; [] es la lista vacía");
    ITEM("v[0]", "un elemento, contando desde 0");
    ITEM("v[0] = 5", "lo cambia; también +=  -=  *=  /=  ++  --");
    ITEM("len(v)", "cantidad de elementos");
    ITEM("sum(v)  media(v)", "suma y media");
    ITEM("min(v)  max(v)", "el menor y el mayor (también gcd y lcm)");
    ITEM("ordenar(v)", "copia de menor a mayor");
    ITEM("for (x in v)", "recorre sus elementos");
    NOTA("Los operadores y las funciones van elemento a elemento: 2 * v, v^2,");
    NOTA("sqrt(v). Dos listas deben tener la misma longitud.");
    NOTA("Las comparaciones también: min(v == w) es 1 si todos son iguales, y");
    NOTA("sum(v > 2) cuenta los que cumplen. Una lista sola no es condición.");
    NOTA("w = v copia la lista: cambiar w no altera v. Solo contienen números.");
    NOTA("Un número es lo mismo que una lista de uno: [1 + 2] * 3 es 9.");
    EJ("v = [3, 1, 2]     ordenar(v)     [1, 2] + [3, 4]     v[0] + v[1]");
}

static void tema_imaginarios(void)
{
    TITULO("Números complejos (experimental)");
    ITEM("imaginarios(i)", "activa los complejos; i es la unidad imaginaria");
    ITEM("imaginarios(j)", "lo mismo, con otro nombre");
    ITEM("imaginarios()", "los desactiva (es lo normal al empezar)");
    ITEM("3 + 2i", "un complejo; también 3 + 2*i");
    ITEM("re(z)  im(z)", "partes real e imaginaria");
    ITEM("abs(z)  arg(z)", "módulo (o |z|) y ángulo en radianes");
    ITEM("conj(z)", "conjugado");
    NOTA("Operadores: + - * / ^ == !=. Funciones: sqrt, exp, log, sin y cos.");
    NOTA("Activados, sqrt(-1) y (-8)^(1/3) dan un complejo en vez de nan.");
    NOTA("La unidad no se puede asignar, pero en una función, sum(i, ...) o un");
    NOTA("parámetro llamado i sigue siendo una variable.");
    NOTA("Las listas solo contienen números reales.");
    EJ("imaginarios(i)     sqrt(-4)     (1 + 2i) * (3 - i)     exp(i*pi)");
}

static void tema_funciones(void)
{
    TITULO("Funciones predefinidas (sin distinguir mayúsculas)");
    ITEM("Trigonométricas", "sin/sen, cos, tan, sec, csc/cosec, ctg/cot/cotan");
    ITEM("Inversas", "asin/asen, acos, atan, atan2(y, x)  (y arcsen...)");
    ITEM("Hiperbólicas", "sinh/senh, cosh, tanh, asinh/asenh, acosh, atanh");
    ITEM("Log y exp", "log/ln, log10, log2, exp");
    ITEM("Otras", "sqrt, cbrt, abs, gamma, hypot(x, y)");
    ITEM("Redondeo", "floor, ceil, trunc, round(x), round(x, decimales)");
    ITEM("Varios valores", "min(a, b, ...), max, gcd/mcd, lcm/mcm");
    ITEM("Combinatoria", "nCr(n, r), nPr(n, r)");
    ITEM("Azar", "random() en [0, 1), random(a, b) (o aleatorio)");
    NOTA("Los ángulos van en radianes; con º, ° o deg se pasan de grados.");
    TITULO("Funciones de usuario");
    ITEM("f(x) = cuerpo", "define f (también con => o ->). Varios parámetros:");
    NOTA("                     g(x, y) = x^2 + y^2. Se pueden redefinir y ser");
    NOTA("                     recursivas (hasta 128 llamadas anidadas).");
    NOTA("f(x) = 2 redefine f; para comparar, f(x) == 2.");
    NOTA("Si el cuerpo deja llaves abiertas, sigue en las líneas siguientes.");
    NOTA("return expr termina la función con ese valor (ver help control).");
    NOTA("Los parámetros y las variables que crea una función son locales;");
    NOTA("si ya existe una global con ese nombre, la asignación la cambia.");
    NOTA("Límite: 10 000 000 llamadas por línea (variable CALC_MAX_CALLS).");
    EJ("cuad(x) = x^2       cuad(7)");
    EJ("fact(n) = n <= 1 ? 1 : n * fact(n - 1)       fact(10)");
}

static void tema_control(void)
{
    TITULO("Bloques y condicionales");
    ITEM("{ a; b }", "bloque: vale su última expresión (';' o salto de línea)");
    ITEM("if / else", "if (x < 0) { -1 } else if (x == 0) { 0 } else { 1 }");
    NOTA("Solo se ejecuta la rama elegida; un if también es una expresión.");
    TITULO("Bucles");
    ITEM("for (índice)", "for (i = 1; i <= 10; i++) { print(i) }");
    ITEM("for (lista)", "for (x in [1, 4, 9]) { s += sqrt(x) } (ver help listas)");
    NOTA("El cuerpo puede ocupar varias líneas. Un for no muestra resultado:");
    NOTA("use print(...). La variable conserva su último valor.");
    ITEM("break", "termina el for más interno");
    ITEM("continue", "pasa a la vuelta siguiente");
    NOTA("Un for vale lo que su cuerpo en la última vuelta que llegó al final.");
    NOTA("Límite: 1 000 000 vueltas en total (contando los for anidados),");
    NOTA("y 256 for abiertos a la vez.");
    EJ("s = 0   for (i = 1; i <= 100; i++) { s += i }   s");
    EJ("for (i = 2; 1; i++) { if (i^2 > 50) { break }; print(i) }");
    TITULO("En funciones");
    ITEM("return expr", "termina la función (también desde un for) con ese valor");
    NOTA("return sin expresión vale 0. Sin return: la última expresión.");
    EJ("signo(x) => { if (x < 0) { return -1 }; x > 0 }");
}

static void tema_calculo(void)
{
    TITULO("Cálculo (f = nombre de una función, o una expresión en x)");
    ITEM("deriv(f, x)", "derivada en x (diferencias centrales)");
    ITEM("integral(f, a, b)", "integral definida (Simpson adaptativo)");
    ITEM("sum(f, a, b)", "f(a) + f(a+1) + ... + f(b)");
    ITEM("sum(i, a, b, expr)", "suma de expr para i = a, a+1, ..., b");
    ITEM("plot(f, a, b)", "gráfica ASCII en [a, b] con mínimo y máximo");
    NOTA("f puede ser predefinida (sin, exp...), de usuario o una expresión:");
    EJ("deriv(sin, 0)     integral(sin, 0, pi)     plot(cos, -pi, pi)");
    EJ("deriv(x^2, 3)     integral(x*sin(x), 0, 1) plot(x^2 - 1, -2, 2)");
    EJ("sum(i, 1, 10, i^2)");
    EJ("cuad(x) = x^2     sum(cuad, 1, 10)");
    NOTA("Un nombre suelto es la función con ese nombre, si la hay. La variable");
    NOTA("(x, i) solo existe en la expresión, que también ve las demás.");
}

static void tema_comandos(void)
{
    TITULO("Comandos");
    ITEM("print(expr)", "muestra un valor (útil dentro de for y funciones)");
    ITEM("printline()", "línea divisoria");
    ITEM("decimales(n)", "muestra n decimales (0-16); decimales(): automático");
    ITEM("imaginarios(i)", "activa los complejos (ver help imaginarios)");
    ITEM("tabla_de_valores", "lista las variables (o registro_de_valores)");
    ITEM("cargar(\"archivo\")", "ejecuta un archivo como si se tecleara");
    ITEM("help [tema]", "esta ayuda (también info)");
    ITEM("exit", "salir (también close, end o Ctrl-D)");
    NOTA("También se puede ejecutar un archivo entero: calculadora archivo");
    NOTA("y evaluar una sola expresión: calculadora -e '2 + 2'");
}

static void tema_teclado(void)
{
    TITULO("Teclado (en una terminal)");
    ITEM("← →  Ctrl-B/F", "mover el cursor (Ctrl/Alt + flecha: por palabras)");
    ITEM("↑ ↓  Ctrl-P/N", "historial, guardado en ~/.calc_history");
    ITEM("Ctrl-R", "buscar en el historial (otro Ctrl-R: la anterior);");
    NOTA("                     Enter ejecuta, Esc o ← → editan, Ctrl-G cancela");
    ITEM("Inicio  Fin", "ir al inicio o al final (Ctrl-A / Ctrl-E)");
    ITEM("Tab", "autocompletar; con varias opciones, otro Tab las lista");
    ITEM("Ctrl-U  Ctrl-K", "borrar hasta el inicio / hasta el final");
    ITEM("Ctrl-W", "borrar la palabra anterior");
    ITEM("Ctrl-L", "limpiar la pantalla");
    ITEM("Ctrl-C", "cancelar la línea y el bloque, for o función a medias");
    ITEM("Ctrl-D", "salir (con la línea vacía)");
    NOTA("Variables de entorno: CALC_HISTORY (vacía: sin historial) y");
    NOTA("NO_COLOR (sin colores; también calculadora --no-color).");
}

static void tema_novedades(void)
{
    TITULO("Novedades de la v3.6");
    NOTA("- Listas: v = [1, 2, 3], v[0], 2 * v, len, sum, media y ordenar");
    NOTA("  (help listas).");
    NOTA("- Números complejos, experimentales: imaginarios(i) los activa");
    NOTA("  (help imaginarios).");
    NOTA("- Las funciones también se definen con =: f(x) = x^2.");
    NOTA("- bin, ctn, oct y hex escriben todas las cifras de la fracción.");
    NOTA("- rom(0) escribe NULLA en vez de N, que vale 5 000.");
    NOTA("- Con -e, un archivo o la entrada redirigida, el código de salida es 1");
    NOTA("  tras cualquier error mostrado.");
}

static const struct {
    const char *nombre;
    const char *descripcion;
    void (*mostrar)(void);
} TEMAS[] = {
    { "bases",      "números en bases 2-16, literales y conversiones", tema_bases },
    { "romanos",    "números romanos y el vínculo para millares",       tema_romanos },
    { "operadores", "operadores, precedencia y variables",              tema_operadores },
    { "listas",     "listas de números: v = [1, 2, 3], v[0], len(v)",  tema_listas },
    { "imaginarios", "números complejos: 3 + 2i (experimental)",        tema_imaginarios },
    { "funciones",  "funciones predefinidas y de usuario",              tema_funciones },
    { "control",    "bloques, if, for, break, continue y return",              tema_control },
    { "calculo",    "deriv, integral, sum y plot",                      tema_calculo },
    { "comandos",   "print, cargar, tabla_de_valores, exit...",         tema_comandos },
    { "teclado",    "edición de línea, historial y autocompletado",     tema_teclado },
    { "novedades",  "qué hay de nuevo en esta versión",                 tema_novedades },
};
#define NTEMAS (sizeof TEMAS / sizeof *TEMAS)

static void lista_de_temas(void)
{
    TITULO("Temas: help <tema>   (help todo: todos seguidos)");
    for (size_t i = 0; i < NTEMAS; i++)
        printf("  %s%-12s%s %s\n", NAMARILLO, TEMAS[i].nombre, NORMAL, TEMAS[i].descripcion);
}

/* Palabras del lenguaje que llevan a un tema: help for, help bin, help +...
   Entre espacios y en minúsculas. */
static const struct { const char *tema, *palabras; } PALABRAS[] = {
    { "bases", " convertir convert cambio_de_base bin trn ctn ptl qui quin snr hpt hep"
               " oct nnr nnl dec hxl hxd hex pi euler " },
    { "romanos", " rom " },
    { "operadores", " + - * / % ^ ! = += -= *= /= ++ -- == != < <= > >= && || ? : ?: ( ) |"
                    " xor nor deg º ° ans " },
    { "funciones", " => -> " },
    { "listas", " [ ] [] len ordenar media lista " },
    { "imaginarios", " re im conj arg complejos imaginario " },
    { "control", " if else for in break continue return { " },
    { "calculo", " deriv integral sum plot " },
    { "comandos", " print printline tabla_de_valores registro_de_valores cargar decimales"
                  " help info exit close end " },
};

/* Tema en el que se explica `word`, o NULL. Vale también "sin(" o "for(". */
static const char *topic_of_word(const char *word)
{
    char key[40];
    size_t n = 1;
    key[0] = ' ';
    for (; *word && n < sizeof key - 2; word++) {
        if (*word == '(' && n > 1) break;
        key[n++] = (char)tolower((unsigned char)*word);
    }
    key[n] = '\0';
    if (builtin_exists(key + 1)) return "funciones";
    key[n++] = ' ';
    key[n] = '\0';
    for (size_t i = 0; n > 2 && i < sizeof PALABRAS / sizeof *PALABRAS; i++)
        if (strstr(PALABRAS[i].palabras, key)) return PALABRAS[i].tema;
    return NULL;
}

/* --- Puntos de entrada ------------------------------------------------------ */

void show_help(void)
{
    print_separator();
    printf("  %sAYUDA - RECONOCEDOR DE EXPRESIONES MATEMÁTICAS%s\n", SCELESTE, NORMAL);
    print_separator();
    NOTA("Escriba una expresión y pulse Enter para ver su valor. Ejemplos:");
    EJ("2 + 3 * 4          x = 5; x^2          sin(30º)");
    EJ("b\"1011\" + h\"FF\"    rom(4500)           convertir(42)");
    EJ("f(x) = x^2         f(12)               plot(sin, -3, 3)");
    EJ("for (i = 1; i <= 3; i++) { print(i) }");
    print_separator();
    lista_de_temas();
    print_separator();
}

const char *help_topic_name(size_t i)
{
    return i < NTEMAS ? TEMAS[i].nombre : NULL;
}

int show_help_topic(const char *topic)
{
    const char *related = topic_of_word(topic);
    if (related) topic = related;
    size_t len = strlen(topic);
    if (strcasecmp(topic, "todo") == 0 || strcasecmp(topic, "all") == 0) {
        for (size_t i = 0; i < NTEMAS; i++) {
            print_separator();
            TEMAS[i].mostrar();
        }
        print_separator();
        return 1;
    }
    /* Basta un prefijo: "help op" = "help operadores". */
    for (size_t i = 0; len > 0 && i < NTEMAS; i++) {
        if (strncasecmp(topic, TEMAS[i].nombre, len) == 0) {
            print_separator();
            TEMAS[i].mostrar();
            print_separator();
            return 1;
        }
    }
    printf("%sNo hay ayuda sobre '%s'.%s\n", ROJO, topic, NORMAL);
    lista_de_temas();
    return 0;
}
