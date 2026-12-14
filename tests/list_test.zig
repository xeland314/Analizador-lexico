//! Listas como valores: literales, índices, operaciones, funciones y errores.
const std = @import("std");
const h = @import("helpers.zig");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const evaluate = h.evaluate;
const expectApprox = h.expectApprox;
const expectList = h.expectList;

fn expectNan(input: []const u8) !void {
    const ctx = try h.run(input);
    try expect(ctx.last_result.list == null);
    try expect(std.math.isNan(ctx.last_result.number));
}

test "Literales, índices y copia" {
    try expectList(&.{ 1, 4, 3 }, "l = [1, 2^2, 1 + 2]\nl");
    try expectList(&.{}, "[]");
    try expectApprox(1, "l[0]");
    try expectApprox(3, "l[len(l) - 1]");
    try expectApprox(5, "[4, 5][1]");
    try expectApprox(4, "(l + 1)[2]");
    // w = v copia: cambiar una no altera la otra.
    try expectList(&.{ 1, 4, 3 }, "m = l\nm[0] = 9\nl");
    try expectList(&.{ 9, 4, 3 }, "m");
    try expectList(&.{ 9, 4, 3 }, "m\nans");
    try expectApprox(4, "m\nans[1]");
}

test "Un elemento es un número: [ ] sigue agrupando" {
    try expectApprox(9, "[1 + 2] * 3");
    try expectApprox(5, "[5]");
    try expectApprox(5, "[[5]][0]");
    try expectList(&.{ 2, 4 }, "[[1, 2]] * 2");
    try expectApprox(7, "u = [5]\nu[0] = 7\nu");
    try expectApprox(1, "len(u)");
    try expectApprox(7, "s = 0\nfor (x in u) { s += x }\ns");
    try expectList(&.{ 8, 9 }, "u + [1, 2]");
}

test "Asignar elementos" {
    _ = try evaluate("p = [1, 2, 3]");
    try expectApprox(10, "p[0] = 10");
    try expectApprox(12, "p[0] += 2");
    try expectApprox(12, "p[0]++");
    try expectApprox(14, "++p[0]");
    try expectApprox(1, "--p[1]");
    try expectApprox(9, "p[2] *= p[2]");
    try expectList(&.{ 14, 1, 9 }, "p");
    try expectList(&.{ 15, 2, 10 }, "p += 1\np");
    try expectList(&.{ 16, 3, 11 }, "p++\np");
    // En la rama no elegida, nada.
    try expectList(&.{ 16, 3, 11 }, "if (0) { p[0] = 1; p[9]++; p = [1, 2] + [1, 2, 3] }\np");
}

test "Operaciones elemento a elemento" {
    try expectList(&.{ 4, 6 }, "[1, 2] + [3, 4]");
    try expectList(&.{ 2, 4 }, "2 * [1, 2]");
    try expectList(&.{ 1, 4, 9 }, "[1, 2, 3]^2");
    try expectList(&.{ 2, 4, 8 }, "2^[1, 2, 3]");
    try expectList(&.{ -1, 2 }, "-[1, -2]");
    try expectList(&.{ 1, 2 }, "|[1, -2]|");
    try expectList(&.{ 1, 2, 6 }, "[1, 2, 3]!");
    try expectList(&.{ 0, 1 }, "![1, 0]");
    try expectList(&.{ 0, 1 }, "[1, 2] > 1");
    try expectList(&.{ 1, 0 }, "[1, 2] == [1, 3]");
    try expectList(&.{}, "[] * 2");
    // El índice liga más que el signo, la potencia y el factorial.
    try expectApprox(-8, "-[1, 2][1]^3");
    try expectApprox(8, "2^[1, 3][1]");
    try expectApprox(6, "[1, 3][1]!");
    try expectApprox(3, "0 ? 1 : [2, 3][1]");
}

test "Funciones" {
    _ = try evaluate("q = [3, 1, 2]");
    try expectApprox(3, "LEN(q)");
    try expectApprox(0, "len([])");
    try expectApprox(1, "min(q)");
    try expectApprox(10, "max(q, 10, [4, 5])");
    try expectApprox(6, "mcm(q)");
    try expectApprox(2, "media(q)");
    try expectApprox(3, "media(1, 2, 6)");
    try expectApprox(6, "sum(q)");
    try expectApprox(0, "sum([])");
    try expectList(&.{ 1, 2, 3 }, "ordenar(q)");
    try expectList(&.{ 3, 1, 2 }, "q");
    try expectList(&.{ 2, 3 }, "sqrt([4, 9])");
    try expectList(&.{ 1.23, 4.57 }, "round([1.234, 4.567], 2)");
    try expectList(&.{ 1.2, 4.57 }, "round([1.234, 4.567], [1, 2])");
    try expectApprox(14, "sum(i, 0, 2, q[i]^2)");
    // NaN al final.
    try expectApprox(1, "ordenar([0/0, 1])[0]");
}

test "Listas en funciones de usuario y bucles" {
    _ = try evaluate("dot(a, b) => sum(a * b)\nceros(a) => { a[0] = 0; return a }");
    try expectApprox(11, "dot([1, 2], [3, 4])");
    try expectList(&.{ 0, 2 }, "r = [1, 2]\nceros(r)");
    try expectList(&.{ 1, 2 }, "r"); // el parámetro es una copia
    try expectApprox(2, "ceros(r)[1]");
    _ = try evaluate("lug(n) => { t = [n, n + 1]; for (x in t) { if (x > n) { return t * x } } }");
    try expectList(&.{ 6, 9 }, "lug(2)");
    // Sobre una variable o una expresión; cambiarla dentro no altera las vueltas.
    try expectApprox(3, "s = 0\nfor (x in r) { s += x; r[1] = 50 }\ns");
    try expectApprox(5, "s = 0\nfor (x in [1, 2]^2) { s += x }\ns");
    try expectApprox(6, "s = 0\nfor (x in [1,\n 2,\n 3]) { s += x }\ns");
    try expectApprox(7, "s = 7\nfor (x in []) { s = 0 }\ns");
    try expectApprox(7, "for (x in) { s = 0 }\nfor (x inr) { s = 0 }\ns");
}

test "Una función propia con el nombre de una de listas sigue valiendo" {
    _ = try evaluate("ordenar(a) => a + 1");
    try expectApprox(4, "ordenar(3)");
    _ = try evaluate("media = 5");
    try expectApprox(15, "media(3)"); // producto, como con cualquier variable
    try expectApprox(2, "media([1, 3])");
}

test "Errores: un mensaje y nan, sin romper la sesión" {
    _ = try evaluate("e = [1, 2]");
    for ([_][]const u8{
        "e[2]",             "e[-1]",          "e[0.5]",
        "e[0/0]",           "e[e]",           "[][0]",
        "5[1]",             "e + [1, 2, 3]",  "min([])",
        "media([])",        "len()",          "len(e, e)",
        "atan2(e, [1, 2, 3])", "integral(x, e, 1)",
        "sum(i, e, 3, i)",
    }) |input| {
        errdefer std.debug.print("{s}\n", .{input});
        try expectNan(input);
    }
    // Asignar fuera de rango, una lista como elemento o en una variable que no
    // existe cuenta como error y no cambia nada. También derivar una lista.
    for ([_][]const u8{ "e[2] = 1", "e[0] = [1, 2]", "nada_[0] = 1", "ans[0] = 1", "e[5]++", "deriv(e, 1)" }) |input| {
        errdefer std.debug.print("{s}\n", .{input});
        try expectEqual(@as(c_int, 1), (try h.run(input)).errors);
    }
    try expectList(&.{ 1, 2 }, "e");
    // Una lista como condición es falsa.
    try expectApprox(2, "if (e) { 1 } else { 2 }");
    try expectApprox(5, "[1, , 2]\n[1, 2\n[, 1]\n[1,]\n5");
}
