//! Números complejos: imaginarios(i), operaciones, funciones y conflictos de nombres.
const std = @import("std");
const h = @import("helpers.zig");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectApprox = h.expectApprox;

/// Ejecuta `input` con la unidad `i` activada y la desactiva al terminar.
fn runWithI(input: []const u8) !h.ParserContext {
    var buf: [1024]u8 = undefined;
    defer _ = h.run("imaginarios()\n") catch {};
    return h.run(try std.fmt.bufPrint(&buf, "imaginarios(i)\n{s}\n", .{input}));
}

fn expectComplex(re: f64, im: f64, input: []const u8) !void {
    const got = (try runWithI(input)).last_result;
    if (got.list != null or !h.approxEq(re, got.number) or !h.approxEq(im, got.imag)) {
        std.debug.print("\"{s}\": esperado {d} + {d}i, obtenido {d} + {d}i\n", .{ input, re, im, got.number, got.imag });
        return error.TestExpectedComplex;
    }
}

fn expectNan(input: []const u8) !void {
    const got = (try runWithI(input)).last_result;
    try expect(std.math.isNan(got.number) and got.imag == 0);
}

test "Sin activar, nada cambia" {
    try expectApprox(5, "i = 5\ni");
    try expect(std.math.isNan(try h.evaluate("sqrt(-1)")));
    try expect(std.math.isNan(try h.evaluate("(-8)^(1/3)")));
    try expect((try h.run("2i\n")).errors > 0);
    try expectApprox(std.math.pi / 120.0, "1.5deg");
    try expectApprox(300, "3e2");
    // Una variable normal puede llamarse como el comando.
    try expectApprox(3, "imaginarios = 3\nimaginarios");
}

test "Operaciones" {
    try expectComplex(-1, 0, "i^2");
    try expectEqual(@as(f64, 0), (try runWithI("i^2")).last_result.imag); // exacto
    try expectComplex(5, 5, "(1 + 2i) * (3 - i)");
    try expectComplex(0, 1, "(1 + i) / (1 - i)");
    try expectComplex(0, -0.5, "(1 + i)^-2");
    try expectComplex(@exp(-std.math.pi / 2.0), 0, "i^i");
    try expectComplex(1, @sqrt(3.0), "(-8)^(1/3)");
    try expectComplex(-8, 0, "(-2)^3");
    try expectComplex(0, 0, "0^(1 + i)");
    try expectComplex(-1, -2, "-(1 + 2i)");
    try expectComplex(5, 0, "|3 + 4i|");
    try expectComplex(0, 2000, "2e3i");
    try expectComplex(0, 1.5, "1.5i");
    try expectComplex(0, std.math.pi / 2.0, "90i º");
    try expectComplex(1, 0, "i == i");
    try expectComplex(0, 0, "2i == 2");
    try expectComplex(1, 0, "2i != 2");
    try expectComplex(5, 0, "i ? 5 : 6");
    try expectComplex(1, 3, "z = 1 + 2i\nz += i\nz");
    try expectComplex(1, 3, "1 + 3i\nans");
}

test "Funciones" {
    try expectComplex(0, 2, "sqrt(-4)");
    try expectComplex(2, 0, "sqrt(4)");
    try expectComplex(0, std.math.pi, "log(-1)");
    try expectComplex(-1, 0, "exp(i * pi)");
    try expectComplex(0, std.math.sinh(@as(f64, 1)), "SEN(i)");
    try expectComplex(std.math.cosh(@as(f64, 1)), 0, "cos(i)");
    try expectComplex(3, 0, "re(3 + 4i)");
    try expectComplex(4, 0, "im(3 + 4i)");
    try expectComplex(3, -4, "conj(3 + 4i)");
    try expectComplex(std.math.pi / 2.0, 0, "arg(2i)");
    try expectComplex(5, 0, "abs(3 + 4i)");
    // También valen con números reales y sin activar nada.
    try expectApprox(std.math.pi, "arg(-2)");
    // Una función propia con ese nombre tiene prioridad.
    try expectApprox(8, "conj(x) => x + 1\nconj(7)");
    try expectComplex(-4, 6, "cx_f(z) => z * (2 + 0 * z)\ncx_f(-2 + 3i)");
}

test "El nombre de la unidad" {
    // Solo lectura, y la global que tapa reaparece al desactivarla.
    _ = try h.run("i = 7\n");
    try expect((try runWithI("i = 3")).errors > 0);
    try expect((try runWithI("i[0] = 3")).errors > 0);
    try expectApprox(7, "i");
    // En una función, un parámetro, un for o sum, i es la variable de siempre.
    try expectComplex(6, 0, "cx_q(i) => 2 * i\ncx_q(3)");
    try expectComplex(3, 0, "cx_g(n) => { for (i = 0; i < n; i++) { }; i }\ncx_g(3)");
    try expectComplex(14, 0, "sum(i, 1, 3, i^2)");
    try expectApprox(7, "i");
    // Otro nombre.
    const ctx = try h.run("imaginarios(j)\ni * j\nimaginarios()\n");
    try expectEqual(@as(f64, 7), ctx.last_result.imag);
    try expect((try h.run("imaginarios(j)\n3i\nimaginarios()\n")).errors > 0);
    try expectEqual(@as(f64, 0), (try h.run("imaginarios(x10)\n0x10\nimaginarios()\n")).last_result.imag);
    _ = try h.run("imaginarios(ans)\n");
    try expect(std.math.isNan(try h.evaluate("sqrt(-1)")));
    // En una rama no elegida no se activa.
    try expect(std.math.isNan(try h.evaluate("if (0) { imaginarios(i) }\nsqrt(-1)")));
}

test "Lo que no admite complejos da nan, no la parte real" {
    for ([_][]const u8{
        "(1 + 2i) < 3",   "3 >= i",       "(5 + 2i) % 3",       "(5 + i) && 1",
        "(5 + i)!",       "[1, 2] * i",   "min(5 + i, 2)",      "floor(2 + i)",
        "len(1 + i)",     "sum(1 + i)",   "media(1 + i, 3)",
        "[4, 5][1 + i]",  "round(1, i)",  "hypot(3 + i, 4)",    "re([1, 2])",
        "deriv(x^2, 1 + i)", "sum(k, 1 + i, 2, k)",
    }) |input| {
        expectNan(input) catch |err| {
            std.debug.print("no es nan: {s}\n", .{input});
            return err;
        };
    }
    // Con una expresión que da complejos se anula la línea.
    for ([_][]const u8{ "integral(x * sqrt(-1), 0, 1)", "sum(k, 1, 2, k * sqrt(-1))" }) |input|
        try expect((try runWithI(input)).errors > 0);
    // Una lista guarda nan en su lugar.
    const list = (try runWithI("[1, 2 + i]")).last_result;
    try expect(std.math.isNan(list.items()[1]));
    // x[0] = ... no deja un número a medias.
    try expectComplex(0, 2, "z = 2i\nz[0] = 3\nz");
    try expectComplex(0, 2, "z = 2i\nz[0]");
    // Sin ejecutar no hay errores.
    for ([_][]const u8{ "0 ? 2i < 1 : 7", "0 ? (-1)^0.5 < 2 : 7" }) |input| try expectComplex(7, 0, input);
}
