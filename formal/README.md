# Demostraciones

Proyecto de [Lean 4](https://lean-lang.org) sin dependencias que comprueba la ida y vuelta de
los números romanos y de los cambios de base, que el editor de línea no estropea
el texto, que las listas compartidas se comportan como copias y que los `for` y las llamadas a
`sum` se cortan en partes por donde deben.

```bash
cd formal
lake build                            # comprueba todas las demostraciones
lake env lean Calculadora/Audit.lean  # axiomas usados; no debe aparecer sorryAx
```

## Cambios de base (`Bases.lean`, modelo de `base_conv.c`)

| Teorema | Qué dice |
| --- | --- |
| `entero_exacto`, `digitos_valor` | Imprimir un entero y leerlo devuelve el mismo número; leer unas cifras sin ceros a la izquierda e imprimirlas devuelve las mismas cifras |
| `ida_y_vuelta` | Con parte fraccionaria y como mucho `i` cifras, el error es menor que una unidad de la cifra `i` (16 en las bases que no son potencia de 2) |
| `fraccion_exacta` | La vuelta es exacta si el denominador divide a `b^i` |
| `bucle_termina`, `potencia_de_dos_exacta` | En bases 2, 4, 8 y 16, sin límite de cifras, el bucle termina y toda fracción binaria (todo `double`) vuelve exacta |
| `ternario_trunca` | En las demás bases el corte pierde información: 1/2 en base 3 |
| `cabe_en_buffer` | 64 bits nunca pasan de 64 cifras (`digits[80]`) |
| `prefijo_le` | Los valores intermedios al leer un entero no superan el final, así que por debajo de 2⁵³ son exactos |

## Romanos (`Romanos.lean`, modelo de `romans.c` y del patrón `ROMANO`)

| Teorema | Qué dice |
| --- | --- |
| `impreso_ida_y_vuelta` | Las letras y las rayas impresas determinan el número, para todo n > 0 |
| `alineacion` | Sobre cada letra hay exactamente tantas rayas como su nivel |
| `clasico_ida_y_vuelta` | De 1 a 3 999, lo impreso se puede volver a teclear como `r"..."` |
| `literal_ida_y_vuelta`, `literal_unico` | Cada entero de 0 a 399 999 999 tiene un literal `r"..."`, y solo uno |
| `texto_ida_y_vuelta`, `nulla_no_choca` | Con `NULLA` también vuelve el 0, y no se confunde con ningún otro literal |
| `sin_desborde_inferior` | La resta de `roman_to_u64` nunca baja de cero |
| `max_rayas`, `max_letras`, `grupo_length` | Por debajo de 2⁵³ bastan 5 líneas de rayas y los búferes de `romans.c` |

## Editor de línea (`Editor.lean`, modelo de `Editor` en `line_editor.zig`)

| Teorema | Qué dice |
| --- | --- |
| `siempre_valido` | Con cualquier secuencia de bytes, el texto es UTF-8 válido, cabe en el búfer y el cursor está dentro, entre dos caracteres |
| `feed_inv` | Cada tecla conserva además la posición en el historial, el borrador, la búsqueda (64 bytes, sin caracteres a medias) y los búferes de parámetros y de bytes pendientes |
| `teclear_caracter` | Un carácter imprimible se inserta entero donde está el cursor si cabe; si no, no cambia nada |
| `indice_frontera` | Ctrl-R nunca deja el cursor en mitad de un carácter |

Se supone que el historial es UTF-8 válido y que los nombres que se completan son ASCII. Lo
primero puede fallar si se edita a mano el archivo del historial: esas líneas se cargan tal cual.

## Listas compartidas (`Listas.lean`, modelo de `value.c` y de las variables de `symbols.zig`)

Se comparan dos máquinas que ejecutan las mismas instrucciones: una con memoria, referencias y
contadores, como el programa, y otra en la que cada variable tiene su propia copia.

| Teorema | Qué dice |
| --- | --- |
| `programa_ok` | En cualquier programa las dos dan los mismos valores, y la primera nunca usa una lista liberada, la libera dos veces ni escribe fuera de su búfer |
| `copia_independiente` | Tras copiar una lista, cambiar un elemento de la copia no altera a ningún otro dueño |
| `sin_fugas` | Cada contador es exactamente el número de dueños; cuando no queda ninguno, no queda ninguna lista |
| `agrega_ok`, `ponItem_ok`, … | Cada función por separado, también si falta memoria: el resultado es NaN o no cambia nada, pero las referencias cuadran |

Se supone que la gramática reparte bien las referencias entre estas funciones, y un literal
`[a, b, c]` se modela como un solo paso. Los `for`, `return` y los argumentos de las funciones
predefinidas no están en el modelo; los cubre `make sanitize`.

## Recortes de texto (`Texto.lean`, modelo de `text.c` y de las capturas de `lexer.l`)

El `for` y las llamadas a `sum`, `plot`… se guardan como texto, se cortan y cada parte se vuelve a
analizar. El texto se modela como una lista de piezas: un `# comentario #` o un literal entre
`"comillas"` cerrado en su línea es una sola, y lo demás va carácter a carácter.

| Teorema | Qué dice |
| --- | --- |
| `corte` | Al cortar entre dos piezas, cada parte se lee igual que dentro del texto entero |
| `llaves_por_lineas` | Contar las llaves línea a línea, como el lexer, da lo mismo que contarlas en todo el texto |
| `busca_spec` | `text_find` da el primer separador fuera de paréntesis, comentarios y comillas |
| `partes_de_sum` | Si el lexer cuenta tres comas, `sum_expression` encuentra las cuatro partes |
| `captura_ok` | En todo `for` que captura el lexer, `loop_run` encuentra el final de la cabecera y el cuerpo |
| `recorta_spec`, `recorta_bien` | `text_slice` quita de los lados todos los espacios y comentarios, y nada más |
| `une_ok` | Unir las líneas de una lista no crea ni rompe comentarios, y solo cambia espacios |

Las tablas de anchos de `char_width.zig` no necesitan Lean: que estén ordenadas y no se solapen se
comprueba al compilar.

## Qué no demuestra

- Cómo se pinta la línea (`Painter`) ni lo que devuelve `feed` para repintar: lo cubren los
  tests con un emulador de terminal.
- Que el código C sea idéntico a estas definiciones: están escritas a mano siguiéndolo.
- El redondeo de `double`. Las fracciones se modelan con aritmética exacta; en las bases que no
  son potencia de 2 el programa redondea en cada cifra y el error real puede pasar un poco de la
  cota de `ida_y_vuelta`.
- Los `double` casi nulos en hexadecimal (por debajo de unos 10⁻³⁰⁷): al leerlos, la escala
  `16^-k` puede caer a 0 y se pierde la última cifra. En las bases 2, 4 y 8 no se observó.
- Que flex aplique las reglas de `lexer.l` como las del modelo, ni lo que hace el parser con cada
  parte.
- El signo, que se imprime y se lee aparte.
