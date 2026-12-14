//! Evaluación de expresiones: aritmética, precedencia, variables y funciones.
const std = @import("std");
const h = @import("helpers.zig");
const expect = std.testing.expect;
const evaluate = h.evaluate;
const expectApprox = h.expectApprox;

test "Operaciones básicas" {
    try expectApprox(2, "1+1");
    try expectApprox(5, "10-5");
    try expectApprox(6, "2*3");
    try expectApprox(5, "10/2");
    try expectApprox(2, "5%3");
}

test "Precedencia y agrupación" {
    try expectApprox(7, "1+2*3");
    try expectApprox(9, "(1+2)*3");
    try expectApprox(9, "[1+2]*3");
    try expectApprox(9, "{1+2}*3");
    try expectApprox(13, "1+3^2+3");
    try expectApprox(512, "2^3^2"); // ^ asocia a la derecha
    try expectApprox(-4, "-2^2"); // el signo se aplica tras la potencia
    try expectApprox(-6, "-3!"); // el factorial liga más fuerte que el signo
    try expectApprox(64, "2^3!");
    try expectApprox(1, "-+-1");
    try expectApprox(5, "|2-7|");
}

test "Comparaciones, lógica y ternario" {
    try expectApprox(1, "3 > 2");
    try expectApprox(0, "3 <= 2");
    try expectApprox(1, "2 == 2 && 1 != 0");
    try expectApprox(1, "0 || 1");
    try expectApprox(0, "1 xor 1");
    try expectApprox(1, "0 nor 0");
    try expectApprox(1, "!0");
    try expectApprox(10, "2 > 1 ? 10 : 20");
}

test "Variables y asignaciones" {
    _ = try evaluate("x = 10");
    try expectApprox(10, "x");
    try expectApprox(15, "x + 5");
    _ = try evaluate("y = x * 2");
    try expectApprox(20, "y");
    try expectApprox(15, "x += 5");
    try expectApprox(12, "x -= 3");
    try expectApprox(24, "x *= 2");
    try expectApprox(6, "x /= 4");
    try expectApprox(6, "x++");
    try expectApprox(7, "x");
    try expectApprox(8, "++x");
    try expectApprox(7, "--x");
}

test "Funciones de usuario" {
    _ = try evaluate("f(a) => {a*a}");
    try expectApprox(25, "f(5)");
    _ = try evaluate("suma(a, b) -> a + b");
    try expectApprox(30, "suma(10, 20)");
    try expectApprox(26, "f(5) + 1");
    // Los parámetros no pisan variables globales con el mismo nombre.
    _ = try evaluate("a = 100");
    try expectApprox(9, "f(3)");
    try expectApprox(100, "a");
}

test "Condicionales y bloques" {
    try expectApprox(100, "if (1) {100} else {200}");
    try expectApprox(200, "if (0) {100} else {200}");
    _ = try evaluate("a = 5");
    try expectApprox(1, "if (a > 3) {1} else {0}");
    try expectApprox(6, "{ z = 2; z * 3 }");
    try expectApprox(6, "{\n z = 2\n z * 3\n}");
    // La rama no elegida no tiene efectos.
    _ = try evaluate("w = 1");
    _ = try evaluate("if (0) { w = 50 } else { w += 1 }");
    try expectApprox(2, "w");
    _ = try evaluate("1 ? w : w++");
    try expectApprox(2, "w");
}

test "Recursión" {
    _ = try evaluate("fact(n) => { if (n <= 1) {1} else {n * fact(n-1)} }");
    try expectApprox(120, "fact(5)");
    _ = try evaluate("fib(n) => n < 2 ? n : fib(n-1) + fib(n-2)");
    try expectApprox(55, "fib(10)");
    _ = try evaluate("inf(n) => inf(n+1)");
    try expect(std.math.isNan(try evaluate("inf(0)")));
}

test "Funciones predefinidas" {
    try expectApprox(0, "sin(0)");
    try expectApprox(1, "COS(0)");
    try expectApprox(4, "sqrt(16)");
    try expectApprox(std.math.pi / 4.0, "atan2(1, 1)");
    try expectApprox(5, "hypot(3, 4)");
    try expectApprox(1, "sen(90º)");
    try expectApprox(1, "sin(90 deg)");
}

test "Literales en otras bases" {
    try expectApprox(5.5, "b\"101.1\"");
    try expectApprox(255, "h\"FF\"");
    try expectApprox(10, "o\"12\"");
    try expectApprox(1994, "r\"MCMXCIV\"");
    try expectApprox(5 + 2, "b\"101\" + t\"2\"");
}

test "ans: último resultado, de solo lectura" {
    try expectApprox(12, "5 + 1\nans * 2");
    try expectApprox(8, "x_ans = 7\nans + 1"); // también tras una asignación
    // No se puede asignar, ni con ++ ni como variable de un for.
    try expectApprox(6, "6\nans = 4\nans");
    try expectApprox(6, "6\nans++\nans");
    try expectApprox(6, "6\nfor (ans in [1, 2]) { 1 }\nans");
    // Una línea con error no lo cambia, ni los pasos internos de una función.
    try expectApprox(6, "6\n1 ++ 2\nans");
    _ = try evaluate("ans_f(x) => { y = x * 2; ans + y }");
    try expectApprox(16, "10\nans_f(3)");
    // Un parámetro puede llamarse ans.
    _ = try evaluate("ans_g(ans) => ans * 2");
    try expectApprox(100, "1\nans_g(50)");
}

test "Funciones sin argumentos" {
    const r = try evaluate("random()");
    try expect(r >= 0 and r < 1);
    try expectApprox(3, "max(1, 3, 2)");
    try expect(std.math.isNan(try evaluate("no_existe_()")));
    try expectApprox(5, "if (0) { random() } else { 5 }");
}

test "Constantes" {
    try expectApprox(std.math.pi, "pi");
    try expectApprox(std.math.e, "euler");
    _ = try evaluate("radio = 5");
    try expectApprox(2 * std.math.pi * 5, "2 * pi * radio");
}

test "else if y orden superior dentro de expresiones" {
    try expectApprox(12, "2 * if (0) {1} else if (1) {6} else {9}");
    try expectApprox(7, "1 + if (0) {1} else if (0) {2} else {6}");
    try expectApprox(3, "deriv(sin, 0) + integral(cos, 0, pi / 2) + sum(abs, -1, 0)");
    try expectApprox(2, "{ deriv(exp, 0) } + 1");
}
