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
    try expect(h.approxEq(6, ctx.last_result.number));

    // Entrada vacía y solo saltos de línea son válidas.
    try expectEqual(@as(c_int, 0), (try h.run("")).nlines);
    try expectEqual(@as(c_int, 3), (try h.run("\n\n\n")).nlines);
}

test "exit detiene el análisis" {
    const ctx = try h.run("10\nexit\n99\n");
    try expect(h.approxEq(10, ctx.last_result.number));
    try expectEqual(@as(c_int, 1), ctx.nlines);

    // Sinónimos e insensible a mayúsculas, incluso sin salto de línea final.
    try expect(h.approxEq(7, (try h.run("7\nEXIT")).last_result.number));
    try expect(h.approxEq(7, (try h.run("7\nclose\n8\n")).last_result.number));
    try expect(h.approxEq(7, (try h.run("7\nEnd\n8\n")).last_result.number));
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
    try expect(h.approxEq(7, ctx.last_result.number));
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

extern fn show_help_topic(topic: [*:0]const u8) c_int;
extern fn help_topic_name(i: usize) ?[*:0]const u8;

test "Ayuda por temas" {
    // `help` y `help <tema>` son comandos válidos que no alteran el resultado.
    const ctx = try h.run("1\nhelp\nhelp bases\ninfo control\nhelp nada\nhelp todo\n2\n");
    try expect(h.approxEq(2, ctx.last_result.number));
    try expectEqual(@as(c_int, 0), ctx.errors);
    // Todos los temas existen, y basta un prefijo sin distinguir mayúsculas.
    var i: usize = 0;
    while (help_topic_name(i)) |name| : (i += 1) try expectEqual(@as(c_int, 1), show_help_topic(name));
    try expect(i >= 9);
    try expectEqual(@as(c_int, 1), show_help_topic("OP"));
    try expectEqual(@as(c_int, 1), show_help_topic("todo"));
    try expectEqual(@as(c_int, 0), show_help_topic("nada"));
    try expectEqual(@as(c_int, 0), show_help_topic(""));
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

test "Definición de funciones con =" {
    _ = try evaluate("ig_f(x) = x^2 > 3");
    try expectApprox(1, "ig_f(2)");
    _ = try evaluate("  ig_f ( x ,  y )=x-y");
    try expectApprox(3, "ig_f(5, 2)");
    _ = try evaluate("ig_f(x) = {\n t = x + 1\n t * 2\n}");
    try expectApprox(8, "ig_f(3)");
    // == compara, también dentro de un cuerpo, y la función no cambia.
    try expectApprox(1, "x = 3\nig_f(x) == 8");
    try expectApprox(1, "ig_f(x)==8");
    _ = try evaluate("ig_g(x) = x == 3");
    try expectApprox(1, "ig_g(3)");
    // Una variable con paréntesis alrededor de otra cosa no es una definición.
    for ([_][]const u8{ "ig_f(3) = 2\n", "ig_f(x + 1) = 2\n", "ig_f() = 2\n", "ig_f(x) =\n", "ig_f(x) += 2\n" }) |src|
        try expect((try h.run(src)).errors > 0);
    try expectApprox(8, "ig_f(3)");
    // Ni una palabra reservada es un nombre.
    for ([_][]const u8{ "if (x) = 3\n", "if (x) => 3\n", "Print(x) = 3\n", "for (x) = 3\n" }) |src|
        try expect((try h.run(src)).errors > 0);
    _ = try evaluate("iffy(x) = x + 1");
    try expectApprox(2, "iffy(1)");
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

// --- else if ---------------------------------------------------------------

test "else if encadenado" {
    const chain = "if (ei < 0) {-1} else if (ei == 0) {0} else if (ei < 10) {1} else {2}";
    var buf: [256]u8 = undefined;
    const cases = [_]struct { value: f64, expected: f64 }{
        .{ .value = -5, .expected = -1 }, .{ .value = 0, .expected = 0 },
        .{ .value = 7, .expected = 1 },   .{ .value = 50, .expected = 2 },
    };
    for (cases) |c| {
        const src = try std.fmt.bufPrint(&buf, "ei = {d}\n{s}", .{ c.value, chain });
        try expectApprox(c.expected, src);
    }
    // Sin else final: si ninguna rama se cumple vale 0.
    try expectApprox(0, "if (0) {1} else if (0) {2}");
    try expectApprox(2, "if (0) {1} else if (1) {2}");
    // Solo la rama elegida tiene efectos.
    _ = try evaluate("eia = 0\neib = 0\neic = 0");
    _ = try evaluate("if (0) { eia = 1 } else if (1) { eib = 1 } else { eic = 1 }");
    try expectApprox(0, "eia");
    try expectApprox(1, "eib");
    try expectApprox(0, "eic");
    // Una cadena entera dentro de una rama no elegida no hace nada.
    _ = try evaluate("if (0) { if (1) { eia = 5 } else if (1) { eia = 6 } }");
    try expectApprox(0, "eia");
    const ctx = try h.run("if (0) {1} else if (0) {2} else if (1) {3} else {4}\nif (1) {1} else if (1) {2}\n");
    try expectEqual(@as(c_int, 0), ctx.skip);
    try expect(h.approxEq(1, ctx.last_result.number));
}

// --- for ---------------------------------------------------------------------

test "for clásico (índice)" {
    try expectApprox(45, "fs = 0\nfor (fi = 0; fi < 10; fi++) { fs += fi }\nfs");
    // La variable del bucle sigue existiendo después, con el valor que lo cortó.
    try expectApprox(10, "fi");
    try expectApprox(20, "fs = 0\nfor (fi = 0; fi <= 8; fi += 2) { fs += fi }\nfs");
    try expectApprox(6, "fs = 0\nfor (fi = 3; fi > 0; fi--) { fs += fi }\nfs");
    // Cero iteraciones: el cuerpo no se ejecuta; init y condición sí.
    try expectApprox(10, "fs = 99\nfor (fi = 10; fi < 5; fi++) { fs = 0 }\nfi");
    try expectApprox(99, "fs");
    // Partes vacías de la cabecera.
    try expectApprox(3, "fi = 0\nfor (; fi < 3; ) { fi++ }\nfi");
    // Mayúsculas y cuerpo en varias líneas.
    try expectApprox(6, "fs = 0\nFOR (fi = 1; fi <= 3; fi++) {\n  fs += fi\n\n}\nfs");
    // El valor de un for es el de la última vuelta de su cuerpo.
    try expectApprox(30, "{ for (fi = 1; fi <= 3; fi++) { fi * 10 } }");
    try expectApprox(0, "{ for (fi = 1; fi < 0; fi++) { 5 } }");
}

test "for por elementos" {
    try expectApprox(14, "es = 0\nfor (ex in [1, 4, 9]) { es += ex }\nes");
    try expectApprox(9, "ex");
    // Los elementos son expresiones cualesquiera.
    _ = try evaluate("edoble(x) => 2 * x");
    try expectApprox(16, "es = 0\nfor (ex in [2^3, sqrt(16), edoble(2), (1 + 1) * 0]) { es += ex }\nes");
    try expectApprox(1, "es = 0\nfor (ex In [ max_a ]) { es += 1 }\nes");
    // Lista vacía: cero iteraciones y la variable no cambia.
    try expectApprox(5, "ex = 5\nfor (ex in []) { ex = 100 }\nex");
    try expectApprox(5, "for (ex in [ ]) { ex = 100 }\nex");
}

test "for anidados, en bloques y en funciones" {
    try expectApprox(12, "fn_c = 0\nfor (fa = 0; fa < 3; fa++) { for (fb in [1, 2, 3, 4]) { fn_c++ } }\nfn_c");
    try expectApprox(10, "fn_c = 0\nfor (fa = 0; fa < 4; fa++) { for (fb = 0; fb <= fa; fb++) { fn_c++ } }\nfn_c");
    // Dentro de un bloque, rodeado de otras sentencias.
    try expectApprox(6, "{ fn_t = 0; for (fa in [1, 2, 3]) { fn_t += fa }; fn_t }");
    // En el cuerpo de una función.
    _ = try evaluate("triang(n) => { fn_t = 0; for (fq = 1; fq <= n; fq++) { fn_t += fq }; fn_t }");
    try expectApprox(55, "triang(10)");
    try expectApprox(5050, "triang(100)");
    // Un for que llama a una función que a su vez tiene un for.
    try expectApprox(1 + 3 + 6 + 10, "fn_s = 0\nfor (fa in [1, 2, 3, 4]) { fn_s += triang(fa) }\nfn_s");
    // print y otros comandos dentro del cuerpo.
    try expectApprox(2, "for (fa = 0; fa < 3; fa++) { print(fa) }\nfa - 1");
}

test "for respeta las ramas no elegidas" {
    _ = try evaluate("sk = 0");
    _ = try evaluate("if (0) { for (ski = 0; ski < 5; ski++) { sk++ } }");
    _ = try evaluate("if (1) { 0 } else { for (ski in [1, 2]) { sk++ } }");
    _ = try evaluate("if (0) {1} else if (0) { for (ski in [1]) { sk++ } }");
    try expectApprox(0, "sk");
    try expectApprox(0, "ski"); // ni siquiera la inicialización
    _ = try evaluate("if (1) { for (ski = 0; ski < 5; ski++) { sk++ } }");
    try expectApprox(5, "sk");
}

test "for: recursión con bucles" {
    // Cada llamada recorre dos elementos y se llama a sí misma en cada uno:
    // T(n) = 1 + 2 T(n - 1), T(0) = 1  ->  T(3) = 15 llamadas.
    _ = try evaluate("rc = 0");
    _ = try evaluate("rh(n) => { rc += 1; for (rj in [1, 2]) { n > 0 ? rh(n - 1) : 0 }; 0 }");
    _ = try evaluate("rh(3)");
    try expectApprox(15, "rc");
    // La recursión infinita dentro de un bucle sigue limitada.
    _ = try evaluate("rinf(n) => { for (rj in [1]) { rinf(n) }; 0 }");
    _ = try evaluate("rinf(1)");
    try expectApprox(4, "2 + 2");
}

test "for: límite de iteraciones y errores" {
    // Un bucle infinito se detiene en 1e6 vueltas y el intérprete sigue.
    try expectApprox(7, "for (;;) { }\n7");
    // El límite cuenta las vueltas de los for anidados: el externo también para.
    try expectApprox(0, "for (lo = 0; lo < 1000; lo++) { for (;;) { } }\nlo");
    // Un error de sintaxis en el cuerpo para el bucle en la primera vuelta.
    try expectApprox(1, "be = 0\nfor (bi = 0; bi < 5; bi++) { be += 1; 1 + }\nbe");
    // Cabeceras inválidas, falta de '{' y for sin cerrar no cuelgan el parser.
    try expectApprox(5, "for (bi = 0; bi < 3) { 1 }\n5");
    try expectApprox(5, "for (bi) { 1 }\n5");
    try expectApprox(5, "for (bi in 1, 2) { 1 }\n5");
    try expectApprox(5, "for (bi in [1, , 2]) { 1 }\n5");
    try expectApprox(5, "for (bi = 0; bi < 3; bi++) bi\n5");
    try expectApprox(5, "for (bi = 0; bi < ; bi++) { 1 }\n5");
    _ = h.run("for (bi = 0; bi < 3; bi++) { 1\n") catch {};
    _ = h.run("for (bi = 0; bi < 3") catch {};
    try expectApprox(5, "5");
}

// --- cargar ------------------------------------------------------------------

test "cargar(\"archivo\")" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const allocator = std.testing.allocator;
    const dir = try tmp.dir.realpathAlloc(allocator, ".");
    defer allocator.free(dir);
    var buf: [1024]u8 = undefined;

    try tmp.dir.writeFile(.{ .sub_path = "defs.txt", .data = "cg_cubo(x) => x^3\ncg_v = cg_cubo(2)\n1 + \ncg_w = 4" });
    _ = try evaluate(try std.fmt.bufPrint(&buf, "cargar(\"{s}/defs.txt\")", .{dir}));
    try expectApprox(8, "cg_v");
    try expectApprox(27, "cg_cubo(3)");
    // Un error dentro del archivo descarta solo esa línea.
    try expectApprox(4, "cg_w");

    // Archivo inexistente: mensaje y se sigue.
    try expectApprox(3, "cargar(\"/no/existe/archivo.txt\")\n3");
    try expectApprox(3, "cargar(\"\")\n3");

    // Un archivo que se carga a sí mismo: la carga anidada se rechaza.
    var content: [1024]u8 = undefined;
    const rec = try std.fmt.bufPrint(&content, "cargar(\"{s}/rec.txt\")\ncg_n += 1\n", .{dir});
    try tmp.dir.writeFile(.{ .sub_path = "rec.txt", .data = rec });
    _ = try evaluate("cg_n = 0");
    _ = try evaluate(try std.fmt.bufPrint(&buf, "cargar(\"{s}/rec.txt\")", .{dir}));
    try expectApprox(1, "cg_n");

    // Dentro de una rama no elegida no se carga.
    _ = try evaluate(try std.fmt.bufPrint(&buf, "if (0) {{ cargar(\"{s}/rec.txt\") }}", .{dir}));
    try expectApprox(1, "cg_n");
    // Un archivo con un for de varias líneas.
    try tmp.dir.writeFile(.{ .sub_path = "bucle.txt", .data = "cg_s = 0\nfor (cg_i in [1, 2, 3]) {\n  cg_s += cg_i\n}\n" });
    _ = try evaluate(try std.fmt.bufPrint(&buf, "cargar(\"{s}/bucle.txt\")", .{dir}));
    try expectApprox(6, "cg_s");
}

// --- Funciones de orden superior ---------------------------------------------

test "deriv, integral y sum" {
    try expectApprox(1, "deriv(sin, 0)");
    try expectApprox(0, "deriv(cos, 0)");
    _ = try evaluate("ho_sq(x) => x^2");
    try expectApprox(6, "deriv(ho_sq, 3)");
    try expectApprox(5, "2 * deriv(ho_sq, 1) + 1");
    try expectApprox(2, "integral(sin, 0, pi)");
    try expectApprox(9, "integral(ho_sq, 0, 3)");
    try expectApprox(-9, "integral(ho_sq, 3, 0)");
    try expectApprox(0, "integral(ho_sq, 2, 2)");
    try expectApprox(std.math.e - 1, "integral(exp, 0, 1)");
    try expectApprox(385, "sum(ho_sq, 1, 10)");
    try expectApprox(385, "SUM(ho_sq, 0.5, 10.5)"); // enteros dentro de [a, b]
    try expectApprox(0, "sum(ho_sq, 5, 1)"); // rango vacío
    // Nombre de una variable o de nada, o número de argumentos incorrecto: NaN.
    try expect(std.math.isNan(try evaluate("deriv(no_existe, 1)")));
    try expect(std.math.isNan(try evaluate("deriv(atan2, 1)")));
    try expect(std.math.isNan(try evaluate("deriv(sin, 1, 2)")));
    try expect(std.math.isNan(try evaluate("integral(sin, 1)")));
    try expect(std.math.isNan(try evaluate("sum(ho_sq, 0, 1e9)")));
    // Funciones con puntos sin valor no cuelgan la integral.
    _ = try evaluate("integral(log, 0, 1)");
    _ = try evaluate("integral(ho_sq, 0, 1/0)");
    // `sum` sin una función como primer argumento sigue siendo un identificador.
    try expectApprox(3, "sum = 3\nsum");
}

test "Orden superior en ramas no elegidas" {
    _ = try evaluate("ho_n = 0");
    _ = try evaluate("ho_efecto(x) => { ho_n += 1; x }");
    _ = try evaluate("if (0) { sum(ho_efecto, 1, 5) + deriv(ho_efecto, 1) }");
    _ = try evaluate("if (0) { plot(ho_efecto, 0, 1) }");
    try expectApprox(0, "ho_n");
    try expectApprox(15, "sum(ho_efecto, 1, 5)");
    try expectApprox(5, "ho_n");
}

test "plot" {
    // Solo se comprueba que dibuja sin errores (la salida va a /dev/null).
    const ctx = try h.run("plot(sin, -pi, pi)\nplot(sqrt, -1, 1)\nplot(abs, 2, 2)\nplot(log, -2, -1)\nplot(cos, 1, 0)\nplot(nada, 0, 1)\nplot(sin, 0)\n");
    try expectEqual(@as(c_int, 0), ctx.errors);
    _ = try evaluate("pl_c(x) => 3");
    try expectApprox(5, "plot(pl_c, 0, 1)\n5");
    try expectApprox(5, "for (pl_i in [1, 2]) { plot(sin, 0, pl_i) }\n5");
}

// --- v3.4 ----------------------------------------------------------------------

test "Una línea con error no tiene efectos" {
    try expectApprox(7, "7\n1 ++ 2"); // antes mostraba 1 y luego el error
    try expectApprox(4, "ef_x = 4\nef_x = 1 ++ 2\nef_x");
    // La última línea vale aunque no acabe en salto de línea.
    const ctx = try h.run("1\n2 + 2");
    try expect(h.approxEq(4, ctx.last_result.number));
    try expectEqual(@as(c_int, 2), ctx.nlines);
}

extern fn format_number(out: [*]u8, cap: usize, value: f64) [*:0]u8;

fn expectFormat(expected: []const u8, value: f64) !void {
    var buf: [352]u8 = undefined;
    try std.testing.expectEqualStrings(expected, std.mem.span(format_number(&buf, buf.len, value)));
}

test "Formato de los números y decimales(n)" {
    try expectFormat("4", 4);
    try expectFormat("0.333333333333333", 1.0 / 3.0);
    try expectFormat("0.3", 0.1 + 0.2);
    try expectFormat("0", -0.0);
    try expectFormat("2432902008176640000", 2432902008176640000); // 20!
    try expectFormat("1e+30", 1e30);
    try expectFormat("inf", std.math.inf(f64));
    try expectFormat("nan", -std.math.nan(f64));

    _ = try evaluate("decimales(2)");
    try expectFormat("3.14", std.math.pi);
    try expectFormat("4.00", 4);
    // Valores no válidos: mensaje y no cambia nada. En una rama no elegida, tampoco.
    _ = try evaluate("decimales(-1)\ndecimales(1.5)\ndecimales(99)\ndecimales(0/0)\nif (0) { decimales(5) }");
    try expectFormat("3.14", std.math.pi);
    _ = try evaluate("decimales(0)");
    try expectFormat("3", std.math.pi);
    _ = try evaluate("decimales()");
    try expectFormat("3.14159265358979", std.math.pi);
    // Sin paréntesis sigue siendo un nombre de variable.
    try expectApprox(3, "decimales = 3\ndecimales");
}

test "help con palabras reservadas, operadores y funciones" {
    const words = [_][:0]const u8{ "for", "BIN", "rom", "if", "print", "exit", "pi", "+", "%", "=>", "sin", "nCr", "plot", "help", "for(" };
    var buf: [64]u8 = undefined;
    for (words) |w| {
        try expectEqual(@as(c_int, 1), show_help_topic(w));
        const ctx = try h.run(try std.fmt.bufPrint(&buf, "help {s}\n", .{w}));
        try expectEqual(@as(c_int, 0), ctx.errors);
    }
    try expectEqual(@as(c_int, 0), show_help_topic(" "));
    try expectEqual(@as(c_int, 0), show_help_topic("z" ** 60));
    try expectApprox(2, "if (1) { help for; 2 }");
    try expectApprox(2, "if (1) { help }\n2");
    try expectApprox(3, "helper = 3\nhelper");
}

test "Variables locales en funciones" {
    _ = try evaluate("lc_g(x) => { lc_t = x * 2; lc_t + 1 }");
    try expectApprox(11, "lc_g(5)");
    try expectApprox(0, "lc_t"); // no se ha creado ninguna global
    // Si la global existe, la asignación la cambia.
    try expectApprox(10, "lc_t = 1\nlc_g(5)\nlc_t");
    // Un parámetro con el nombre de una global no la toca.
    _ = try evaluate("lc_p(lc_v) => { lc_v += 1; lc_v++; lc_v }");
    try expectApprox(9, "lc_v = 7\nlc_p(1)\nlc_v + 2");
    // Cada llamada recursiva tiene sus propias variables.
    _ = try evaluate("lc_r(n) => { lc_m = n; n > 0 ? lc_r(n - 1) : 0; lc_m }");
    try expectApprox(4, "lc_r(4)");
    // La función llamada no ve las locales de quien la llama.
    _ = try evaluate("lc_in(y) => lc_x + y\nlc_out(lc_x) => lc_in(1)");
    try expectApprox(1, "lc_out(50)");
    // La variable de un for dentro de una función también es local.
    _ = try evaluate("lc_s(n) => { lc_a = 0; for (lc_i = 1; lc_i <= n; lc_i++) { lc_a += lc_i }; lc_a }");
    try expectApprox(55, "lc_s(10)");
    try expectApprox(0, "lc_i + lc_a");
    // Y las funciones de orden superior usan el mismo mecanismo.
    try expectApprox(5050, "sum(lc_s, 100, 100)");
}

test "Funciones de varias líneas" {
    _ = try evaluate(
        \\ml_f(x) => {
        \\  y = x^2   # una llave suelta { en un comentario #
        \\
        \\  if (y > 10) {
        \\    y
        \\  } else {
        \\    0
        \\  }
        \\} + 1
    );
    try expectApprox(17, "ml_f(4)");
    try expectApprox(1, "ml_f(1)");
    // Las llaves pueden no ser lo primero del cuerpo.
    _ = try evaluate("ml_m(x) => if (x) {\n 5 } else {\n 6 }");
    try expectApprox(6, "ml_m(0)");
    // Cuerpos largos (antes se cortaban a 512 bytes).
    _ = try evaluate("ml_l(x) => {\n" ++ ("x += 1\n" ** 150) ++ "x\n}");
    try expectApprox(150, "ml_l(0)");
    // Sin cerrar: error, sin colgarse, y lo siguiente funciona.
    _ = h.run("ml_x(x) => {\n 1\n") catch {};
    try expectApprox(5, "5");
}

test "Presupuesto de llamadas por línea" {
    // 2^40 llamadas con solo 41 niveles.
    var buf: [1800]u8 = undefined;
    var w = std.Io.Writer.fixed(&buf);
    try w.writeAll("pc0(x) => x + 1\n");
    for (1..41) |i| try w.print("pc{d}(x) => pc{d}(x) + pc{d}(x)\n", .{ i, i - 1, i - 1 });
    _ = try h.run(w.buffered());
    try expect(std.math.isNan(try evaluate("pc40(1)")));
    // La línea siguiente empieza con el contador a cero.
    try expectApprox(64, "pc5(1)");
}

test "Un error en el cuerpo de una función la detiene y da NaN" {
    _ = try evaluate("ce_t = 0\nce_f(x) => {\n if (x > 100) {\n 1 ++ 2\n ce_t = 5\n }\n x\n}");
    try expect(std.math.isNan(try evaluate("ce_f(1)")));
    try expectApprox(0, "ce_t"); // las líneas siguientes al error no se ejecutan
    try expectApprox(5, "ce_f(1)\n5");
}

test "Número de argumentos incorrecto" {
    const bad = [_][]const u8{ "max(1,2,3,4,5,6,7,8,9,10,11)", "floor(1, 2)", "random(5)", "ncr(5)", "sqrt()" };
    for (bad) |src| try expect(std.math.isNan(try evaluate(src)));
    try expectApprox(10, "max(1,2,3,4,5,6,7,8,9,10)");
}

test "ans con cargar, y for con ans" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir = try tmp.dir.realpathAlloc(std.testing.allocator, ".");
    defer std.testing.allocator.free(dir);
    var buf: [1024]u8 = undefined;
    try tmp.dir.writeFile(.{ .sub_path = "a.txt", .data = "# comentario #\nans_c = ans + 1\nans * 2" });
    try expectApprox(14, try std.fmt.bufPrint(&buf, "6\ncargar(\"{s}/a.txt\")\nans", .{dir}));
    try expectApprox(7, "ans_c");
    // El for clásico se detiene en la primera asignación fallida.
    const ctx = try h.run("6\nfor (ans = 0; ans < 9; ans++) { 1 }\nans\n");
    try expect(h.approxEq(6, ctx.last_result.number));
}

test "EOF a mitad de una función o de un for" {
    const sources = [_][]const u8{ "3\neof_f(x) => {\n 1", "3\nfor (eof_i = 0; eof_i < 2; eof_i++) {\n 1" };
    for (sources) |src| try expectEqual(@as(c_int, 1), (try h.run(src)).errors);
    try expectApprox(5, "5");
}

test "Un negativo que se redondea a cero se muestra sin signo" {
    _ = try evaluate("decimales(2)");
    try expectFormat("0.00", -0.001);
    try expectFormat("-0.01", -0.01);
    _ = try evaluate("decimales()");
}

// --- break, continue y return --------------------------------------------------

fn expectErrors(expected: c_int, source: []const u8) !void {
    try expectEqual(expected, (try h.run(source)).errors);
}

test "break y continue" {
    try expectApprox(10, "bk_s = 0\nfor (bk_i = 0; bk_i < 10; bk_i++) { if (bk_i == 5) { break }; bk_s += bk_i }\nbk_s");
    try expectApprox(5, "bk_i"); // break no ejecuta el paso
    try expectApprox(25, "bk_s = 0\nfor (bk_i = 0; bk_i < 10; bk_i++) { if (bk_i % 2 == 0) { Continue }; bk_s += bk_i }\nbk_s");
    try expectApprox(5, "bk_s = 0\nfor (bk_x in [1, 4, 9, 16]) { if (bk_x == 9) { BREAK }; bk_s += bk_x }\nbk_s");
    try expectApprox(9, "bk_x");
    // Un bucle sin condición termina con break, sin llegar al límite.
    try expectApprox(7, "bk_n = 0\nfor (;;) { if (++bk_n == 7) { break } }\nbk_n");
    try expectErrors(0, "for (;;) { break }\n");
    // Solo afectan al for más interno.
    try expectApprox(6, "bk_n = 0\nfor (bk_a in [1, 2, 3]) { for (;;) { bk_n++; break; bk_n = 99 }; bk_n++ }\nbk_n");
    try expectApprox(3, "bk_n = 0\nfor (bk_a in [1, 2, 3]) { for (bk_b in [1, 2]) { continue; bk_n = 99 }; bk_n++ }\nbk_n");
}

test "Tras break, continue o return nada tiene efecto" {
    _ = try evaluate("ef = 0\nef_f(x) => { ef = 1 }");
    const rest = [_][]const u8{
        "ef = 1",                       "ef += 1",                     "ef++; --ef; ef = 1",
        "ef_f(1)",                      "sum(ef_f, 1, 2)",             "for (ef_i in [1]) { ef = 1 }",
        "if (1) { ef = 1 } else { 2 }", "1 ? { ef = 1 } : { ef = 2 }", "decimales(ef_f(1))",
        "\n\n ef = 1\n ef_f(1)",        "ef_f(1) + { ef = 1 }",        "ef_f(y) => 2\n 1",
    };
    var buf: [1024]u8 = undefined;
    for (rest) |r| {
        for ([_][]const u8{ "break", "continue" }) |word| {
            // En la misma línea, y en el bloque que contiene al del salto.
            try expectApprox(0, try std.fmt.bufPrint(&buf, "for (ef_j in [1, 2]) {{ {s}; {s} }}\nef", .{ word, r }));
            try expectApprox(0, try std.fmt.bufPrint(&buf, "for (ef_j in [1, 2]) {{ if (1) {{ {s} }}; {s} }}\nef", .{ word, r }));
        }
        try expectApprox(3, try std.fmt.bufPrint(&buf, "ef_g(x) => {{ return 3; {s} }}\nef_g(1) + ef", .{r}));
        try expectApprox(3, try std.fmt.bufPrint(&buf, "ef_g(x) => {{ if (x) {{ return 3 }}; {s} }}\nef_g(1) + ef", .{r}));
    }
    // Tampoco lo que rodea al salto dentro de la misma expresión.
    try expectApprox(0, "for (ef_j in [1]) { ef = { break; 5 } }\nef");
    try expectApprox(0, "for (ef_j in [1]) { ef_f({ continue; 5 }) }\nef");
    try expectApprox(4, "ef_g(x) => 1 + { return 4; 2 }\nef_g(1)");
    // El primer salto es el que cuenta.
    try expectApprox(1, "ef_g(x) => { return 1; return 2 }\nef_g(0)");
    try expectApprox(1, "ef_g(x) => return { return 1; 2 }\nef_g(0)");
}

test "Valor de un for cortado con break o continue" {
    // Cuenta la última vuelta que llegó al final.
    try expectApprox(20, "{ for (bv_i = 1; bv_i < 9; bv_i++) { if (bv_i == 3) { break }; bv_i * 10 } }");
    try expectApprox(30, "{ for (bv_i = 1; bv_i < 9; bv_i++) { if (bv_i > 3) { continue }; bv_i * 10 } }");
    try expectApprox(80, "{ for (bv_i = 1; bv_i < 9; bv_i++) { if (bv_i == 3) { continue }; bv_i * 10 } }");
    try expectApprox(0, "{ for (bv_i = 1; bv_i < 9; bv_i++) { 5; break } }");
}

test "return" {
    _ = try evaluate("rt_abs(x) => { if (x < 0) { return -x }; x }");
    try expectApprox(8, "rt_abs(-3) + rt_abs(5)");
    try expectApprox(0, "rt_nada(x) => { x; return }\nrt_nada(5)");
    try expectApprox(10, "rt_una(x) => return x * 2\nrt_una(5)");
    try expectApprox(6, "rt_ml(x) => {\n if (x) {\n Return x + 1\n }\n\n 99\n}\nrt_ml(5)");
    // Desde un for, también anidado: termina la función, no solo el bucle.
    _ = try evaluate("rt_busca(n) => { for (a = 1; a < 100; a++) { for (b in [1, 2, 3]) { if (a * b >= n) { return a * 100 + b } } }; -1 }");
    try expectApprox(203, "rt_busca(6)");
    try expectApprox(-1, "rt_busca(1e9)");
    try expectApprox(4, "rt_cab(x) => { for (a = { return 4 }; a < 3; a++) { 1 }; 6 }\nrt_cab(1)");
    try expectApprox(5, "rt_lis(x) => { for (a in [1, { return 5 }]) { return 1 }; 6 }\nrt_lis(1)");
    // El return de una función llamada no termina a quien la llama.
    try expectApprox(13, "rt_ext(x) => { t = 0; for (a in [1, 2]) { t += rt_una(a) }; t + 7 }\nrt_ext(1)");
    // Y corta la recursión.
    try expectApprox(120, "rt_fact(n) => { if (n <= 1) { return 1 }; n * rt_fact(n - 1) }\nrt_fact(5)");
}

test "break, continue y return en ramas no elegidas" {
    try expectApprox(6, "bn_s = 0\nfor (bn_i in [1, 2, 3]) { if (0) { break } else { 0 }; 1 ? 0 : { continue }; bn_s += bn_i }\nbn_s");
    try expectApprox(7, "bn_f(x) => { if (x) { 0 } else { return 1 }; 7 }\nbn_f(1)");
    try expectErrors(0, "if (0) { break; return 1 }\n0 ? { continue } : 2\n");
}

test "break, continue y return fuera de lugar" {
    // Un error por línea: la línea no tiene efecto y la sesión sigue.
    for ([_][]const u8{ "break", "continue", "return", "return 5" }) |word| {
        var buf: [512]u8 = undefined;
        try expectErrors(1, try std.fmt.bufPrint(&buf, "{s}\n", .{word}));
        const ctx = try h.run(try std.fmt.bufPrint(&buf, "bf = 1\n5\n{{ {s}; bf = 2\n bf = 3 }}\nbf = {{ {s}; 4 }}\n9 + {{ {s} }}\nbf_a = ans\nbf\n", .{ word, word, word }));
        try expectEqual(@as(c_int, 3), ctx.errors);
        try expect(h.approxEq(1, ctx.last_result.number));
        try expectApprox(5, "bf_a"); // ans no cambia
    }
    // Un return en un for de la consola detiene el bucle.
    try expectApprox(1, "bf = 0\nfor (bf_i in [1, 2]) { bf++; return 3 }\nbf");
    // La cabecera no es el cuerpo, aunque haya otro for por fuera.
    try expectApprox(1, "bf = 0\nfor (bf_i in [1, 2]) { bf++; for (bf_j = { break }; 1; 1) { 1 } }\nbf");
    // break en una función no llega al for de quien la llama.
    try expectApprox(3, "bf = 0\nbf_f(x) => { break; x }\nfor (bf_i in [1, 2, 3]) { bf_f(1); bf++ }\nbf");
    try expect(std.math.isNan(try evaluate("bf_f(1)")));
    // El resto del cuerpo se sigue analizando.
    try expect(std.math.isNan(try evaluate("bf_g(x) => { return x; 1 + }\nbf_g(1)")));
    // Ya no valen como nombres de variable.
    try expect((try h.run("break = 3\n")).errors > 0);
}

test "break y return en un archivo cargado" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir = try tmp.dir.realpathAlloc(std.testing.allocator, ".");
    defer std.testing.allocator.free(dir);
    var buf: [1024]u8 = undefined;
    try tmp.dir.writeFile(.{ .sub_path = "b.txt", .data = "bc_n += 1\nbreak\nreturn 5\nbc_n += 1\n" });
    // Ni cortan el archivo ni el for o la función que lo carga.
    try expectApprox(4, try std.fmt.bufPrint(&buf, "bc_n = 0\nfor (bc_i in [1, 2]) {{ cargar(\"{s}/b.txt\") }}\nbc_n", .{dir}));
    try expectApprox(7, try std.fmt.bufPrint(&buf, "bc_f(x) => {{ cargar(\"{s}/b.txt\"); 7 }}\nbc_f(1)", .{dir}));
}

// --- Expresiones en línea en sum, plot, deriv e integral -----------------------

test "sum, deriv e integral con una expresión" {
    try expectApprox(385, "sum(ei_i, 1, 10, ei_i^2)");
    try expectApprox(15, "SUM( ei_i , 1 , 2 + 3 , ei_i )");
    try expectApprox(0, "sum(ei_i, 5, 1, ei_i)"); // rango vacío
    try expectApprox(385, "sum(x^2, 1, 10)");
    try expectApprox(1.0 / 3.0, "integral(x^2, 0, 1)");
    try expectApprox(6, "deriv(x^2, 3)");
    try expectApprox(7, "1 + 2 * Deriv(x ^ 2, 1) + sum(ei_i, 1, 2, 1)");
    // Comas y paréntesis anidados, comentarios con comas y grados.
    try expectApprox(1, "deriv(atan2(x, 1), 0)");
    try expectApprox(6, "sum(ei_i, max(1, 0), min(3, 9), max(ei_i, atan2(0, 1)))");
    try expectApprox(0.5, "integral([x] # , ) #, 0, 1)");
    try expectApprox(5, "sum(ei_i, 1, 1, b\"101\")");
    // Un bloque puede ocupar varias líneas.
    try expectApprox(12, "sum(ei_i, 1, 3, {\n  ei_w = ei_i\n  ei_w * 2\n})");
    try expectApprox(1, "integral({ ei_w = x\n ei_w * 2 }, 0, 1)");
    // Anidadas: cada una con su variable, también si se llaman igual.
    try expectApprox(3, "integral(sum(i, 1, 3, i*x), 0, 1)");
    try expectApprox(10, "sum(i, 1, 3, sum(j, 1, i, j))");
    try expectApprox(10, "sum(i, 1, 3, sum(i, 1, i, i))");
    try expectApprox(1.0 / 12.0, "integral(integral(x^2, 0, x), 0, 1)");
}

test "Expresión en línea: variables" {
    // La variable no queda definida ni cambia la global del mismo nombre.
    _ = try evaluate("x = 50\nev_i = 7");
    try expectApprox(1250, "integral(x, 0, x)"); // los límites ven la global
    try expectApprox(6 + 57, "sum(ev_i, 1, 3, ev_i) + x + ev_i");
    _ = try evaluate("sum(ev_nueva, 1, 3, ev_nueva)");
    try expectApprox(0, "ev_nueva");
    // Ni asignándola dentro; una variable nueva también es local a cada evaluación.
    try expectApprox(24, "sum(ev_i, 1, 3, { ev_i = 8; ev_t = ev_t + 1; ev_i })");
    try expectApprox(7, "ev_i + ev_t");
    // Una global que ya existe se modifica, como en las funciones.
    try expectApprox(3, "ev_n = 0\nsum(ev_i, 1, 3, ++ev_n)\nev_n");
    // Parámetros y variables locales de la función que la contiene.
    try expectApprox(2, "ev_f(a) => integral(a*x, 0, 1)\nev_f(4)");
    _ = try evaluate("ev_g(n) => { k = 2; s = sum(i, 1, n, { k += 0; i * k }); s + k }");
    try expectApprox(14, "ev_g(3)");
    _ = try evaluate("ev_h(x) => integral(x, 0, 1) + x"); // la x de la integral tapa al parámetro
    try expectApprox(5.5, "ev_h(5)");
    try expectApprox(5, "ev_r(x) => { sum(x, 1, 3, { x = 9 }); x }\nev_r(5)"); // error, no cambia x
    // Una función llamada desde la expresión no ve su variable.
    try expectApprox(21, "ev_i = 7\nev_v(y) => ev_i\nsum(ev_i, 1, 3, ev_v(1))");
    _ = try evaluate("x = 0");
}

test "Nombre de función o expresión" {
    // Un nombre suelto que es una función es esa función.
    try expectApprox(2, "integral(sin, 0, pi)");
    try expectApprox(9, "en_f(t) => 3 * t^0\nen_f = 100\nintegral(en_f, 0, 3)");
    // Si no, x es la recta y = x; una variable o constante, una función constante.
    try expectApprox(0.5, "integral(x, 0, 1)");
    try expectApprox(8, "en_k = 4\nintegral(en_k, 0, 2)");
    try expectApprox(6, "en_g(a) => integral(a, 0, 2)\nen_g(3)");
    try expectApprox(std.math.pi, "integral(pi, 0, 1)");
    try expectApprox(200, "integral((en_f), 0, 2)"); // entre paréntesis es la variable
    // Un nombre que no es nada es un error, no la función 0.
    try expect(std.math.isNan(try evaluate("integral(en_nada, 0, 1)")));
    try expect(std.math.isNan(try evaluate("integral(atan2, 0, 1)")));
    for ([_][]const u8{ "deriv(x^2, 1, 2)", "integral(x^2, 0)", "deriv(x^2)", "sum(2, 1, 3, 4)" }) |src|
        try expect(std.math.isNan(try evaluate(src)));
    // `sum` como variable o función del usuario.
    try expectApprox(8, "sum = 4\nsum(2)");
    try expectApprox(5, "Plot(a, b) => a + b\nPlot(2, 3)");
}

test "Expresión en línea con errores" {
    // Un solo error, y la línea no tiene efecto.
    const bad = [_][]const u8{
        "sum(i, 1, 3, 1 +)",       "sum(i, 1, 0, 1 +)",          "sum(i, 1 +, 3, i)",
        "sum(i, 1, , i)",          "sum(i, 1, 3, )",             "sum(i, 1, 3, i, 5)",
        "integral(x^2 +, 0, 1)",   "integral(x +, 1, 1)",        "deriv(x = 3, 1)",
        "sum(i, 1, 3, i = 2)",     "sum(i, 1, 3, print(i))",     "sum(i, 1, 3, exit)",
        "sum(i, 1, 3, { break })", "sum(i, 1, 3, { return 1 })", "sum(i, 1, 3, { ans = 1 })",
        "deriv(x], 3)",            "deriv(, 3)",                 "sum(i, 1, 3",
        "sum(i, 1, 3, i",          "sum(i, 1,",                  "integral(integral(1 +, 0, x), 0, 1)",
        "sum(i, 1, 3, f(y) => y)", "deriv(x",                    "sum(i, 1, 3, (i})",
    };
    var buf: [512]u8 = undefined;
    for (bad) |expr| {
        const ctx = try h.run(try std.fmt.bufPrint(&buf, "ee = 1\nee = {s}\nee\n", .{expr}));
        if (ctx.errors != 1 or ctx.last_result.number != 1) {
            std.debug.print("{s}: {d} errores, ee = {d}\n", .{ expr, ctx.errors, ctx.last_result.number });
            return error.TestUnexpectedResult;
        }
    }
    // Se detecta antes de empezar: nada de la expresión se ejecuta.
    try expectApprox(0, "ee = 0\nsum(i, 1, 3, { ee++; 1 + })\nee");
    // Dentro de una función la detiene; en un for, lo para.
    try expect(std.math.isNan(try evaluate("ee_f(a) => { sum(i, 1, a, 1 +); 5 }\nee_f(3)")));
    try expectApprox(1, "ee = 0\nfor (ee_i in [1, 2]) { ee++; deriv(x +, 1) }\nee");
    // Sin cerrar al final de la entrada.
    for ([_][]const u8{ "3\nsum(i, 1, 2", "3\nintegral({ 1\n 2", "3\nplot(" }) |src|
        try expect((try h.run(src)).errors > 0);
    try expectApprox(5, "5");
}

test "Expresión en línea: ramas no elegidas, saltos y límites" {
    _ = try evaluate("el_n = 0\nel_f(x) => { el_n += 1; x }");
    _ = try evaluate("if (0) { sum(i, el_f(1), 3, el_f(i)) + deriv(el_f(x), 1) + integral(el_f(x), 0, 1) }");
    _ = try evaluate("1 ? 0 : sum(i, 1, 3, el_n++)\nif (0) { plot(el_f(x), 0, 1) }");
    _ = try evaluate("for (el_i in [1, 2]) { break; sum(i, 1, 3, el_n++); plot(el_f(x), 0, 1) }");
    try expectApprox(0, "el_n");
    try expectApprox(6, "for (el_i in [1, 2, 3]) { if (el_i == 3) { break }; sum(i, 1, 3, el_n++) }\nel_n");
    // Cada evaluación cuenta como una llamada: 10^12 no se llegan a hacer.
    try expect(std.math.isNan(try evaluate("sum(i, 1, 1e6, sum(j, 1, 1e6, j))")));
    try expectApprox(55, "sum(i, 1, 10, i)");
    // La recursión a través de una expresión también está limitada.
    _ = try evaluate("el_r(n) => n <= 0 ? 0 : sum(i, 1, 1, el_r(n - 1) + 1)");
    try expectApprox(50, "el_r(50)");
    try expect(std.math.isNan(try evaluate("el_r(1000)")));
    // Y el anidamiento en el propio texto.
    var buf: [1800]u8 = undefined;
    var w = std.Io.Writer.fixed(&buf);
    for (0..140) |_| try w.writeAll("sum(i,1,1,");
    try w.writeAll("1");
    for (0..140) |_| try w.writeAll(")");
    try expect(std.math.isNan(try evaluate(w.buffered())));
}

test "plot con una expresión" {
    const ctx = try h.run("plot(x^2 - 1, -2, 2)\nplot(x, 0, 1)\nplot(sqrt(x), -1, 1)\nplot(atan2(x, 1), 1, 0)\nplot(0/0, 0, 1)\nplot(x^2, 0)\n");
    try expectEqual(@as(c_int, 0), ctx.errors);
    try expectErrors(1, "plot(x +, 0, 1)\n");
    try expectApprox(60, "ep_n = 0\nplot({ ep_n++; x }, 0, 1)\nep_n");
    try expectApprox(5, "ep_f(a) => { plot(a * x, 0, 1); a }\nep_f(5)");
}

test "Comentarios y comillas no confunden a for, sum y deriv" {
    // Comentarios junto a un nombre, o con llaves, comas y puntos y comas.
    _ = try evaluate("cq_f(x) => x^2");
    try expectApprox(6, "deriv(cq_f # f(x), #, 3)");
    try expectApprox(6, "sum(cq_i # índice #, 1, 3, cq_i # , ) #)");
    try expectApprox(3, "cq_s = 0\nfor (cq_i = 0; # ; # cq_i < 3; cq_i++) # { # { cq_s += 1 }\ncq_s");
    // Donde solo hay un comentario no hay nada.
    try expectApprox(3, "for (cq_i = 0; cq_i < 3; cq_i++) { # nada # }\ncq_i");
    try expectApprox(2, "for (cq_i = 0; # siempre #; cq_i++) { cq_i == 2 ? { break } : 0 }\ncq_i");
    // La lista de un for, en varias líneas.
    try expectApprox(6, "cq_s = 0\nfor (cq_x # cada # in [1, # { #\n 2, # } #\n 3]) { cq_s += cq_x }\ncq_s");
}

test "for con algo entre la cabecera y el cuerpo" {
    const sources = [_][]const u8{
        "for (fm_i = 0; fm_i < 2; fm_i++) } { 1 }\n",
        "for (fm_i = 0; fm_i < 2; fm_i++) \"a\" { 1 }\n",
    };
    for (sources) |src| {
        const ctx = try h.run(src);
        expect(ctx.errors > 0) catch |err| {
            std.debug.print("sin error: {s}\n", .{src});
            return err;
        };
    }
}

test "Rutas con llaves, paréntesis o # dentro de un for o una función" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir = try tmp.dir.realpathAlloc(std.testing.allocator, ".");
    defer std.testing.allocator.free(dir);
    var buf: [1024]u8 = undefined;
    for ([_][]const u8{ "a}b", "a{b", "a)#b" }) |name| {
        try tmp.dir.writeFile(.{ .sub_path = name, .data = "rt_n = rt_n + 1" });
        try expectApprox(2, try std.fmt.bufPrint(&buf,
            "rt_n = 0\nfor (rt_i = 0; rt_i < 1; rt_i++) {{ cargar(\"{0s}/{1s}\") }}\nrt_f(x) => {{ cargar(\"{0s}/{1s}\"); x }}\nrt_f(1)\nrt_n",
            .{ dir, name }));
    }
}
