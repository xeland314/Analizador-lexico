# Plan de trabajo

Ideas y pendientes tras la v3.5. Cada punto indica el problema o la
motivación y una forma de abordarlo. Esfuerzo orientativo: **S** (horas),
**M** (un día), **L** (varios días).

## 1. Correcciones y limitaciones conocidas

- [x] **Variables locales en funciones** (M). Hoy cualquier variable asignada
  en el cuerpo es global: tras `g(x) => { t = x * 2; t + 1 }` y `g(5)`, la
  variable `t` queda en 10. Solo los parámetros se guardan y restauran.
  Propuesta: un ámbito por llamada en `symbols.zig` (pila de tablas), de modo
  que las asignaciones dentro de una función creen variables locales salvo que
  la variable ya exista como global (o con una palabra `global`).
- [x] **Resultado mostrado antes de un error** (S). `1 ++ 2` imprime `1` y
  luego el error, porque `LineBody: Expr` se reduce (y muestra el valor) por
  reducción por defecto antes de mirar el siguiente token. Mostrar el
  resultado en `Line: LineBody '\n'`, cuando la línea está completa.
- [x] **Líneas más largas que la terminal** (M). El editor redibuja con `\r` y
  `\x1b[K`, así que una línea que ocupa varias filas se pinta mal al editarla.
  Calcular filas y columnas a partir del ancho (`TIOCGWINSZ`) y mover el
  cursor con `\x1b[nA`/`\x1b[nC`. De paso, contar como 2 columnas los
  caracteres anchos (CJK, emoji) en `displayWidth`.
- [x] **Cuerpos de función de una sola línea** (M). `f(x) => ...` termina en el
  salto de línea, mientras que el `for` ya admite varias líneas. Reutilizar la
  captura por llaves del `for` (condición de inicio de flex) para que
  `f(x) => {` continúe hasta la `}` que lo cierra.
- [x] **Cadenas de llamadas exponenciales** (S). Una cadena de funciones
  distintas que se llaman dos veces cada una puede tardar un tiempo
  exponencial aunque no pase de 128 niveles. Añadir un presupuesto de
  llamadas por línea evaluada (p. ej. 10⁷), configurable, con un mensaje claro.
- [x] **`help` con palabras reservadas** (S). `help bin`, `help for` o
  `help rom` dan error porque esas palabras no son `ID`. Aceptar cualquier
  token tras `help` (regla `HELP Cualquiera`) o reconocer `help ...` completo
  en el lexer, y mostrar el tema adecuado.

## 2. Lenguaje

- [x] **Definir funciones con `=`** (S): `f(x) = x*2`, `f(x, y) = ...`, además
  de `=>`/`->`. Ampliar el patrón `FUNCDEF` del lexer aceptando `=` cuando no
  le sigue `=` ni `>`, para que `f(x) == 2` siga siendo una comparación.
- [x] **`ans`: último resultado** (S). `ParserContext.last_result` ya existe;
  exponerlo como variable de solo lectura `ans`.
- [x] **`break` y `continue`** en `for` (M), y `return` en funciones con cuerpo
  de bloque. Se pueden implementar con una bandera en `ParserContext` que el
  bucle consulta tras cada iteración (análoga a `skip`).
- [x] **`sum(i, 1, n, expr)` con expresión en línea** (M). Capturar el texto de
  la expresión como hace el `for` y evaluarlo por cada `i`; lo mismo serviría
  para `deriv`, `integral` y `plot` con una expresión en vez de un nombre
  (`plot(x^2 - 1, -2, 2)`).
- [x] **Listas como valores** (L): `v = [1, 2, 3]`, `v[0]`, `len(v)`,
  `for (x in v)`, y funciones `min`, `max`, `media`, `ordenar`. Requiere que
  `%union` admita un valor lista y gestionar su memoria.
- [ ] **Listas con complejos y `raices(p)`** (L): que una lista admita números
  complejos, y con eso `sqrt([-1, 4])`, `[1, 2i]` y las raíces de un polinomio,
  con los coeficientes de mayor a menor grado: con `imaginarios(i)`,
  `raices([1, 0, 4])` daría `[2i, -2i]`. Hoy `List` solo guarda reales: hay que
  cambiar cómo se almacena, decidir qué hacen `ordenar`, `min`, `max`, `bin`...
  con un complejo y revisar `formal/Calculadora/Listas.lean`. Para `raices`:
  fórmula hasta grado 2 y método iterativo después (las raíces repetidas
  pierden precisión), `raices([5])` es `[]`, `raices([0, 0])` un error, y un
  grado máximo de 50.
  *Anotado como pendiente: no implementar hasta que se pida.*
- [ ] **Construir listas** (M): hoy la longitud es fija. Añadir elementos o
  concatenar, y crear rangos (`rango(1, 10)`), con un tope de memoria.
- [ ] **Texto en `print`** (S): `print("radio =", r)`. El lexer ya reconoce
  cadenas para `cargar`; generalizar a un token `STRING`.
- [ ] **`guardar("archivo")`** (S): escribir las variables y funciones de la
  sesión en un archivo que luego pueda leer `cargar`.
- [x] **Formato de los números** (S). Todo se muestra con `%.16f`
  (`4.0000000000000000`, `0.3333333333333333`). Usar `%.15g` por defecto y un
  comando `decimales(n)` (o `precision(n)`) para fijarlo.
- [x] **Más funciones** (S): `floor`, `ceil`, `round`, `min`, `max`, `gcd`,
  `lcm`, `random`, combinatoria (`nCr`, `nPr`).
- [ ] **Opcional / grande** (L): números complejos, fracciones exactas o
  enteros de precisión arbitraria para bases y romanos.

## 3. Consola

- [ ] **Autocompletado según el contexto** (S): tras `help ` ofrecer los temas
  (ya hay `help_topic_name`), y tras `cargar("` los archivos del directorio.
- [x] **Ctrl-C a mitad de un `for` o una función** (S): solo borra la línea
  actual; para abandonar la captura hay que cerrar las llaves o pulsar Ctrl-D.
  Avisar al lexer de la cancelación para que la descarte.
- [x] **Búsqueda en el historial con Ctrl-R** (M), como en bash.
- [ ] **Resaltar paréntesis emparejados** (S) y marcar en rojo los que no
  cierran mientras se escribe.
- [ ] **Editor de línea en Windows** (M): hoy Windows usa la entrada de la
  consola tal cual. Con `SetConsoleMode` (`ENABLE_VIRTUAL_TERMINAL_INPUT`) se
  puede reutilizar la misma máquina de estados de `line_editor.zig`.
- [x] **Opciones de línea de órdenes** (S): `calculadora -e "2+2"`,
  `calculadora archivo.txt`, `--version`, `--help`, `--no-color`.

## 4. Pruebas y calidad

- [x] **Tests en macOS** (S): `tests/helpers.zig` usa `extern stdout/stderr`,
  que en macOS se llaman `__stdoutp`/`__stderrp`. Elegir el nombre según
  `builtin.os.tag` y añadir un runner de macOS a la CI (con el bison de
  Homebrew en el `PATH`).
- [ ] **Fuzzing breve en la CI** (S): un minuto de `zig build test --fuzz`
  (`make sanitize` ya se ejecuta en cada push).
- [x] **Ejecutar los binarios de Windows y ARM** (S): la CI solo los compila.
  Pasarles `tests/cli/run.sh` (runner de Windows, runner ARM o QEMU).
- [ ] **Cobertura del código C** (M): compilar con `--coverage` o usar `kcov`
  en la CI y publicar el informe.
- [x] **Tests del texto de salida** (S): comparar `examples/salida.txt`
  regenerado con el guardado en la CI para detectar cambios no intencionados.
- [ ] **Aviso de Node 20 en Actions** (S): actualizar `mlugg/setup-zig` cuando
  publique una versión con runtime Node 24.

## 5. Distribución

- [x] **Instalador dentro de los releases** (S): incluir `packaging/` (script,
  man y `.desktop`) en los `.tar.gz` y hacer que `install.sh --binary` funcione
  desde el archivo descomprimido.
- [ ] **Paquetes** (M): `.deb` (con `dpkg-deb`, generado en la CI), PKGBUILD
  para AUR y fórmula de Homebrew.
- [ ] **Actualizar el portafolio automáticamente** (M): que el workflow de
  release abra un PR en el repositorio del portafolio con el nuevo
  `calculadora.wasm` (requiere un token con acceso a ese repositorio).
- [x] **Versión en el binario** (S): definir la versión en `build.zig`
  (`-Dversion` o desde el tag) y mostrarla en el banner, en `help novedades`
  y con `--version`, en vez de escribirla a mano en varios sitios.

## 6. Terminal web (portafolio)

- [ ] **`random_get` en el worker WASI** (S): desde la v3.4 `calculadora.wasm`
  importa esa función (semilla de `random()`). Comprobar que el worker la ofrece
  (`crypto.getRandomValues`) antes de actualizar el `.wasm` del portafolio.
- [ ] **Ayuda adaptada a la web** (S): `help teclado` menciona
  `~/.calc_history`, que en el navegador no existe (allí el historial lo guarda
  la página en `localStorage`).
- [ ] **`cargar` en el navegador** (M): un sistema de archivos virtual en el
  worker WASI (`path_open` sobre archivos subidos o arrastrados a la página).
- [ ] **Compartir una sesión** (S): enlace con las expresiones en la URL
  (`/terminal?e=...`) que se ejecutan al abrir.
- [ ] **Autocompletado y colores en la web** (M): el editor de la web está en
  JS; exportar desde el wasm la lista de nombres (`symbol_for_each_name`,
  `builtin_names_at`) y la función de resaltado para no duplicarlas.

## 7. Documentación

- [ ] **README en inglés** (M) o un resumen bilingüe al principio.
- [ ] **Separar el README** (S): pasar el changelog a `CHANGELOG.md` y la
  descripción de la gramática a `docs/`.
- [ ] **Diagrama de la arquitectura** (S): lexer → parser (evaluación al
  reducir) → módulos C / Zig, y cómo se reanaliza el cuerpo de funciones y
  bucles.

## Orden sugerido

1. ~~Formato de números, `ans` y resultado antes de un error.~~ Hecho.
2. ~~Variables locales en funciones y cuerpos de varias líneas.~~ Hecho.
3. ~~Tests en macOS, instalador en los releases, versión en el binario, opciones
   y Ctrl-C a mitad de una captura.~~ Hecho.
4. ~~Líneas largas en el editor y Ctrl-R.~~ Hecho.
5. ~~`break`/`continue` y expresiones en línea para `sum`/`plot`.~~ Hecho.
6. ~~Listas.~~ Hecho.
