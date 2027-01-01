//! Fuzzing del parser: cualquier secuencia de bytes debe analizarse sin
//! colgarse ni romper la memoria (los errores de sintaxis son esperables).
//!
//! Con `zig build test` solo se ejecuta el corpus; con `zig build test --fuzz`
//! (o `make fuzz`) el fuzzer de Zig genera entradas sin parar.
const std = @import("std");
const h = @import("helpers.zig");

/// Entradas de partida: un poco de cada construcción del lenguaje y los
/// casos que en su día rompieron algo (ver tests de regresión más abajo).
const corpus = [_][]const u8{
    "1+2*3",
    "x = 5\nx += 2\nx++\n--x",
    "f(a, b) => a * b + 1\nf(2, 3)",
    "if (x > 1) { y = 1 } else { y = 2 }",
    "0 ? 1 : 2",
    "convertir(1e300)\nbin(-1/0)\nrom(0/0)",
    "b\"101.1\" + h\"FF\" + r\"MMXXIV\" + o\"17\"",
    "sin(90º) + atan2(1, 2) + 5!",
    "# comentario # tabla_de_valores",
    "{ a = 1; b = 2\n a + b }",
    "g(x) => g(x) + g(x)\ng(1)",
    "if (0) { 1 + }\nm = 4",
    "1e300 && 1 || -1e300 xor (0/0)",
    "((((((((((1))))))))))",
    "x y z ) ( } { ] [",
    "12abc _ . @ \"",
    "for (i = 0; i < 3; i++) { for (j in [1, 2]) { s += i * j } }",
    "for (x in []) { 1 }\nfor (;;) { }\nfor (i = 0; i <",
    "for (x in [1, , 2]) { print(x) }\nfor (i) { }\nfor (i = 0; i < 2; i++) i",
    "if (0) {1} else if (1) { for (k in [1]) { k } } else {3}",
    "sq(x) => x^2\nderiv(sq, 1) + integral(sin, 0, pi) + sum(sq, 1, 1e9)",
    "plot(sin, -1/0, 0/0)\nplot(log, -1, 0)\nplot(nada, 1, 2)",
    "for (i = 0; i < 9; i++) { if (i == 5) { break; i = 1 }; i % 2 ? { continue } : i }",
    "f(n) => { for (;;) { for (j in [1, 2]) { if (j == n) { return j * 2; 1 } }; return }; 3 }\nf(2)\nf(5)",
    "{ return 5; x = 1\n break }\n1 + { continue }\nfor (i in [{ break }]) { return 1 }\nbreak = 2",
    "sum(i, 1, 9, i^2) + integral(atan2(x, 1), 0, 1) + deriv(x^2, 3)\nplot(x^2 - 1, -2, 2)",
    "f(a) => integral(sum(i, 1, 3, { t = i; t * x * a }), 0, 1)\nf(2)\nsum(i, 1, 3, i = 2)",
    "sum(i, 1, 3, 1 +)\nsum(i, , )\nderiv(x], 3)\nintegral({ 1\n 2 }, 0, 1)\nplot(x # , #, 0, 1)",
    "sum(i, 1, 3, { return i; break })\nsum(2, 3)\nsum(\nplot(x, 0",
    "v = [1, 2, 3]\nw = v\nw[0] += v[2]\nv[9]++\n--w[1]\nv * w - [1, 2]\n[v, []][0]",
    "f(a) => { a[0] = 9; return a }\nfor (x in f([1, 2])) { 0 ? [1, x] : [x, 1][x] }\nsum(f([])) + ordenar([2, 1])",
    "if ([1, 2]) { [1, } else { [2, 3][1]! }\n2^[1, 2][0]^[3\n{ [1, 2]; v = [3, 4] }[1] = 2",
    "cargar(\"no_existe.txt\")\ncargar(\"\")",
    "imaginarios(i)\nz = 3 - 2.5i\nz^2 / i + [1, z]\nsqrt(-z) < 1e3i\nsum(i, 1, 3, i)\nz[0] = i\nimaginarios()",
    "f(x) = x^2\nf(x) == 4\nf(3) = 2\n) = 1\n(x) = 2\nif (x) = 3\nf(a, b) = {\n a\n b }\nf(x) =",
    "exit",
};

fn parseAnything(_: void, input: []const u8) anyerror!void {
    // Se recorta la entrada para que quepa en el buffer de h.run, los NUL
    // (que cortarían la cadena de C) pasan a ser espacios y se termina con
    // "\nexit\n" para que el parser no espere más líneas.
    const max = 1024;
    var buf: [max + 8]u8 = undefined;
    const len = @min(input.len, max);
    for (input[0..len], buf[0..len]) |c, *out| out.* = if (c == 0) ' ' else c;
    const tail = "\nexit\n";
    @memcpy(buf[len..][0..tail.len], tail);

    _ = h.run(buf[0 .. len + tail.len]) catch |err| switch (err) {
        error.ParseError => {}, // entrada inválida: es lo normal aquí
        else => return err,
    };
}

test "fuzz: el parser acepta cualquier entrada" {
    try std.testing.fuzz({}, parseAnything, .{ .corpus = &corpus });
}

test "Regresión: error de sintaxis dentro de una rama no elegida" {
    // El error descartaba la regla que restaba ctx->skip, así que todas las
    // asignaciones posteriores se ignoraban en silencio.
    _ = try h.evaluate("if (0) { 1 + }\nreg_skip_a = 4");
    try h.expectApprox(4, "reg_skip_a");
    _ = try h.evaluate("0 ? q = : 2\nreg_skip_b = 5");
    try h.expectApprox(5, "reg_skip_b");
    try std.testing.expectEqual(@as(c_int, 0), (try h.run("if (0) { ) }\n1\nexit\n")).skip);
}

test "Regresión: recursión exponencial termina" {
    // Cada nivel llamaba dos veces: 2^128 llamadas antes de cortar.
    _ = try h.evaluate("reg_exp(x) => reg_exp(x) + reg_exp(x)");
    try std.testing.expect(std.math.isNan(try h.evaluate("reg_exp(1)")));
    // Después de abortar, las funciones vuelven a funcionar.
    _ = try h.evaluate("reg_doble(x) => 2 * x");
    try h.expectApprox(6, "reg_doble(3)");
}

test "Regresión: valores fuera de rango en operadores lógicos y conversiones" {
    // (int)1e300 era comportamiento indefinido; ahora vale INT_MIN como en x86.
    try h.expectApprox(1, "1e300 && 1");
    try h.expectApprox(1, "-1e300 || 0");
    try h.expectApprox(0, "!1e300");
    try h.expectApprox(0, "!(0/0)");
    try h.expectApprox(0, "1e300 nor 0");
    try h.expectApprox(-2147483648 ^ 3, "1e300 xor 3");
    try h.expectApprox(2, "3.7 xor 1");
    // Convertir a otra base un número que no cabe en 64 bits.
    _ = try h.evaluate("bin(1e300)\nhex(-1/0)\noct(0/0)\nconvertir(1e20)");
}
