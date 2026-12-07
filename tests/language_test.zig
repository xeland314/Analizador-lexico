//! Comportamiento del lenguaje tras la reescritura LALR: líneas, comentarios,
//! comandos, recuperación de errores, tokens agrupados y definición de funciones.
const std = @import("std");
const h = @import("helpers.zig");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;
const evaluate = h.evaluate;
const expectApprox = h.expectApprox;

test "Cuenta de líneas, líneas vacías y fin de entrada" {
    // Sin `exit`: el análisis termina al llegar al final del texto.
    const ctx = try h.run("1+1\n\n\n2*3\n");
    try expectEqual(@as(c_int, 4), ctx.nlines);
    try expect(h.approxEq(6, ctx.last_result));

    // Entrada vacía y solo saltos de línea son válidas.
    try expectEqual(@as(c_int, 0), (try h.run("")).nlines);
    try expectEqual(@as(c_int, 3), (try h.run("\n\n\n")).nlines);
}

test "exit detiene el análisis" {
    const ctx = try h.run("10\nexit\n99\n");
    try expect(h.approxEq(10, ctx.last_result));
    try expectEqual(@as(c_int, 1), ctx.nlines);

    // Sinónimos e insensible a mayúsculas, incluso sin salto de línea final.
    try expect(h.approxEq(7, (try h.run("7\nEXIT")).last_result));
    try expect(h.approxEq(7, (try h.run("7\nclose\n8\n")).last_result));
    try expect(h.approxEq(7, (try h.run("7\nEnd\n8\n")).last_result));
}

test "Comentarios" {
    try expectApprox(3, "# comentario #\n3");
    try expectApprox(3, "1 + 2 # comentario al final #");
    try expectApprox(42, "c = 40 # asignación # + 2\nc");
}

test "Recuperación de errores" {
    // Un error de sintaxis descarta solo su línea y el análisis continúa.
    try expectApprox(5, "1 +\n5");
    try expectApprox(5, "(1\n5");
    try expectApprox(5, "x = = 2\n5");
    // Errores léxicos: secuencia inválida y dígito fuera de la base.
    try expectApprox(5, "2x\n5");
    try expectApprox(5, "b\"102\"\n5");
    try expectApprox(5, "o\"8\"\n5");
    try expectApprox(5, "@\n5");
    // Varios errores seguidos tampoco cuelgan el parser.
    const ctx = try h.run("2x 3y 4z\n)\n]\n}\n7\n");
    try expect(h.approxEq(7, ctx.last_result));
    try expectEqual(@as(c_int, 5), ctx.nlines);
}

extern fn parser_last_error(col: *usize) [*:0]const u8;

fn expectErrorAt(source: []const u8, line: []const u8, col: usize) !void {
    _ = try h.run(source);
    var got_col: usize = undefined;
    const got = std.mem.span(parser_last_error(&got_col));
    try std.testing.expectEqualStrings(line, got);
    try expectEqual(col, got_col);
}

test "Los errores de sintaxis señalan la línea y la columna" {
    try expectErrorAt("2 + * 3\n", "2 + * 3", 4);
    try expectErrorAt("1\nx = sin(\n", "x = sin(", 8); // error en el salto de línea
    try expectErrorAt("2 3\n", "2 3", 2);
    try expectErrorAt("\tq ++ 1\n", "\tq ++ 1", 6);
    try expectErrorAt("sen(90º) )\n", "sen(90º) )", 10); // columna en bytes; º ocupa 2
    try expectErrorAt("@\n", "@", 0); // error léxico: token ERROR
    // Dentro del cuerpo de una función, la línea es el cuerpo.
    try expectErrorAt("g(x) => x +* 2\ng(1)\n", "x +* 2", 3);
}

test "Juxtaposición no permitida (era fuente de conflictos)" {
    // Antes `{ a -1 }` era ambiguo; ahora es una resta.
    _ = try evaluate("q = 4");
    try expectApprox(3, "{ q -1 }");
    // Dos expresiones seguidas sin separador son un error, no una multiplicación.
    try expectApprox(9, "2 3\n9");
}

test "Comandos" {
    // Deben analizarse sin errores; su salida va a la consola.
    try expectApprox(8, "print(2^3)");
    try expectApprox(1, "1\nprintline()");
    try expectApprox(1, "1\ntabla_de_valores");
    try expectApprox(1, "1\nregistro_de_valores");
}

test "Conversiones: un solo token CONV para todas las bases" {
    const commands = [_][]const u8{
        "bin(10)", "trn(10)", "ctn(10)", "ptl(10)",  "qui(10)",     "snr(10)",
        "hpt(10)", "hep(10)", "oct(10)", "nnr(10)",  "nnl(10)",     "dec(10)",
        "hxd(10)", "hex(10)", "rom(10)", "BIN(10)",  "convertir(3)", "convert(3)",
        "cambio_de_base(3)",
    };
    for (commands) |cmd| {
        var buf: [64]u8 = undefined;
        const src = try std.fmt.bufPrint(&buf, "{s}\n123", .{cmd});
        try expectApprox(123, src);
    }
    // El argumento es una expresión completa.
    try expectApprox(1, "hex(2^8 - 1)\n1");
}

test "Literales romanos exactos y rom() fuera de rango" {
    try expectApprox(3214, "r\"mmmCCXIV\"");
    // El mayor literal que admite el patrón léxico.
    try expectApprox(399_999_999, "r\"YYYUYSUQSOQMOCMXCIX\"");
    // Por encima de 2^53 - 1 rom() responde "Sin representación." sin romper el análisis.
    try expectApprox(5, "rom(2^53 - 1)\nrom(2^53)\nrom(4e18 - 1)\n5");
}

test "Asignaciones compuestas con un solo token ASSIGN" {
    _ = try evaluate("v = 2");
    try expectApprox(5, "v += 3");
    try expectApprox(5, "v"); // devuelve y guarda el nuevo valor
    try expectApprox(25, "v *= v");
    try expectApprox(5, "v /= 5");
    try expectApprox(-5, "v -= 10");
    // Una asignación no se confunde con comparación.
    try expectApprox(1, "v == -5");
}

test "Incremento y decremento" {
    _ = try evaluate("i = 0");
    try expectApprox(0, "i++");
    try expectApprox(2, "++i");
    try expectApprox(2, "i--");
    try expectApprox(0, "--i");
    try expectApprox(1, "i++ + 1");
    try expectApprox(1, "i");
}

test "Operadores unarios encadenados" {
    try expectApprox(-1, "-1");
    try expectApprox(1, "--1" ++ "\n1"); // `--` es decremento: error, se recupera
    try expectApprox(1, "- -1");
    try expectApprox(-1, "-+1");
    try expectApprox(1, "!!5");
    try expectApprox(0, "!5");
    try expectApprox(-24, "-4!");
    try expectApprox(0, "!0!"); // el factorial liga más: !(0!) = !1
}

test "Anidamiento profundo (la pila de bison crece en el heap)" {
    var buf: [1100]u8 = undefined;
    const n = 500;
    @memset(buf[0..n], '(');
    buf[n] = '7';
    @memset(buf[n + 1 .. 2 * n + 1], ')');
    try expectApprox(7, buf[0 .. 2 * n + 1]);
    @memset(buf[0..n], '{');
    @memset(buf[n + 1 .. 2 * n + 1], '}');
    try expectApprox(7, buf[0 .. 2 * n + 1]);
}

test "Asociatividad" {
    try expectApprox(1, "10 - 5 - 4"); // izquierda
    try expectApprox(1, "64 / 8 / 8"); // izquierda
    try expectApprox(2, "2 ^ 1 ^ 3"); // derecha: 2^(1^3)
    try expectApprox(3, "1 ? 3 : 0 ? 4 : 5"); // derecha
    try expectApprox(4, "0 ? 3 : 1 ? 4 : 5");
    try expectApprox(1, "1 < 2 == 1"); // RELOP liga más que EQOP
    try expectApprox(1, "0 && 0 || 1"); // AND liga más que OR
    try expectApprox(0, "1 xor 1 && 1");
}

test "Grados" {
    try expectApprox(std.math.pi, "180º");
    try expectApprox(std.math.pi, "180°");
    try expectApprox(std.math.pi, "180 DEG");
    try expectApprox(std.math.pi / 2.0, "(45 + 45)º");
    try expectApprox(1, "sen(o\"132\"º)"); // 90 en octal, del ejemplo
}

test "Definición de funciones reconocida por el lexer" {
    _ = try evaluate("  g ( x ,  y )   =>   x - y  ");
    try expectApprox(3, "g(5, 2)");
    _ = try evaluate("g(x,y)->y-x");
    try expectApprox(-3, "g(5, 2)"); // la redefinición reemplaza a la anterior
    // Un nombre de función usado como variable sigue siendo una variable distinta.
    _ = try evaluate("g = 10");
    try expectApprox(10, "g");
    try expectApprox(-3, "g(5, 2)");
    // Sin cuerpo: se rechaza y no se registra.
    _ = try evaluate("nueva(x) =>");
    try expectApprox(21, "k = 7\nk(3)"); // multiplicación implícita: k*3
    try expectApprox(0, "nueva(3)"); // no existe: 0 * 3
}

test "Funciones con bloques y llamadas anidadas" {
    _ = try evaluate("cuad(x) => { t = x * x; t }");
    try expectApprox(16, "cuad(4)");
    try expectApprox(256, "cuad(cuad(4))");
    try expectApprox(17, "cuad(4) + cuad(1)");
    _ = try evaluate("hip(a, b) => sqrt(cuad(a) + cuad(b))");
    try expectApprox(5, "hip(3, 4)");
}

test "Bloques con separadores" {
    try expectApprox(3, "{ 1; 2; 3 }");
    try expectApprox(3, "{ ;; 1;; 2 ;\n; 3 ;; }");
    try expectApprox(3, "{\n\n 1\n\n 3\n\n}");
    try expectApprox(5, "{ {1; 5} }");
    try expectApprox(11, "{ 1; 10 } + 1");
}

test "El if sin else vale 0 si la condición es falsa" {
    try expectApprox(0, "if (0) {5}");
    try expectApprox(5, "if (2 > 1) {5}");
    try expectApprox(6, "if (0) {5} + 6");
    // if anidado dentro de un bloque.
    try expectApprox(2, "if (1) { if (0) {1} else {2} } else {3}");
}

test "La rama no elegida no ejecuta funciones ni ++" {
    _ = try evaluate("cont = 0");
    _ = try evaluate("efecto(x) => { cont += 1; x }");
    _ = try evaluate("if (0) { efecto(1) } else { 0 }");
    _ = try evaluate("1 ? 0 : efecto(1)");
    _ = try evaluate("0 ? efecto(1) : 0");
    _ = try evaluate("if (0) { cont++ }");
    try expectApprox(0, "cont");
    // La rama elegida sí los ejecuta.
    _ = try evaluate("if (1) { efecto(1) }");
    _ = try evaluate("0 ? 0 : efecto(1)");
    try expectApprox(2, "cont");
}

test "El estado de skip queda balanceado" {
    const ctx = try h.run("if (0) {1} else {2}\n0 ? 1 : 2\nif (0) { if (1) {1} else {2} }\n");
    try expectEqual(@as(c_int, 0), ctx.skip);
    // Tras un if falso, las asignaciones vuelven a funcionar.
    _ = try evaluate("if (0) {1}\nm = 3");
    try expectApprox(3, "m");
}

test "Recursión mutua y profundidad máxima" {
    _ = try evaluate("par(n) => n == 0 ? 1 : impar(n - 1)");
    _ = try evaluate("impar(n) => n == 0 ? 0 : par(n - 1)");
    try expectApprox(1, "par(10)");
    try expectApprox(0, "par(7)");
    // 100 niveles está dentro del límite (128); 1000 lo supera.
    _ = try evaluate("suma(n) => n <= 0 ? 0 : n + suma(n - 1)");
    try expectApprox(5050, "suma(100)");
    try expect(std.math.isNan(try evaluate("suma(1000)")));
    // Después de abortar la recursión el intérprete sigue funcionando.
    try expectApprox(15, "suma(5)");
}
