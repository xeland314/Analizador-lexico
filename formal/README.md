# Demostraciones

Proyecto de [Lean 4](https://lean-lang.org) sin dependencias que comprueba la ida y vuelta de
los números romanos y de los cambios de base.

```bash
cd formal
lake build                            # comprueba todas las demostraciones
lake env lean Calculadora/Audit.lean  # axiomas usados; no debe aparecer sorryAx
```

## Cambios de base (`Bases.lean`, modelo de `base_conv.c`)

| Teorema | Qué dice |
| --- | --- |
| `entero_exacto`, `digitos_valor` | Imprimir un entero y leerlo devuelve el mismo número; leer unas cifras sin ceros a la izquierda e imprimirlas devuelve las mismas cifras |
| `ida_y_vuelta` | Con parte fraccionaria, el error es menor que una unidad de la cifra 16 |
| `fraccion_exacta` | La vuelta es exacta si el denominador divide a `b^16`: 16 bits de fracción en binario, 64 en hexadecimal |
| `binario_trunca` | Fuera de ahí se pierde información: 2⁻¹⁷ en binario se imprime como dieciséis ceros |
| `cabe_en_buffer` | 64 bits nunca pasan de 64 cifras (`digits[80]`) |
| `prefijo_le` | Los valores intermedios al leer un entero no superan el final, así que por debajo de 2⁵³ son exactos |

## Romanos (`Romanos.lean`, modelo de `romans.c` y del patrón `ROMANO`)

| Teorema | Qué dice |
| --- | --- |
| `impreso_ida_y_vuelta` | Las letras y las rayas impresas determinan el número, para todo n > 0 |
| `alineacion` | Sobre cada letra hay exactamente tantas rayas como su nivel |
| `clasico_ida_y_vuelta` | De 1 a 3 999, lo impreso se puede volver a teclear como `r"..."` |
| `literal_ida_y_vuelta`, `literal_unico` | Cada entero de 0 a 399 999 999 tiene un literal `r"..."`, y solo uno |
| `nulla_no_vuelve` | Excepción: `rom(0)` imprime `N`, pero `r"N"` vale 5 000 |
| `sin_desborde_inferior` | La resta de `roman_to_u64` nunca baja de cero |
| `max_rayas`, `max_letras`, `grupo_length` | Por debajo de 2⁵³ bastan 5 líneas de rayas y los búferes de `romans.c` |

## Qué no demuestra

- Que el código C sea idéntico a estas definiciones: están escritas a mano siguiéndolo.
- El redondeo de `double`. Las fracciones se modelan con aritmética exacta; en las bases que no
  son potencia de 2 el programa redondea en cada cifra y el error real puede pasar un poco de la
  cota de `ida_y_vuelta`.
- El signo, que se imprime y se lee aparte.
