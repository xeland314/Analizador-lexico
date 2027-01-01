# Reconocedor de expresiones matemáticas

[![CI](https://github.com/xeland314/Analizador-lexico/actions/workflows/ci.yml/badge.svg)](https://github.com/xeland314/Analizador-lexico/actions/workflows/ci.yml)

Calculadora de consola construida con **Flex** y **Bison**, compilada con **Zig**. Reconoce números en 11 sistemas de numeración, convierte entre ellos y ofrece un pequeño lenguaje con variables, funciones, condicionales y bloques.

```
                RECONOCEDOR DE EXPRESIONES MATEMÁTICAS
› hip(a, b) => sqrt(a^2 + b^2)
Función registrada: hip(a,b) => sqrt(a^2 + b^2)
› hip(3, 4)
        >>      5
› rom(4500)
                __
        ROM:    IVD
```

## Introducción

El analizador léxico es el encargado de reconocer y recuperarse de errores en las distintas etapas de compilación, además de ser la primera etapa en el proceso llevado a cabo dentro de un compilador. En el presente informe se explica con profundidad el desarrollo de un reconocedor de sistemas numéricos, destacando la importancia del uso de expresiones regulares para cumplir con los objetivos.

## Objetivos

Construir un reconocedor léxico óptimo que tenga las siguientes capacidades:

- Reconocer valor numérico de distintos sistemas de numeración mediante expresiones regulares.
- Realizar las respectivas conversiones de sistemas numéricos.
- Distinguir operadores aritméticos.
- Distinguir signos de apertura y cierre.
- Reconocer funciones matemáticas.

Implementar una gramática, sin conflictos y basada en niveles de precedencia, capaz de emular las operaciones que realiza una calculadora:

- Resolución y traducción de operaciones básicas.
- Utilizar operaciones con símbolos unarios: ```-1```, ```- -1```, ```-+-1```, etc.
- Manejar funciones trigonométricas e hiperbólicas.
- Manejar operaciones con signos de agrupación: ```()[]{}```

Implementar un sistema para guardar los valores ingresados por consola para volver a utilizarlos, como si se tratará de un lenguaje de programación.

## Descripción del problema / requerimientos

El usuario podrá ingresar uno o más números, tales que pueden pertenecer a los diferentes sistemas numéricos.

Se requiere que el programa reconozca los distintos sistemas numéricos y responda con su correspondiente equivalencia distintas bases. Además, el programa debe distinguir operadores aritméticos y signos de apertura y cierre (paréntesis, corchetes, llaves). Por lo tanto, se plantea el uso de expresiones regulares óptimas para limitar el ingreso de datos, así facilitando el proceso de identificación. Incluso, utilizando dichas expresiones regulares como estructuras de control.

## Números que reconoce

| Sistema Numérico | Letra reconocida | Secuencias válidas | Ejemplos |
|------------:|:------:|:-----------:|:--------:|
|     Binario | (b\|B) | [0-1]       |   b"1111"  |
|    Ternario | (t\|T) | [0-2]       |    T"12"   |
| Cuaternario | (c\|C) | [0-3]       |    c"22"   |
|    Quinario | (q\|Q) o (p\|P) | [0-4]       |   -q"11"   |
|     Senario | (x\|X) | [0-5]       |   x"100"   |
|      Heptal | (s\|S) | [0-6]       |    s"21"   |
|       Octal | (o\|O) | [0-7]       |    o"7"    |
|     Nonario | (n\|N) | [0-8]       |    N"81"   |
|     Decimal |        | [0-9]       |    100     |
| Hexadecimal | (h\|H) | [0-9a-fA-F] |    H"F"    |
|      Romano | (r\|R) |             | r"mmmCCXIV"|

El programa tiene la capacidad de reconocer números en todos los sistemas numéricos descritos en la tabla superior. **No olvide acotar los números entre comillas**.

Además, cabe añadir, es capaz de reconocer números en esas bases con decimales. Por ejemplo: ```b"111.11"``` que corresponde al número ```7.75```.
Al convertir un número con decimales a base 2, 4, 8 o 16 se escriben todas sus cifras, de modo que al ingresar el resultado se recupera el mismo valor: `bin(2^-17)` es `0.00000000000000001`. En las demás bases se escriben hasta 16 cifras tras el punto.
En el caso de los números binarios, no están en complemento a 2. Si un dígito no pertenece a la base (por ejemplo `b"102"`), se informa un error léxico y se descarta la línea.

### Extensión de los números romanos

Los números romanos se representan con las siguientes letras:

|  Letra | Valor  |
|:------:|-------:|
| (i\|I) |    1   |
| (v\|V) |    5   |
| (x\|X) |   10   |
| (l\|L) |   50   |
| (c\|C) |   100  |
| (d\|D) |   500  |
| (m\|M) |  1 000 |

Pero esto solo nos permite representar hasta la cantidad 3 999. Para **ingresar** cantidades mayores por consola (hasta 399 999 999) se usa la siguiente extensión de letras ASCII:

|  Letra |  Valor     | Se imprime como |
|:------:|-----------:|:---------------:|
| (n\|N) |   5 000    | V con 1 raya |
| (o\|O) |   10 000   | X con 1 raya |
| (p\|P) |   50 000   | L con 1 raya |
| (q\|Q) |  100 000   | C con 1 raya |
| (r\|R) |  500 000   | D con 1 raya |
| (s\|S) |  1 000 000 | I con 2 rayas |
| (t\|T) |  5 000 000 | V con 2 rayas |
| (u\|U) | 10 000 000 | X con 2 rayas |
| (w\|W) | 50 000 000 | L con 2 rayas |
| (y\|Y) |100 000 000 | C con 2 rayas |

Al **imprimir**, a partir de 4 000 se usa el [vínculo](https://es.wikipedia.org/wiki/Numeraci%C3%B3n_romana): cada raya `_` apilada sobre una letra la multiplica por 1 000 (una raya: miles; dos: millones; tres: miles de millones; …). Las rayas van en líneas propias encima de las letras, así que se ven en cualquier terminal. Por ejemplo, `rom(2001994000)`:

```
        __
        ___
        _________
ROM:    IIICMXCIV
```

`II` lleva 3 rayas (2 × 10⁹), `I` lleva 2 (1 × 10⁶) y `CMXCIV` lleva 1 (994 × 10³). Por debajo de 4 000 se usa el romano clásico (`MMM`) y el 0 se escribe `NULLA`, que también se puede ingresar como `r"nulla"` (una `N` sola vale 5 000).

**Rango:** `rom(n)` acepta enteros con |n| < 2⁵³, es decir, hasta ±9 007 199 254 740 991 (5 líneas de rayas como máximo). Los valores de la calculadora son `double`, que solo representan todos los enteros de forma exacta hasta 2⁵³; por encima, un mismo valor corresponde a varios enteros (`2^53 + 1` se guarda como `2^53`) y el romano mostraría cifras que no se escribieron, así que se responde `Sin representación.`. La conversión se hace con enteros de 64 bits, igual que la lectura de los literales `r"..."`, que se rechazan con un error léxico si superan ese máximo (con el alfabeto extendido no pasan de 399 999 999).

**Nota:** solo es capaz de representar números romanos enteros. En caso de querer transformar un número con decimales, el programa solo representará la parte entera.

---

## El lenguaje

Cada línea es una expresión (se imprime su resultado), una asignación o un comando. Las palabras reservadas no distinguen mayúsculas.

### Operadores

De menor a mayor precedencia:

| Nivel | Operadores | Asociatividad |
|------:|------------|:-------------:|
| 1 | `c ? a : b` (ternario) | derecha |
| 2 | `\|\|`, `nor` | izquierda |
| 3 | `xor` | izquierda |
| 4 | `&&` | izquierda |
| 5 | `==`, `!=` | izquierda |
| 6 | `<`, `<=`, `>`, `>=` | izquierda |
| 7 | `+`, `-` | izquierda |
| 8 | `*`, `/`, `%` | izquierda |
| 9 | `-x`, `+x`, `!x` (unarios) | — |
| 10 | `^` | derecha |
| 11 | `x!` (factorial), `xº` / `x°` / `x deg` (grados a radianes) | — |
| 12 | `v[i]` (elemento de una lista) | izquierda |

Así, `-2^2 = -4`, `2^3^2 = 512` y `2^3! = 64`. Además: `|x|` (valor absoluto), agrupación con `( )` y `[ ]`, constantes `pi` y `euler`.

### Variables

```
x = 10          # asignación
x += 5          # también -=, *=, /=
x++  ++x  x--  --x
```

Las variables no definidas valen 0. `tabla_de_valores` (o `registro_de_valores`) muestra todas. `ans` guarda el último resultado (solo lectura):

```
123456789012
ans * 2         # 246913578024
```

#### Formato de los resultados

Los enteros menores que 10²¹ se escriben completos; el resto, con 15 cifras significativas y sin ceros de relleno (`1/3` da `0.333333333333333`, `2^70` da `1.18059162071741e+21`). `decimales(n)` (0 a 16) fija el número de decimales de los resultados, `tabla_de_valores` y `dec()`; `decimales()` vuelve al formato por defecto.

### Listas

Una variable también puede guardar una lista de números:

```
v = [1, 2, 3]
v[0]                    # 1: se cuenta desde 0
v[len(v) - 1]           # 3
v[1] = 10               # también +=, -=, *=, /=, ++ y --
[1, 2] + [3, 4]         # [4, 6]
2 * v                   # [2, 20, 6]
sqrt([4, 9])            # [2, 3]
for (x in v) { print(x) }
```

| Función | Resultado |
|---------|-----------|
| `len(v)` | Cantidad de elementos |
| `sum(v)`, `media(v)` | Suma y media; `media(a, b, ...)` también admite varios valores |
| `min(v)`, `max(v)`, `gcd(v)`, `lcm(v)` | De todos los elementos; se pueden mezclar con números: `max(v, 0)` |
| `ordenar(v)` | Copia ordenada de menor a mayor (los `nan`, al final) |

- **Operaciones:** todos los operadores y las funciones de uno o dos argumentos trabajan elemento a elemento. Un número se combina con todos; dos listas deben tener la misma longitud.
- **Comparaciones:** también van por elementos (`[1, 2] == [1, 3]` es `[1, 0]`), y una lista no sirve como condición. Para eso están `min(v == w)` (¿todos?) y `max(v == w)` (¿alguno?); `sum(v > 2)` cuenta los que cumplen.
- **Copias:** `w = v` copia la lista, y pasarla a una función también: cambiar la copia no altera la original.
- **Un número y una lista de un elemento son lo mismo.** Por eso `[ ]` sigue sirviendo para agrupar (`[1 + 2] * 3` es 9), y con `v = [5]` valen `v[0]`, `len(v)` y `for (x in v)`.
- **Elementos:** solo números; no hay listas de listas. La longitud queda fija al crearla: no se puede asignar más allá del final.
- **Errores:** un índice que no es entero o está fuera de rango, o dos longitudes distintas, dan un mensaje y `nan`.

Si defines una función llamada `len`, `media`, `ordenar` o `sum`, se usa la tuya.

### Números complejos (experimental)

Están desactivados hasta que se elige un nombre para la unidad imaginaria:

```
imaginarios(i)          # o imaginarios(j), o el nombre que se quiera
sqrt(-4)                # 2i
(1 + 2i) * (3 - i)      # 5 + 5i
z = exp(i * pi / 4)     # 0.707106781186548 + 0.707106781186547i
abs(z)                  # 1
imaginarios()           # los desactiva
```

- **Operaciones:** `+ - * / ^ == !=`, el signo y `|z|`; las funciones `sqrt`, `exp`, `log`, `sin`, `cos` y `abs`, y además `re(z)`, `im(z)`, `conj(z)` y `arg(z)`. Lo demás (`<`, `%`, `min`, listas, `bin`...) da un error con un complejo.
- **Resultados que dejan de ser `nan`:** activados, `sqrt(-1)`, `log(-1)` y `(-8)^(1/3)` dan un complejo (el valor principal). Las otras funciones (`asin(2)`) y las listas (`sqrt([-1, 4])`) siguen dando `nan`.
- **El nombre elegido es de solo lectura**: `for (i = 0; ...)` da un error fuera de una función. Una variable `i` que ya existiera reaparece al desactivarlos.
- **Dentro de una función** se puede asignar: crea una variable local, así que los parámetros y los `for` con `i` funcionan igual. Tampoco cambia `sum(i, 1, n, ...)`. Pero si una función lee una `i` global, con los complejos activados leerá la unidad.
- **Al mostrarlos**, una parte menor que 10⁻¹⁵ veces la otra se escribe como 0: `exp(i * pi)` es `-1 + 0i`, porque `pi` no es exacto. Sigue siendo un complejo.
- Desactivarlos no cambia los complejos ya guardados en variables.

### Funciones

Predefinidas (sin distinguir mayúsculas): `sin/sen`, `cos`, `tan`, `sec`, `csc/cosec`, `ctg/cot/cotan`, `asin/asen/arcsen`, `acos/arccos`, `atan/arctan`, `atan2(y, x)`, `sinh/senh`, `cosh`, `tanh`, `asinh/asenh`, `acosh`, `atanh`, `sqrt`, `cbrt`, `exp`, `log/ln`, `log10`, `log2`, `abs`, `gamma`, `hypot(x, y)`, `floor`, `ceil`, `trunc`, `round(x)` y `round(x, n)` (`redondear`), `min` y `max` (varios valores), `gcd/mcd`, `lcm/mcm`, `nCr`, `nPr`, `random()` y `random(a, b)` (`aleatorio`). Una predefinida tiene prioridad sobre una de usuario con el mismo nombre y número de argumentos; al definirla se avisa.

Definidas por el usuario, con `=`, `=>` o `->` (las tres hacen lo mismo) y hasta 10 parámetros:

```
cuad(x) = x * x
hip(a, b) -> sqrt(cuad(a) + cuad(b))
fact(n) => n <= 1 ? 1 : n * fact(n - 1)
```

Los parámetros y las variables nuevas que se asignan dentro de la función son locales; si ya existe una global con ese nombre, la asignación la modifica. Una función no ve las locales de quien la llama, y **no puede crear variables globales**: hay que asignarlas antes, fuera de ella. Se admite recursión hasta 128 niveles y hasta 10 000 000 de llamadas a funciones de usuario por línea (se cambia con la variable de entorno `CALC_MAX_CALLS`). Si el nombre es una variable y no una función, `k(3)` es la multiplicación `k * 3`. El cuerpo puede ocupar varias líneas (si quedan llaves abiertas se sigue leyendo hasta cerrarlas) y no tiene límite de longitud.

Una función vale lo que su última expresión. `return expr` la termina antes con ese valor, también desde un `for`, por anidado que esté; `return` a secas vale 0:

```
signo(x) => { if (x < 0) { return -1 }; x > 0 }
divisor(n) => {
  for (d = 2; d * d <= n; d++) { if (n % d == 0) { return d } }
  n
}
divisor(91)              # 7
```

#### Funciones de orden superior

Su primer argumento, `f`, es el **nombre** de una función de una variable (de usuario o predefinida) o una **expresión** en `x`:

| Función | Resultado |
|---------|-----------|
| `deriv(f, x)` | Derivada f'(x) por diferencias centradas de 5 puntos (error ~1e-10) |
| `integral(f, a, b)` | Integral de `a` a `b` por Simpson adaptativo (tolerancia 1e-10; `a > b` cambia el signo) |
| `sum(f, a, b)` | Suma de f(i) para los enteros i de `a` a `b` (0 si `a > b`; como mucho 10⁶ términos, y límites menores que 2⁵³) |
| `sum(i, a, b, expr)` | Suma de `expr` para los enteros i de `a` a `b`, con la variable que se elija |
| `plot(f, a, b)` | Comando: dibuja f en [a, b] con ASCII (60 × 20, ejes, rango vertical automático, mínimo y máximo); los puntos NaN/inf se omiten |

```
cuad(x) => x^2
deriv(cuad, 3)          # 6
integral(sin, 0, pi)    # 2
sum(cuad, 1, 10)        # 385
plot(sin, -pi, pi)

deriv(x^2, 3)           # 6
integral(x * sin(x), 0, pi)
sum(i, 1, 10, i^2)      # 385
plot(x^2 - 1, -2, 2)
area(r) => integral(2 * pi * r * x, 0, 1)
integral(sum(i, 1, 3, i*x), 0, 1)     # 3
```

- **Nombre o expresión:** un nombre suelto es la función con ese nombre. Si no hay ninguna, `x`, las constantes y las variables que existen valen como expresión (`plot(x, 0, 1)` es la recta y = x), y cualquier otro nombre es un error, para que una errata no pase por la función 0. Entre paréntesis siempre es una expresión: `integral((k), 0, 1)`.
- **Variables:** la expresión ve las mismas que la línea o la función donde está escrita. La suya (`x`, o la que se elija en `sum`) tapa a cualquier otra con ese nombre y desaparece al terminar; los límites `a` y `b` se calculan fuera, sin ella. Las variables nuevas que se asignen en un bloque `{ ... }` solo duran una evaluación; si ya existía una, se modifica, como en las funciones.
- **Qué cabe en ella:** cualquier expresión, también con comas, otras sumas o integrales y bloques de varias líneas. Una asignación o un comando sueltos no son expresiones, y `break` y `return` no pueden salir de ella: son un error.
- **Errores:** se comprueba una vez antes de empezar, así que un error de sintaxis da un solo mensaje y deja la línea sin efecto. En una rama no elegida no se evalúa ni se comprueba.
- **Límites:** cada evaluación cuenta como una llamada en los límites de llamadas por línea y de 128 niveles.

Si `f` no es una función de una variable, o faltan argumentos, el resultado es `nan` con un mensaje. Los extremos de `integral` deben tener valor finito (`integral(log, 0, 1)` da `nan`).

### Bloques y condicionales

Un bloque `{ ... }` separa sentencias con `;` o saltos de línea y vale lo que su última sentencia:

```
{ base = 3; altura = 4; base * altura / 2 }
if (x > 10) { x * 2 } else { 0 }
```

Las condiciones se encadenan con `else if`, como en C:

```
if (x < 0) { -1 } else if (x == 0) { 0 } else { 1 }
```

Un `if` sin `else` vale 0 si la condición es falsa. La rama no elegida de un `if` o de `?:` no ejecuta asignaciones, `++`/`--`, llamadas a funciones, bucles ni comandos.

Dentro de un bloque también se pueden usar comandos (`print(x)`, `printline()`, `bin(n)`, `plot(...)`, `cargar(...)`, `for`...). `print` muestra su valor siempre, también dentro de funciones y bucles.

### Bucles

Hay un único bucle, `for`, con dos formas:

```
# Índice, al estilo C: inicialización; condición; paso
s = 0
for (i = 1; i <= 10; i++) { s += i }      # s = 55
for (i = 10; i > 0; i -= 3) { print(i) }

# Elementos de una lista
for (x in [1, 4, 9, sqrt(2)]) { print(x^2) }
for (x in 2 * v) { print(x) }
```

- El cuerpo va siempre entre llaves y puede ocupar varias líneas (en modo interactivo se sigue leyendo hasta la `}` que lo cierra).
- Cualquier parte de la cabecera clásica puede ir vacía; sin condición, el bucle solo termina por el límite de iteraciones.
- Tras `in` va cualquier expresión que dé una [lista](#listas). Se evalúa una vez, antes de la primera vuelta (cambiar la lista en el cuerpo no altera las vueltas); `[]` da cero vueltas.
- La variable del bucle es una variable normal: después del `for` conserva su último valor (`i` vale 11 tras el primer ejemplo).
- Un `for` es una sentencia: no muestra nada por sí mismo (usa `print`) y, dentro de un bloque, vale lo que valió su cuerpo en la última vuelta que llegó al final (0 si no hubo ninguna): las que cortan `break` o `continue` no cuentan.
- `break` termina el `for` más interno (sin ejecutar el paso) y `continue` pasa a la vuelta siguiente:

  ```
  for (i = 2; 1; i++) { if (i^2 > 50) { break }; print(i) }          # 2 ... 7
  for (i = 1; i <= 9; i++) { if (i % 3 == 0) { continue }; print(i) }
  ```
- Se pueden anidar y usar dentro de funciones (`suma(n) => { t = 0; for (k = 1; k <= n; k++) { t += k }; t }`).
- Límite de seguridad: 1 000 000 vueltas en total por cada `for` de primer nivel, contando las de los `for` anidados, y 256 `for` abiertos a la vez (también los de las funciones llamadas). Al superarlo, o ante un error de sintaxis en el cuerpo, el bucle (y los que lo contienen) se detiene con un mensaje.

#### `break`, `continue` y `return`

- Nada de lo que queda del cuerpo tras el salto tiene efecto, ni siquiera en la misma expresión (`t = { return 5 }` no asigna `t`), pero sí se analiza: un error de sintaxis posterior se detecta igual.
- Son sentencias: dentro de una expresión van entre llaves (`x > 3 ? { break } : 0`). En una rama no elegida no hacen nada.
- Fuera de su sitio (`break` y `continue` fuera del cuerpo de un `for`, `return` fuera de una función, también en un archivo cargado) dan un error y esa línea queda sin efecto. Un `break` dentro de una función no alcanza al `for` de quien la llama: es un error de esa función, que da `nan`.
- La cabecera de un `for` no es parte de su cuerpo: ahí solo vale `return`.

### Comandos

| Comando | Acción |
|---------|--------|
| `convertir(n)` / `convert(n)` / `cambio_de_base(n)` | Muestra `n` en todas las bases |
| `bin(n)`, `trn(n)`, `ctn(n)`, `qui(n)`/`ptl(n)`, `snr(n)`, `hep(n)`/`hpt(n)`, `oct(n)`, `nnr(n)`, `dec(n)`, `hex(n)`/`hxd(n)`, `rom(n)` | Muestra `n` en una base |
| `print(expr)` | Imprime el valor de una expresión |
| `cargar("archivo")` | Ejecuta un archivo línea a línea, como si se tecleara (ver abajo) |
| `plot(f, a, b)` | Gráfica ASCII de `f` (función o expresión en `x`) en [a, b] |
| `printline()` | Línea divisoria |
| `tabla_de_valores` | Lista las variables |
| `imaginarios(i)` / `imaginarios()` | Activa los [números complejos](#números-complejos-experimental), con `i` como unidad / los desactiva |
| `decimales(n)` / `decimales()` | Fija los decimales de salida (0-16) / vuelve al formato por defecto |
| `help` / `info` | Resumen con ejemplos y lista de temas |
| `help <tema>` | Ayuda de un tema: `bases`, `romanos`, `operadores`, `listas`, `imaginarios`, `funciones`, `control`, `calculo`, `comandos`, `teclado`, `novedades` (basta un prefijo: `help op`); `help todo` los muestra todos; también admite palabras del lenguaje: `help for`, `help bin`, `help sin`, `help +` |
| `exit` / `close` / `end` | Termina (también `Ctrl-D`) |

Los comentarios van entre almohadillas: `# esto es un comentario #`, en cualquier parte de una línea. Si una línea tiene un error, se informa y se continúa con la siguiente; esa línea no muestra ningún resultado ni hace su asignación (`x = 1 ++ 2` deja `x` como estaba), aunque sí se conservan los efectos ya completados, como los de `{ a = 1; 1 ++ 2 }` o `x++ 2`. La última línea se evalúa aunque no acabe en salto de línea.

`cargar("funciones.txt")` ejecuta el archivo (ruta relativa al directorio actual) como si se escribiera en la sesión: las definiciones y variables quedan disponibles y los resultados de sus líneas se muestran igual que al teclearlos. Un archivo inexistente (o que no es un archivo normal) da un mensaje de error; un `cargar` del mismo archivo dentro de sí mismo (directa o indirectamente) se rechaza, y como mucho se anidan 16 archivos. Un `exit` dentro del archivo termina solo la carga.

## Estructura del proyecto

```
├── build.zig                 # Genera parser/lexer con bison y flex y compila todo
├── Makefile                  # Atajos: make, make run, make test, make wasm
├── src/
│   ├── main.c
│   ├── language/
│   │   ├── grammar.y         # Gramática LALR(1) sin conflictos
│   │   └── lexer.l           # Analizador léxico
│   ├── core/
│   │   ├── context.h         # ParserContext y ArgList
│   │   ├── value.c/.h        # Un valor: número o lista (referencias contadas)
│   │   ├── functions.c/.h    # Funciones de usuario y yyparse anidado (source_eval)
│   │   ├── control.c/.h      # for y cargar(): vuelven a analizar texto capturado
│   │   ├── text.c/.h         # Recortes del texto capturado
│   │   └── symbols.zig/.h    # Tabla de símbolos (Zig, exportada a C)
│   ├── math/
│   │   ├── operators/        # apply_operator(): toda la aritmética binaria
│   │   ├── builtins/         # sin, cos, sqrt, ... (tabla de alias)
│   │   ├── complex/          # Números complejos: imaginarios(i)
│   │   ├── lists/            # len, ordenar, media... y las de builtins sobre listas
│   │   ├── calculus/         # deriv, integral, sum y plot
│   │   ├── base_conversion/  # Literales b"..", h"..", ... y conversiones
│   │   └── romans/           # Romanos con rayas apiladas (vínculo)
│   └── ui/
│       ├── line_editor.zig   # Edición de línea: flechas, historial, atajos
│       ├── char_width.zig    # Columnas que ocupa cada carácter
│       ├── help.c/.h         # Texto de ayuda
│       ├── format.c/.h       # Formato de los números de salida
│       ├── report.c/.h       # Mensajes de error (los cuenta para el código de salida)
│       └── colors.c/.h       # Colores ANSI (NO_COLOR, --no-color)
├── tests/
│   ├── main.zig              # Punto de entrada de `zig build test`
│   ├── parser_test.zig       # Aritmética, precedencia, variables, funciones
│   ├── language_test.zig     # Comandos, errores, bloques, if, recursión
│   ├── modules_test.zig      # Operadores, builtins, bases, romanos, símbolos
│   ├── editor_test.zig       # Editor de línea, tecla por tecla
│   ├── terminal.zig          # Emulador de terminal para comprobar lo que pinta
│   ├── fuzz_test.zig         # Fuzzing del parser y regresiones encontradas
│   ├── cli/                  # Pruebas del ejecutable compilado (make test-cli)
│   └── sanitize/             # ASan/UBSan: casos (make sanitize) y fuzzer (make fuzz-asan)
├── examples/                 # entrada.txt y su salida
├── formal/                   # Demostraciones en Lean 4: romanos, bases, editor, listas y texto
├── packaging/                # instalador Linux, página de manual y .desktop
└── docs/imgs/
```

### Gramática sin conflictos

La gramática es LALR(1) puro (`%expect 0`, sin GLR). Para lograrlo se reutilizan reglas en lugar de escribir una por operador:

- El lexer agrupa los operadores de un mismo nivel de precedencia en un solo token y pasa el operador concreto en `yylval`: `ADDOP` (`+ -`), `MULOP` (`* / %`), `RELOP` (`< <= > >=`), `EQOP` (`== !=`), `OROP` (`|| nor`), `ASSIGN` (`= += -= *= /=`), `INCDEC` (`++ --`). Cada nivel es **una** regla y toda la aritmética está en `apply_operator()`.
- `ADDOP` sirve también como signo unario.
- Las conversiones (`bin`, `hex`, `rom`, `convertir`, ...) son un único token `CONV` que lleva la base.
- La definición `f(a, b) = cuerpo` (o con `=>` o `->`) la reconoce entera el lexer (token `FUNCDEF`), lo que elimina el conflicto entre definir y llamar a una función.
- `{ ... }` es siempre un bloque (`;` o salto de línea separan sentencias).
- Las ramas no elegidas de `if`/`?:` se analizan sin efectos (`ctx->skip`), por lo que la recursión termina.
- `break`, `continue` y `return` dejan un salto pendiente en `ctx->jump`, que anula igual lo que queda del cuerpo; `loop_run` o `call_user_function` lo atienden cuando acaba el `yyparse` anidado. Va aparte de `skip` porque este se suma y resta por parejas al abrir y cerrar cada rama.
- `%define parse.lac full`: comprueba que el siguiente token encaja antes de aplicar las reducciones por defecto. Sin ello, `1 ++ 2` mostraría `1` y `x = 1 ++ 2` asignaría `x` antes de dar el error.
- El parser es reentrante (`%define api.pure full`): llamar a una función de usuario evalúa su cuerpo con una nueva llamada a `yyparse`.
- Como se evalúa al reducir, un bucle no puede volver atrás en la entrada: el lexer captura el `for` entero como texto (token `FOR`, contando paréntesis y llaves, aunque ocupe varias líneas) y `control.c` lo vuelve a analizar en cada vuelta con un `yyparse` anidado. Igual `cargar("...")` (token `LOAD`), la cabecera `deriv(f,` / `plot(x^2 - 1,` (tokens `HOF` y `PLOT`), que lleva el nombre de la función o la expresión en lugar de su valor, y la llamada `sum(i, 1, n, expr)` completa (token `SUM`). El lexer las distingue contando comas fuera de paréntesis; lo que no es una de ellas (`sum(2)` con `sum` como variable) lo devuelve a la entrada y se analiza como un identificador normal.
- `v[i]` se lee junto con el nombre (`ID '[' Expr ']'`), para que el mismo comienzo sirva para leer el elemento y para asignarlo.
- `else if` no necesita precedencias: un `if` solo va seguido de `else` cuando su rama es un bloque, nunca una expresión, así que no hay *dangling else*.

Como `++` y `--` son incremento y decremento, `---1` es un error: hay que separar los signos (`- - -1`).

### Zig

`zig build` actúa como compilador de C, ejecuta bison y flex y permite compilar a WASM. Además hay dos módulos escritos en Zig y exportados con ABI de C:

- `src/core/symbols.zig`: tabla de símbolos y de funciones con `StringHashMap`.
- `src/ui/line_editor.zig`: editor de línea en modo raw (termios), conectado al lexer mediante `YY_INPUT`.

## Ejecución y Compilación

```bash
make            # o: zig build          -> zig-out/bin/calculadora
make run        # o: zig build run
make test       # o: zig build test
make test-cli   # prueba el ejecutable: ejemplo, opciones y códigos de salida
make fuzz       # o: zig build test --fuzz -Doptimize=ReleaseSafe
make sanitize   # parser + módulos C con gcc -fsanitize=address,undefined
make fuzz-asan  # entradas aleatorias con ASan y UBSan (clang con libFuzzer)
make wasm       # o: zig build -Doptimize=ReleaseSmall -Dtarget=wasm32-wasi
make example    # ejecuta examples/entrada.txt y regenera examples/salida.txt
make install    # instalador para Linux (ver abajo); PREFIX=~/.local sin sudo
make uninstall  # desinstala lo que instaló make install
```

Bison y flex se ejecutan automáticamente desde `build.zig`; sus archivos generados quedan en `.zig-cache/`. La ruta de Zig del Makefile se puede cambiar con `make ZIG=zig`.

### Opciones

```bash
calculadora                          # consola interactiva (o < archivo)
calculadora -e 'sqrt(2) * 3'         # muestra solo el resultado, para scripts
calculadora funciones.txt -e 'f(3)'  # ejecuta el archivo y luego la expresión
calculadora --version                # también --help y --no-color
```

El código de salida es 1 si un archivo, un `-e` o la entrada redirigida (`< archivo` o una tubería) mostró algún error (de sintaxis, un `for` detenido, listas de distinta longitud, un archivo que no se pudo leer…) y 2 si las opciones no son válidas. Un resultado `inf` o `nan` sin mensaje, como el de `1/0`, no es un error. En la consola interactiva es 0 aunque haya habido errores. En WASM no hay opciones y el código es siempre 0.

La versión sale de la etiqueta al publicar un release (`zig build -Dversion=X.Y`); en otro caso es la de desarrollo, definida en `build.zig`.

### Instalación en Linux

`packaging/install.sh` (o `make install`) compila en ReleaseSafe e instala:

- el ejecutable `calculadora` en `bin/`,
- la página de manual (`man calculadora`),
- una entrada de menú que la abre en una terminal (`share/applications/calculadora.desktop`),
- el README, la licencia y el ejemplo en `share/doc/calculadora/`, junto con un manifiesto para desinstalar.

```bash
packaging/install.sh                 # en /usr/local (pide la contraseña)
packaging/install.sh --user          # en ~/.local, sin permisos de administrador
packaging/install.sh --prefix /opt/calc
packaging/install.sh --binary ./calculadora   # usa un binario ya compilado (p. ej. de un release)
packaging/install.sh --uninstall     # con el mismo prefijo que al instalar
```

Los `.tar.gz` de Linux de los releases (desde la v3.5) incluyen el instalador: al ejecutar `packaging/install.sh` desde la carpeta descomprimida se instala el binario que trae, sin compilar.

Si el destino requiere permisos de administrador, la contraseña se pide en una ventana gráfica (`sudo -A` con el askpass de LXQt, `ssh-askpass` o `pkexec`) y, sin entorno gráfico, en la terminal. Todos los archivos se copian en una sola operación, así que solo se pide una vez.

### Fuzzing y sanitizers

- `make fuzz` lanza el fuzzer de Zig sobre `tests/fuzz_test.zig`, que pasa bytes arbitrarios al parser (terminados en `exit`). No termina solo: muestra una interfaz web con la cobertura y se detiene con `Ctrl-C`. Usa `ReleaseSafe` porque en Debug el backend propio de Zig 0.15 no instrumenta la cobertura. Con `make test` el mismo test solo recorre su corpus.
- `make sanitize` compila el parser, el lexer y los módulos C con `gcc -fsanitize=address,undefined,float-cast-overflow` (la tabla de símbolos de Zig se enlaza como objeto) y los ejecuta sobre `examples/entrada.txt` y `tests/sanitize/casos/*.txt`: fugas de memoria, accesos inválidos y comportamiento indefinido abortan con un informe. También acepta archivos propios: `tests/sanitize/run.sh archivo.txt`.
- `make fuzz-asan` busca fallos nuevos durante un minuto (`SECONDS_MAX=600` para más) con libFuzzer, ASan y UBSan; necesita `clang`. Genera texto arbitrario, piezas sueltas del lenguaje y programas que siguen la gramática con saltos y errores en medio de las expresiones. Tras cada entrada comprueba que no se ha perdido memoria, que las variables son válidas y que la calculadora sigue calculando bien. Lo que falla queda en `zig-out/sanitize/` y se repite con `tests/sanitize/fuzz.sh zig-out/sanitize/crash-...`.

### Demostraciones

[`formal/`](formal/README.md) contiene demostraciones en Lean 4 de la ida y vuelta de los números romanos y de los cambios de base, de que el editor de línea mantiene el texto y el cursor en un estado válido, de que las listas compartidas se comportan como copias y no dejan fugas de memoria, y de que los `for` y las llamadas a `sum` se cortan en partes por donde deben. Se comprueban con `cd formal && lake build`; no hacen falta para compilar la calculadora.

### Edición de línea

En una terminal (Linux, macOS, BSD) la calculadora incluye un editor de línea propio (`src/ui/line_editor.zig`, sin dependencias):

| Tecla | Acción |
|-------|--------|
| `←` `→` (`Ctrl-B` `Ctrl-F`) | Mover el cursor |
| `Ctrl/Alt + ←` `→` (`Alt-B` `Alt-F`) | Mover por palabras |
| `↑` `↓` (`Ctrl-P` `Ctrl-N`) | Historial (se conserva entre sesiones) |
| `Ctrl-R` | Buscar en el historial (otro `Ctrl-R`: la anterior; `Ctrl-G` o `Ctrl-C`: cancelar) |
| `Inicio` `Fin` (`Ctrl-A` `Ctrl-E`) | Ir al inicio o al final |
| `Retroceso` `Supr` | Borrar un carácter |
| `Ctrl-U` / `Ctrl-K` / `Ctrl-W` | Borrar hasta el inicio / hasta el final / la palabra anterior |
| `Tab` | Autocompletar variables, funciones y palabras reservadas |
| `Ctrl-L` | Limpiar la pantalla |
| `Ctrl-C` | Cancelar la línea actual y, si lo hay, el bloque, `for` o función a medias |
| `Ctrl-D` | Terminar (con la línea vacía) |

Además:

- **Líneas largas:** una línea que no cabe en el ancho de la terminal ocupa varias filas y se edita en cualquiera de ellas, también tras cambiar el tamaño de la ventana. Los caracteres CJK y los emoji cuentan como dos columnas.
- **Búsqueda en el historial:** `Ctrl-R` muestra la línea más reciente que contiene lo que se va escribiendo, sin distinguir mayúsculas. `Retroceso` acorta la búsqueda, `Enter` ejecuta la línea encontrada y `Esc`, las flechas o cualquier otra tecla de edición la dejan lista para cambiarla.
- **Autocompletado:** `Tab` completa el nombre que hay antes del cursor con las palabras reservadas, las funciones predefinidas (con todos sus alias: `sen`, `arcsen`...), las variables y las funciones definidas en la sesión. Si solo hay un candidato se completa entero, y a las funciones se les añade `(`; si hay varios se completa la parte común y, con otro `Tab`, se listan.
- **Colores mientras se escribe:** números, operadores, palabras reservadas, llamadas a funciones, literales con base (`b"101"`, `r"XIV"`) y comentarios. Se desactivan con `TERM=dumb`; con `NO_COLOR` o `--no-color` se quitan todos los colores, también los de los resultados.
- **Historial persistente:** se guarda en `~/.calc_history` (o en la ruta de `CALC_HISTORY`; si está vacía, no se guarda). Se cargan las últimas 256 líneas y el archivo se compacta solo cuando crece demasiado.
- **Errores con columna:** un error de sintaxis señala con `^` el punto exacto. En la terminal aparece bajo la línea recién escrita; leyendo de un archivo, o dentro del cuerpo de una función, se repite la línea:

```text
>> Error de sintaxis: no se esperaba operador * / %
   2 + * 3
       ^
```

Si la entrada viene de un archivo o tubería (`< entrada.txt`), o en WASM y Windows (cuya consola ya trae historial), se lee tal cual.

### Requisitos

* **Bison 3.x** y **Flex 2.6** en el `PATH`.
* **Zig 0.15.2** o superior.

### Integración continua / Descargas

Cada push y pull request a `main` ejecuta en GitHub Actions la compilación y los tests en Linux y macOS, las pruebas del ejecutable (también del enlazado con musl, el que se publica), ASan/UBSan y la compilación cruzada a `wasm32-wasi`, Windows, macOS y Linux ARM. Los binarios de Windows y ARM se ejecutan después en esos sistemas ([`ci.yml`](.github/workflows/ci.yml)).

Al publicar una etiqueta `v*` se generan binarios listos para usar en la página de [Releases](https://github.com/xeland314/Analizador-lexico/releases) ([`release.yml`](.github/workflows/release.yml)): Linux (x86_64 y aarch64, estáticos), Windows x86_64 (`.zip`), macOS (x86_64 y aarch64) y `calculadora.wasm` para WASI (por ejemplo `wasmtime calculadora-vX.Y.Z-wasm32-wasi.wasm`), junto con `SHA256SUMS.txt`.

## Ejemplos de uso

```
› y = 10
› x = y++ + 5
› x
        >>      15
› y
        >>      11
› if (x > 10) { z = x * 2; z + 1 } else { 0 }
        >>      31
› sen(90º) + h"FF" - b"101.1"
        >>      250.5
› fact(n) => n <= 1 ? 1 : n * fact(n - 1)
Función registrada: fact(n) => n <= 1 ? 1 : n * fact(n - 1)
› fact(5)
        >>      120
› convert(255)
        BIN:    11111111
        TER:    100110
        CUA:    3333
        QUI:    2010
        SEN:    1103
        HEP:    513
        OCT:    377
        NON:    313
        DEC:    255
        HEX:    FF
        ROM:    CCLV
› exit
Se han analizado 9 líneas.
```

## Ejemplo de ejecución por archivo

[`examples/entrada.txt`](examples/entrada.txt) mezcla bases, funciones y comentarios:

```
literalA = -+-cbrt([(100/o"12"/b"101")^r"Ii"]*-h"2")
literalB = (cos([log(10000)]/o"4"-h"1")*r"C")^(b"0.10")/r"V"
literalC = sqrt({ln(r"i")+sen(o"132"º)+ln(euler)}*b"1000")/2
resultado_final = literalA + literalB + literalC
tabla_de_valores
convertir(literalA)
...
```

Se ejecuta con `make example` o `./zig-out/bin/calculadora < examples/entrada.txt > examples/salida.txt`, y produce [`examples/salida.txt`](examples/salida.txt):

```
--- Tabla de Símbolos ---
resultado_final = 1.02957670928772
literalC = 2
literalA = -2
literalB = 1.02957670928772
        BIN:    -10
        TER:    -2
        ...
        ROM:    -II
```

<details>
<summary>Capturas de la versión original</summary>
<p align="center">
  <img src="docs/imgs/Captura1.png" width="500" title="entrada.txt">
  <img src="docs/imgs/Captura2.png" width="500" title="salida.txt">
</p>
</details>

---

## Changelog

### v3.6.1 — Cierres y bloqueos con entradas extremas

- Corregido: un error de sintaxis más allá del byte 1024 de una línea leía fuera de la memoria reservada, y con líneas muy largas la calculadora se cerraba. Ahora se muestra el trozo que rodea al error.
- Corregido: `sum` no terminaba nunca con límites de 2^53 en adelante (`sum(sqrt, 1e17, 1e17)`). Ahora es un error.
- Corregido: con unos mil `for` anidados la calculadora se cerraba. El máximo es 256, contando los de las funciones llamadas.
- `make fuzz-asan`: entradas aleatorias con ASan y UBSan que comprueban también la memoria perdida y que un error no deja nada a medias.

### v3.6 — Listas, números complejos y funciones con =

- Listas como valores: `v = [1, 2, 3]`, `v[0]`, `v[0] = 5`, operaciones y funciones elemento a elemento, `for (x in v)`, y las funciones `len`, `sum(v)`, `media` y `ordenar`; `min`, `max`, `gcd` y `lcm` aceptan listas. Ver [Listas](#listas).
- Las funciones también se definen con `=`: `f(x, y) = x + y`. `f(x) == 2` sigue siendo una comparación. Definir una función con el nombre de una palabra reservada (`if(x) => 3`) da ahora un error; antes se aceptaba, pero no se podía llamar.
- Números complejos, experimentales: `imaginarios(i)` los activa. Ver [Números complejos](#números-complejos-experimental). Las funciones nuevas `re`, `im`, `conj` y `arg` ceden el sitio a las de usuario con el mismo nombre.
- Con la entrada redirigida (`calculadora < archivo` o una tubería), el código de salida es 1 si se mostró algún error; antes era siempre 0. En la terminal sigue siendo 0.
- Con `-e` o un archivo, el código de salida es 1 tras cualquier error mostrado. Antes era 0 si el error estaba dentro de un `for`, de una función o de un archivo de `cargar`, o si no era de sintaxis.
- Los comentarios cuentan como espacios también dentro de un `for` y en `deriv`, `integral`, `sum` y `plot`: `deriv(f # nota #, 3)` valía 0, y un cuerpo o una condición con solo un comentario daba error o ninguna vuelta.
- `cargar("ruta")` dentro de un `for` o de una función admite rutas con `{`, `}` o `#`.
- `for (x in [1, 2) { ... }` da un error de sintaxis; antes no hacía nada ni avisaba.
- Editor de línea: con la línea o la búsqueda llenas, o con una línea del historial demasiado larga, ya no queda un carácter UTF-8 partido. Los bytes que no forman un carácter se descartan.
- `bin`, `ctn`, `oct` y `hex` escriben todas las cifras de la parte fraccionaria en vez de cortar en 16: lo impreso vuelve a dar el mismo número.
- `rom(0)` escribe `NULLA` en vez de `N`, que en un literal vale 5 000, y `r"nulla"` vale 0.
- CI: demostraciones en Lean 4 (`formal/`) de los romanos, las bases, el editor de línea, las listas compartidas y las funciones de texto.

### v3.5 — break, return, expresiones en sum y plot, y consola

- Opciones: `-e EXPRESIÓN`, archivos como argumento, `--version`, `--help` y `--no-color`. `NO_COLOR` quita ahora todos los colores.
- `break` y `continue` en `for`, y `return` en funciones. **Cambio incompatible:** las tres palabras pasan a ser reservadas (en mayúsculas o minúsculas) y ya no sirven como nombres de variable o de función.
- `deriv`, `integral`, `sum` y `plot` admiten una expresión en `x` (`integral(x^2, 0, 1)`), y `sum(i, 1, n, expr)` suma con la variable que se elija. `deriv(...)`, `sum(...)`, etc. con argumentos incorrectos muestran su uso en vez de valer 0.
- `Ctrl-C` abandona también el bloque, `for` o función a medio escribir.
- Los releases de Linux incluyen el instalador.
- `Ctrl-R`: búsqueda incremental hacia atrás en el historial.
- Al pegar varias líneas en la consola ya no se pierden todas menos la primera.
- Editor: las líneas más largas que la terminal se editan bien en varias filas, y los caracteres anchos (CJK, emoji) y combinantes no descuadran el cursor.
- El `^` de los errores señala bien en líneas de varias filas (repite el trozo que rodea al error), con caracteres anchos y en los archivos ejecutados desde la terminal.
- En Windows, los argumentos y los nombres de archivo van en UTF-8 (`-e "sin(30º)"`).
- CI: tests en macOS, sanitizers y pruebas de los ejecutables que se publican, también en Windows y Linux ARM.

### v3.4 — Formato, ans, funciones nuevas y variables locales

- Formato de salida: enteros menores que 10²¹ completos y el resto con 15 cifras significativas, sin ceros de relleno. `decimales(n)` (0-16) y `decimales()` lo ajustan; afecta también a `tabla_de_valores` y `dec()`.
- `ans`: último resultado, de solo lectura.
- `1 ++ 2` ya no muestra `1`, ni `x = 1 ++ 2` asigna `x`, antes de dar el error de sintaxis (`%define parse.lac full`). La última línea se evalúa aunque no termine en salto de línea.
- `help` admite palabras del lenguaje: `help for`, `help bin`, `help sin`, `help +`.
- Funciones nuevas: `floor`, `ceil`, `trunc`, `round(x[, n])`, `min`, `max`, `gcd`, `lcm`, `nCr`, `nPr` y `random([a, b])`, con alias en español. Las predefinidas tienen prioridad sobre las de usuario homónimas (se avisa al definirlas).
- Variables locales en funciones. **Cambio incompatible:** una función ya no puede crear variables globales; hay que asignarlas antes, fuera de ella.
- Cuerpos de función de varias líneas y sin el límite de 512 bytes. Límite de 10 000 000 llamadas por línea (`CALC_MAX_CALLS`).
- Corregido: los binarios de Linux publicados hasta la v3.3.1 se cerraban con un fallo de segmentación al usar variables o funciones.

### v3.3.1 — Ayuda por temas

- Ayuda interna por temas: `help` muestra un resumen con ejemplos y `help <tema>` el detalle (bases, romanos, operadores, funciones, control, cálculo, comandos, teclado, novedades). Corrige datos desactualizados (rango numérico, notas antiguas) y alinea el texto en 80 columnas.

### v3.3 — Bucles, cálculo, consola e instalador

- Instalador para Linux (`packaging/install.sh`, `make install` / `make uninstall`) con página de manual y entrada de menú.
- Consola: autocompletado con `Tab`, colores mientras se escribe, historial guardado entre sesiones (`~/.calc_history`) y errores de sintaxis que señalan la columna con `^`.
- Bucle `for` en dos formas: `for (i = 0; i < n; i++) { ... }` y `for (x in [a, b, c]) { ... }`, anidable, dentro de funciones y con varias líneas de cuerpo; límite de 10⁶ vueltas.
- `else if` encadenado: `if (a) {..} else if (b) {..} else {..}`.
- `cargar("archivo")` ejecuta un archivo dentro de la sesión (con protección contra la carga recursiva).
- Funciones de orden superior: `deriv(f, x)`, `integral(f, a, b)`, `sum(f, a, b)` y `plot(f, a, b)` (gráfica ASCII).
- Los comandos (`print`, `printline`, conversiones...) se pueden usar dentro de bloques y funciones; `print` muestra su valor también dentro de funciones.

### v3.2 — Romanos exactos, fuzzing y CI

- Romanos exactos: la conversión usa enteros de 64 bits y el rango de `rom(n)` pasa de ±4 × 10¹⁸ a |n| < 2⁵³ (±9 007 199 254 740 991), el mayor entero que un `double` representa sin ambigüedad. Antes, por ejemplo, `rom(4e18 - 1)` mostraba letras erróneas.
- Errores corregidos con fuzzing y sanitizers: `skip` quedaba activo tras un error de sintaxis dentro de un `if`/`?:` no tomado (las asignaciones siguientes se ignoraban), la recursión exponencial (`f(x) => f(x) + f(x)`) ya no se cuelga al alcanzar el límite, y `&&`, `||`, `xor`, `nor`, `!` y `bin(1e300)` ya no tienen comportamiento indefinido con NaN o valores enormes.
- Nuevos objetivos `make fuzz` y `make sanitize` (ASan + UBSan).
- GitHub Actions: CI en cada push/PR y binarios publicados en cada tag `v*`.

### v3.1 — Edición de línea

- Flechas, historial (↑/↓), Inicio/Fin, Supr y atajos tipo readline en modo interactivo, implementados en Zig sin dependencias. Antes las flechas aparecían como `^[[A`.
- `tabla_de_valores` imprime por la salida estándar (antes por stderr), así que vuelve a aparecer en `examples/salida.txt`.

### v3.0 — Gramática LALR sin conflictos y reorganización

- Gramática LALR(1) con **0 conflictos** (antes GLR con 13 S/R + 2 R/R): operadores agrupados por nivel de precedencia, asignaciones compuestas y conversiones en una sola regla cada una.
- Precedencia matemática estándar: `-2^2 = -4`, `-3! = -6`, `2^3! = 64`, y `%` al nivel de `*` y `/`.
- Funciones de usuario funcionales (antes devolvían 0), con parámetros locales y recursión (límite de 128 niveles, para no desbordar la pila de C).
- `if`/`?:` ya no ejecutan los efectos de la rama no elegida.
- Grados: `sin(90º)`, `sin(90°)` o `sin(90 deg)`.
- Romanos ≥ 4 000 impresos con vínculo: rayas `_` apiladas en líneas encima de las letras (una línea por cada ×1 000), en lugar de glifos sustitutos. Rango ampliado de 3 999 999 999 a 4 × 10¹⁸.
- Un solo patrón léxico para los literales en bases 2–16 (los dígitos se validan contra la base).
- Comentarios `# ... #` permitidos al final de cualquier línea; líneas vacías aceptadas.
- `help` ya no imprime la ayuda dos veces; `exit` termina el análisis limpiamente (muestra el conteo de líneas).
- Código reorganizado en `src/`, `tests/`, `examples/` y `docs/`; `build.zig` ejecuta bison y flex. Ya no hace falta el stub `setjmp.h` para WASM (solo lo usaba el esqueleto GLR); el `.wasm` pasa de ~142 KB a ~126 KB.

### v2.1 — Simplificación de Gramática y Soporte WASM

#### Cambios en la gramática (`gramatica.y`)
- Se eliminaron las ~22 reglas explícitas de funciones matemáticas embebidas (`TKN_COS '(' NumExpr ')'`, etc.) y las multiplicaciones implícitas ambíguas (`NumExpr '(' NumExpr ')'`).
- Las funciones matemáticas ahora se evalúan a través del identificador genérico `TKN_ID '(' ArgLista ')'` usando la nueva función `evaluarBuiltin()`.
- Conflictos del parser reducidos de **38 S/R + 2 R/R** a **13 S/R + 2 R/R** (mínimo inevitable por la ambigüedad dde definición vs. llamada de funciones).
- Removidos `%expect` excesivos; se documenta el conteo real de conflictos.

#### Cambios en el lexer (`reconocedor.l`)
- Eliminados todos los tokens y reglas lexicas de funciones trigonométricas e hiperbólicas (`COS`, `SEN`, `TAN`, etc.). Ahora caen al patrón `IDENTIFICADOR`.
- Removidas opciones `%option reentrant`, `%option bison-bridge`, `%option always-interactive` para compatibilidad con GnuWin32 flex 2.5.
- `yylval->real` / `yylval->id` reemplazados por `yylval.real` / `yylval.id`.

#### Nuevo evaluador builtin (`gramatica.y`)
- Función `evaluarBuiltin(nombre, args, count, out)` case-insensitive.
- Soporta: sin/sen, cos, tan, sec, csc, ctg, asin/asen, acos, atan, atan2, sinh/senh, cosh, tanh, asinh/asenh, acosh, atanh, sqrt, cbrt, exp, log/ln, log10, log2, abs, gamma, hypot.

#### Soporte WASM (`build.zig`, `wasm_compat/setjmp.h`)
- Creado stub `wasm_compat/setjmp.h` para eludir la restricción de `setjmp` en `wasm32-wasi` (el parser GLR de bison usa setjmp internamente).
- `build.zig` detecta automáticamente el target WASM e incluye el directorio `wasm_compat/` primero en el path de búsqueda.
- Comando de compilación: `zig build -Doptimize=ReleaseSmall -Dtarget=wasm32-wasi`
- Tamaño del `.wasm` generado: **~142 KB** con `ReleaseSmall`.

#### Actualización de `build.zig`
- Sintaxis actualizada a **Zig 0.15.2** (`b.createModule(.{...})`).
- `callconv(.C)` → `callconv(.c)` en `tokens.zig`.
- Branch condicional `is_wasm` para compilacion nativa vs WebAssembly.

