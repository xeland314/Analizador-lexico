//! Tests unitarios de los módulos de src/math y src/core, llamados directamente desde Zig.
const std = @import("std");
const h = @import("helpers.zig");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const approxEq = @import("helpers.zig").approxEq;

// --- src/math/operators ---
extern fn apply_operator(op: c_int, a: f64, b: f64) f64;
const OP_EQ = 256; // Deben coincidir con OpCode en operators.h
const OP_NE = 257;
const OP_LT = 258;
const OP_LE = 259;
const OP_GT = 260;
const OP_GE = 261;
const OP_AND = 262;
const OP_OR = 263;
const OP_XOR = 264;
const OP_NOR = 265;

// --- src/math/builtins ---
extern fn factorial(x: f64) f64;
extern fn evaluate_builtin(name: [*:0]const u8, args: [*]const f64, count: c_int, out: *f64) c_int;

// --- src/math/base_conversion ---
extern fn base_from_prefix(prefix: u8) c_int;
extern fn parse_based_literal(text: [*:0]const u8, out: *f64) c_int;

// --- src/math/romans ---
const RomanLines = extern struct { // Debe coincidir con romans.h
    bars: c_int,
    lines: [5][128]u8, // ROMAN_MAX_BARS
    letters: [128]u8,
};
extern fn roman_format_lines(num: f64, out: *RomanLines) c_int;
extern fn roman_to_decimal(str: [*:0]const u8) f64;
extern fn roman_to_u64(str: [*:0]const u8) u64;

// --- src/core/symbols.zig ---
const symbols = struct {
    extern fn symbol_set(name: [*:0]const u8, value: *const h.Value) c_int;
    extern fn symbol_get(name: [*:0]const u8, out: *h.Value) void;
};

fn symbol_set(name: [*:0]const u8, value: f64) void {
    _ = symbols.symbol_set(name, &.{ .number = value });
}

fn symbol_get(name: [*:0]const u8) f64 {
    var out: h.Value = undefined;
    symbols.symbol_get(name, &out);
    return out.number;
}

extern fn symbol_exists(name: [*:0]const u8) c_int;
extern fn symbol_remove(name: [*:0]const u8) void;
extern fn function_define(name: [*:0]const u8, params: [*:0]const u8, body: [*:0]const u8) void;
extern fn function_get(name: [*:0]const u8) ?[*:0]const u8;

test "apply_operator: aritmética" {
    try expectEqual(@as(f64, 7), apply_operator('+', 3, 4));
    try expectEqual(@as(f64, -1), apply_operator('-', 3, 4));
    try expectEqual(@as(f64, 12), apply_operator('*', 3, 4));
    try expectEqual(@as(f64, 0.75), apply_operator('/', 3, 4));
    try expectEqual(@as(f64, 1), apply_operator('%', 7, 3));
    try expectEqual(@as(f64, 81), apply_operator('^', 3, 4));
    try expect(std.math.isInf(apply_operator('/', 1, 0)));
    try expect(std.math.isNan(apply_operator('?', 1, 1))); // operador desconocido
}

test "apply_operator: comparaciones y lógica" {
    const cases = [_]struct { op: c_int, a: f64, b: f64, r: f64 }{
        .{ .op = OP_EQ, .a = 2, .b = 2, .r = 1 },  .{ .op = OP_EQ, .a = 2, .b = 3, .r = 0 },
        .{ .op = OP_NE, .a = 2, .b = 3, .r = 1 },  .{ .op = OP_LT, .a = 2, .b = 3, .r = 1 },
        .{ .op = OP_LT, .a = 3, .b = 3, .r = 0 },  .{ .op = OP_LE, .a = 3, .b = 3, .r = 1 },
        .{ .op = OP_GT, .a = 3, .b = 2, .r = 1 },  .{ .op = OP_GE, .a = 2, .b = 3, .r = 0 },
        .{ .op = OP_AND, .a = 1, .b = 0, .r = 0 }, .{ .op = OP_AND, .a = 2, .b = 3, .r = 1 },
        .{ .op = OP_OR, .a = 0, .b = 0, .r = 0 },  .{ .op = OP_OR, .a = 0, .b = 5, .r = 1 },
        .{ .op = OP_XOR, .a = 1, .b = 0, .r = 1 }, .{ .op = OP_XOR, .a = 1, .b = 1, .r = 0 },
        .{ .op = OP_NOR, .a = 0, .b = 0, .r = 1 }, .{ .op = OP_NOR, .a = 1, .b = 0, .r = 0 },
    };
    for (cases) |c| try expectEqual(c.r, apply_operator(c.op, c.a, c.b));
}

fn builtin(name: [*:0]const u8, args: []const f64) ?f64 {
    var out: f64 = undefined;
    if (evaluate_builtin(name, args.ptr, @intCast(args.len), &out) == 0) return null;
    return out;
}

test "evaluate_builtin: alias e insensibilidad a mayúsculas" {
    const one = [_]f64{0.5};
    const aliases = [_][2][*:0]const u8{
        .{ "sin", "sen" },    .{ "sin", "SIN" },     .{ "sin", "Sen" },
        .{ "csc", "cosec" },  .{ "cot", "ctg" },     .{ "cot", "cotan" },
        .{ "asin", "asen" },  .{ "asin", "arcsen" }, .{ "acos", "arccos" },
        .{ "atan", "arctan" }, .{ "sinh", "senh" },  .{ "asinh", "asenh" },
        .{ "asinh", "arcsenh" }, .{ "acosh", "arccosh" }, .{ "atanh", "arctanh" },
        .{ "log", "ln" },
    };
    for (aliases) |pair| {
        const a = builtin(pair[0], &one);
        const b = builtin(pair[1], &one);
        try expect(a != null and b != null);
        if (!std.math.isNan(a.?)) try expectEqual(a.?, b.?);
    }
}

test "evaluate_builtin: valores" {
    try expect(approxEq(1, builtin("sec", &.{0}).?));
    try expect(approxEq(1, builtin("cot", &.{std.math.pi / 4.0}).?));
    try expect(approxEq(3, builtin("cbrt", &.{27}).?));
    try expect(approxEq(3, builtin("log10", &.{1000}).?));
    try expect(approxEq(10, builtin("log2", &.{1024}).?));
    try expect(approxEq(std.math.e, builtin("exp", &.{1}).?));
    try expect(approxEq(4.5, builtin("abs", &.{-4.5}).?));
    try expect(approxEq(24, builtin("gamma", &.{5}).?));
    try expect(approxEq(5, builtin("hypot", &.{ 3, 4 }).?));
    try expect(approxEq(std.math.pi / 2.0, builtin("atan2", &.{ 1, 0 }).?));
}

test "evaluate_builtin: nombre o aridad incorrectos" {
    try expectEqual(@as(?f64, null), builtin("noexiste", &.{1}));
    try expectEqual(@as(?f64, null), builtin("si", &.{1})); // prefijo de sin
    try expectEqual(@as(?f64, null), builtin("sinx", &.{1})); // sin como prefijo
    try expectEqual(@as(?f64, null), builtin("sen|cos", &.{1})); // separador del alias
    try expectEqual(@as(?f64, null), builtin("", &.{1}));
    try expectEqual(@as(?f64, null), builtin("sin", &.{ 1, 2 }));
    try expectEqual(@as(?f64, null), builtin("hypot", &.{1}));
}

test "factorial generalizado" {
    try expectEqual(@as(f64, 1), factorial(0));
    try expect(approxEq(120, factorial(5)));
    try expect(approxEq(@sqrt(std.math.pi) / 2.0, factorial(0.5)));
}

test "base_from_prefix" {
    const cases = [_]struct { c: u8, b: c_int }{
        .{ .c = 'b', .b = 2 },  .{ .c = 'B', .b = 2 },  .{ .c = 't', .b = 3 },
        .{ .c = 'c', .b = 4 },  .{ .c = 'q', .b = 5 },  .{ .c = 'p', .b = 5 },
        .{ .c = 'x', .b = 6 },  .{ .c = 's', .b = 7 },  .{ .c = 'o', .b = 8 },
        .{ .c = 'n', .b = 9 },  .{ .c = 'h', .b = 16 }, .{ .c = 'H', .b = 16 },
        .{ .c = 'r', .b = 0 },  .{ .c = 'z', .b = 0 },
    };
    for (cases) |c| try expectEqual(c.b, base_from_prefix(c.c));
}

fn based(text: [*:0]const u8) ?f64 {
    var out: f64 = undefined;
    return if (parse_based_literal(text, &out) != 0) out else null;
}

test "parse_based_literal: valores válidos" {
    try expectEqual(@as(?f64, 5), based("b\"101\""));
    try expectEqual(@as(?f64, 5.5), based("b\"101.1\""));
    try expectEqual(@as(?f64, 0.75), based("b\"0.11\""));
    try expectEqual(@as(?f64, 8), based("t\"22\""));
    try expectEqual(@as(?f64, 15), based("c\"33\""));
    try expectEqual(@as(?f64, 24), based("q\"44\""));
    try expectEqual(@as(?f64, 35), based("x\"55\""));
    try expectEqual(@as(?f64, 48), based("s\"66\""));
    try expectEqual(@as(?f64, 63), based("o\"77\""));
    try expectEqual(@as(?f64, 80), based("n\"88\""));
    try expectEqual(@as(?f64, 255), based("h\"FF\""));
    try expectEqual(@as(?f64, 255), based("H\"ff\""));
    try expectEqual(@as(?f64, 255.5), based("h\"fF.8\""));
}

test "parse_based_literal: dígitos fuera de la base" {
    try expectEqual(@as(?f64, null), based("b\"2\""));
    try expectEqual(@as(?f64, null), based("b\"1.2\""));
    try expectEqual(@as(?f64, null), based("t\"3\""));
    try expectEqual(@as(?f64, null), based("o\"8\""));
    try expectEqual(@as(?f64, null), based("n\"9\""));
    try expectEqual(@as(?f64, null), based("x\"A\""));
}

/// Las líneas de un romano (rayas de arriba abajo y luego letras) unidas con '\n'.
fn roman(num: f64, buf: []u8) ?[]const u8 {
    var r: RomanLines = undefined;
    if (roman_format_lines(num, &r) != 0) return null;
    var w = std.io.Writer.fixed(buf);
    for (r.lines[0..@intCast(r.bars)]) |*line| {
        w.print("{s}\n", .{std.mem.sliceTo(line, 0)}) catch return null;
    }
    w.print("{s}", .{std.mem.sliceTo(&r.letters, 0)}) catch return null;
    return w.buffered();
}

test "roman: romano clásico, sin rayas" {
    var buf: [1024]u8 = undefined;
    try expectEqualStrings("NULLA", roman(0, &buf).?);
    try expectEqualStrings("I", roman(1, &buf).?);
    try expectEqualStrings("IV", roman(4, &buf).?);
    try expectEqualStrings("IX", roman(9, &buf).?);
    try expectEqualStrings("XLIX", roman(49, &buf).?);
    try expectEqualStrings("MCMXCIV", roman(1994, &buf).?);
    try expectEqualStrings("MMM", roman(3000, &buf).?);
    try expectEqualStrings("MMMCMXCIX", roman(3999, &buf).?);
    try expectEqualStrings("XIV", roman(14.9, &buf).?); // solo la parte entera
    try expectEqualStrings("-XIV", roman(-14, &buf).?);
    try expectEqualStrings("NULLA", roman(-0.7, &buf).?);
}

test "roman: miles con una raya encima" {
    var buf: [1024]u8 = undefined;
    try expectEqualStrings(
        \\__
        \\IV
    , roman(4000, &buf).?);
    try expectEqualStrings(
        \\_
        \\V
    , roman(5000, &buf).?);
    try expectEqualStrings(
        \\___
        \\XIICCCXLV
    , roman(12345, &buf).?);
    try expectEqualStrings(
        \\__
        \\IVI
    , roman(4001, &buf).?);
    try expectEqualStrings(
        \\______
        \\CMXCIXCMXCIX
    , roman(999_999, &buf).?);
    // El signo desplaza las rayas una columna.
    try expectEqualStrings(
        \\ __
        \\-IV
    , roman(-4000, &buf).?);
}

test "roman: millones con dos rayas apiladas" {
    var buf: [1024]u8 = undefined;
    try expectEqualStrings(
        \\_
        \\_
        \\I
    , roman(1_000_000, &buf).?);
    try expectEqualStrings(
        \\_
        \\_
        \\II
    , roman(1_000_001, &buf).?);
    try expectEqualStrings(
        \\_
        \\_______
        \\ICMXCIV
    , roman(1_994_000, &buf).?);
    try expectEqualStrings(
        \\__
        \\___
        \\IVV
    , roman(4_005_000, &buf).?);
    // Un grupo de miles vacío no añade letras, pero los millones conservan sus dos rayas.
    try expectEqualStrings(
        \\_
        \\_
        \\IV
    , roman(1_000_005, &buf).?);
}

test "roman: tantas líneas de rayas como niveles de ×1000" {
    var buf: [1024]u8 = undefined;
    try expectEqualStrings(
        \\__
        \\___
        \\_________
        \\IIICMXCIV
    , roman(2_001_994_000, &buf).?);
    try expectEqualStrings(
        \\_
        \\_
        \\_
        \\I
    , roman(1e9, &buf).?);
    try expectEqualStrings(
        \\_
        \\_
        \\_
        \\_
        \\I
    , roman(1e12, &buf).?);
    try expectEqualStrings(
        \\___
        \\___
        \\___
        \\___
        \\___
        \\III
    , roman(3e15, &buf).?);
    try expectEqualStrings(
        \\ _
        \\ _
        \\ _
        \\-V
    , roman(-5e9, &buf).?);

    // Número de líneas de rayas según la magnitud.
    var r: RomanLines = undefined;
    const cases = [_]struct { n: f64, bars: c_int }{
        .{ .n = 3999, .bars = 0 }, .{ .n = 4000, .bars = 1 },   .{ .n = 999_999, .bars = 1 },
        .{ .n = 1e6, .bars = 2 },  .{ .n = 999_999_999, .bars = 2 }, .{ .n = 1e9, .bars = 3 },
        .{ .n = 1e12, .bars = 4 }, .{ .n = 1e15, .bars = 5 },   .{ .n = 9_007_199_254_740_991, .bars = 5 },
    };
    for (cases) |c| {
        try expectEqual(@as(c_int, 0), roman_format_lines(c.n, &r));
        try expectEqual(c.bars, r.bars);
    }
}

test "roman: cada línea de rayas cubre a la de arriba" {
    // Cada línea cubre a la de arriba: la de k rayas incluye todos los grupos >= k.
    var r: RomanLines = undefined;
    try expectEqual(@as(c_int, 0), roman_format_lines(3_888_888_888_888, &r));
    var prev: usize = 0;
    for (r.lines[0..@intCast(r.bars)]) |*line| {
        const len = std.mem.sliceTo(line, 0).len;
        try expect(len > prev);
        prev = len;
    }
    try expect(prev < std.mem.sliceTo(&r.letters, 0).len); // las unidades no llevan raya
}

test "roman: solo ASCII (sin glifos ni caracteres combinantes)" {
    var buf: [1024]u8 = undefined;
    for ([_]f64{ 0, 4000, 9000, 49_000, 400_000, 4e6, 3_999_999_999, 9_007_199_254_740_991 }) |n| {
        for (roman(n, &buf).?) |c| try expect(c < 0x80);
    }
}

test "roman: límites (|n| < 2^53)" {
    var buf: [1024]u8 = undefined;
    const max: f64 = 9_007_199_254_740_991; // 2^53 - 1
    try expect(roman(max, &buf) != null);
    try expect(roman(-max, &buf) != null);
    // Con decimales solo cuenta la parte entera (2^52 - 0.5 sí es representable).
    var buf2: [1024]u8 = undefined;
    try expectEqualStrings(roman(4_503_599_627_370_495, &buf2).?, roman(4_503_599_627_370_495.5, &buf).?);
    try expectEqual(@as(?[]const u8, null), roman(9_007_199_254_740_992, &buf)); // 2^53
    try expectEqual(@as(?[]const u8, null), roman(-9_007_199_254_740_992, &buf));
    try expectEqual(@as(?[]const u8, null), roman(1e16, &buf));
    try expectEqual(@as(?[]const u8, null), roman(4e18 - 1, &buf)); // antes daba letras erróneas
    try expectEqual(@as(?[]const u8, null), roman(-4e18, &buf));
    try expectEqual(@as(?[]const u8, null), roman(std.math.inf(f64), &buf));
    try expectEqual(@as(?[]const u8, null), roman(std.math.nan(f64), &buf));
}

test "roman_to_decimal" {
    try expectEqual(@as(f64, 1994), roman_to_decimal("MCMXCIV"));
    try expectEqual(@as(f64, 3214), roman_to_decimal("mmmCCXIV"));
    try expectEqual(@as(f64, 2), roman_to_decimal("Ii"));
    try expectEqual(@as(f64, 4000), roman_to_decimal("MN")); // N = 5 000
    try expectEqual(@as(f64, 15000), roman_to_decimal("ON"));
    try expectEqual(@as(f64, 1_000_000), roman_to_decimal("S"));
    try expectEqual(@as(f64, 100_000_000), roman_to_decimal("Y"));
    try expectEqual(@as(f64, 5), roman_to_decimal("V\"")); // ignora la comilla final
    try expectEqual(@as(f64, 0), roman_to_decimal(""));
}

test "roman_to_u64: entero exacto en 64 bits" {
    try expectEqual(@as(u64, 1994), roman_to_u64("MCMXCIV"));
    try expectEqual(@as(u64, 399_999_999), roman_to_u64("YYYUYSUQSOQMOCMXCIX")); // mayor literal r"..."
    try expectEqual(@as(f64, 399_999_999), roman_to_decimal("YYYUYSUQSOQMOCMXCIX"));
    try expectEqual(@as(u64, 0), roman_to_u64(""));
}

test "roman: ida y vuelta" {
    var r: RomanLines = undefined;
    var n: f64 = 1;
    while (n < 4000) : (n += 1) {
        try expectEqual(@as(c_int, 0), roman_format_lines(n, &r));
        try expectEqual(n, roman_to_decimal(@ptrCast(&r.letters)));
    }
}

/// Reconstruye el entero a partir de las líneas: cada grupo de letras vale
/// lo que dice el romano clásico por 1000^(rayas sobre él).
fn roman_lines_value(r: *const RomanLines) u64 {
    const letters = std.mem.sliceTo(&r.letters, 0);
    const bars: usize = @intCast(r.bars);
    var total: u64 = 0;
    var start: usize = if (letters.len > 0 and letters[0] == '-') 1 else 0;
    var k: usize = bars;
    while (true) : (k -= 1) {
        // Fin del grupo con k rayas: largo de la línea con k rayas (o todas las letras si k = 0).
        const end = if (k == 0) letters.len else std.mem.sliceTo(&r.lines[bars - k], 0).len;
        var group: [128:0]u8 = undefined;
        @memcpy(group[0 .. end - start], letters[start..end]);
        group[end - start] = 0;
        total += roman_to_u64(&group) * std.math.pow(u64, 1000, k);
        start = end;
        if (k == 0) break;
    }
    return total;
}

test "roman: ida y vuelta exacta con valores grandes" {
    var r: RomanLines = undefined;
    const cases = [_]u64{
        4000,                  1_234_567,             3_888_888_888_888,
        1_000_000_000_000_001 / 1000, 9_007_199_254_740_991, 9_007_199_254_740_990,
        8_999_999_999_999_999,
    };
    for (cases) |n| {
        try expectEqual(@as(c_int, 0), roman_format_lines(@floatFromInt(n), &r));
        try expectEqual(n, roman_lines_value(&r));
    }

    // El máximo, letra a letra: 9|007|199|254|740|991 con 5..0 rayas.
    var buf: [1024]u8 = undefined;
    try expectEqualStrings(
        \\__
        \\_____
        \\__________
        \\_______________
        \\____________________
        \\IXVIICXCIXCCLIVDCCXLCMXCI
    , roman(9_007_199_254_740_991, &buf).?);
}

test "Tabla de símbolos" {
    try expectEqual(@as(c_int, 0), symbol_exists("__t_sym"));
    try expectEqual(@as(f64, 0), symbol_get("__t_sym")); // inexistente vale 0
    symbol_set("__t_sym", 3.5);
    try expectEqual(@as(c_int, 1), symbol_exists("__t_sym"));
    try expectEqual(@as(f64, 3.5), symbol_get("__t_sym"));
    symbol_set("__t_sym", -1);
    try expectEqual(@as(f64, -1), symbol_get("__t_sym"));
    symbol_remove("__t_sym");
    try expectEqual(@as(c_int, 0), symbol_exists("__t_sym"));
    symbol_remove("__t_sym"); // eliminar dos veces no falla

    // La clave se copia: modificar el buffer original no afecta a la tabla.
    var name = "__t_tmp".*;
    symbol_set(&name, 9);
    name[0] = 'X';
    try expectEqual(@as(f64, 9), symbol_get("__t_tmp"));
    symbol_remove("__t_tmp");
}

test "Tabla de funciones" {
    try expectEqual(@as(?[*:0]const u8, null), function_get("__t_fn"));
    function_define("__t_fn", "a,b", "a+b");
    try expectEqualStrings("a,b|a+b", std.mem.span(function_get("__t_fn").?));
    function_define("__t_fn", "x", "x*2"); // redefinir reemplaza
    try expectEqualStrings("x|x*2", std.mem.span(function_get("__t_fn").?));
}

extern fn builtin_exists(name: [*:0]const u8) c_int;

const nan = std.math.nan(f64);

fn esNan(x: ?f64) bool {
    return x != null and std.math.isNan(x.?);
}

test "builtins: floor, ceil, trunc, round" {
    try expectEqual(@as(f64, -3), builtin("floor", &.{-2.5}).?);
    try expectEqual(@as(f64, -2), builtin("ceil", &.{-2.5}).?);
    try expectEqual(@as(f64, -2), builtin("trunc", &.{-2.9}).?);
    try expectEqual(@as(f64, 3), builtin("round", &.{2.5}).?);
    try expectEqual(@as(f64, -3), builtin("REDONDEAR", &.{-2.5}).?);
}

test "builtins: round con decimales" {
    try expect(approxEq(3.14, builtin("round", &.{ 3.14159, 2 }).?));
    try expect(approxEq(1200, builtin("round", &.{ 1234, -2 }).?));
    try expectEqual(@as(f64, 0), builtin("round", &.{ 1234, -400 }).?);
    try expectEqual(@as(f64, 1e300), builtin("round", &.{ 1e300, 10 }).?); // 10^n no desborda
    try expectEqual(@as(f64, 1.5), builtin("round", &.{ 1.5, 400 }).?);
    try expect(esNan(builtin("round", &.{ 1.5, 0.5 })));
    try expect(esNan(builtin("round", &.{ 1.5, nan })));
    try expect(std.math.isInf(builtin("round", &.{ std.math.inf(f64), 2 }).?));
}

test "builtins: min y max" {
    try expectEqual(@as(f64, -2), builtin("min", &.{ 3, -2, 7 }).?);
    try expectEqual(@as(f64, 7), builtin("max", &.{ 3, -2, 7 }).?);
    try expectEqual(@as(f64, 5), builtin("max", &.{5}).?);
    try expect(esNan(builtin("min", &.{ 1, nan, 2 })));
    try expect(esNan(builtin("max", &.{ nan, 1 })));
    try expectEqual(@as(?f64, null), builtin("min", &.{}));
}

test "builtins: gcd y lcm" {
    try expectEqual(@as(f64, 6), builtin("gcd", &.{ 12, 18 }).?);
    try expectEqual(@as(f64, 4), builtin("mcd", &.{ 12, -8, 20 }).?);
    try expectEqual(@as(f64, 0), builtin("gcd", &.{ 0, 0 }).?);
    try expectEqual(@as(f64, 5), builtin("gcd", &.{ 0, 5 }).?);
    try expectEqual(@as(f64, 7), builtin("gcd", &.{-7}).?);
    try expectEqual(@as(f64, 36), builtin("lcm", &.{ 12, 18 }).?);
    try expectEqual(@as(f64, 60), builtin("mcm", &.{ 3, -4, 5 }).?);
    try expectEqual(@as(f64, 0), builtin("lcm", &.{ 0, 5 }).?);
    try expectEqual(@as(f64, 0), builtin("lcm", &.{ 5, 0, 7 }).?);
    try expect(esNan(builtin("gcd", &.{ 1.5, 3 })));
    try expect(esNan(builtin("gcd", &.{ std.math.inf(f64), 3 })));
    try expect(esNan(builtin("gcd", &.{ nan, 3 })));
    try expect(esNan(builtin("gcd", &.{ 9007199254740992.0, 2 })));
    try expectEqual(@as(f64, 9007199254740991.0), builtin("gcd", &.{ 9007199254740991.0, 9007199254740991.0 }).?);
    try expect(esNan(builtin("lcm", &.{ 1.5, 2 })));
    try expect(esNan(builtin("lcm", &.{ 9007199254740881.0, 9007199254740847.0 }))); // supera 2^53 - 1
    try expect(esNan(builtin("lcm", &.{ 0, 1e300 })));
}

test "builtins: ncr y npr" {
    try expectEqual(@as(f64, 2598960), builtin("ncr", &.{ 52, 5 }).?);
    try expectEqual(@as(f64, 126410606437752), builtin("ncr", &.{ 50, 25 }).?);
    try expectEqual(@as(f64, 1), builtin("ncr", &.{ 7, 0 }).?);
    try expectEqual(@as(f64, 1), builtin("ncr", &.{ 7, 7 }).?);
    try expectEqual(@as(f64, 0), builtin("ncr", &.{ 3, 5 }).?);
    try expectEqual(@as(f64, 120), builtin("npr", &.{ 5, 5 }).?);
    try expectEqual(@as(f64, 60), builtin("npr", &.{ 5, 3 }).?);
    try expectEqual(@as(f64, 1), builtin("npr", &.{ 5, 0 }).?);
    try expectEqual(@as(f64, 0), builtin("npr", &.{ 3, 5 }).?);
    try expect(approxEq(1.0089134454556419e29, builtin("ncr", &.{ 100, 50 }).? / 1.0));
    // El resultado cabe aunque el producto intermedio desborde.
    try expect(std.math.isFinite(builtin("ncr", &.{ 1029, 514 }).?));
    try expect(esNan(builtin("ncr", &.{ -1, 2 })));
    try expect(esNan(builtin("ncr", &.{ 5, 1.5 })));
    try expect(esNan(builtin("npr", &.{ 5, -1 })));
    try expect(esNan(builtin("npr", &.{ 2.5, 1 })));
    try expect(esNan(builtin("ncr", &.{ nan, 1 })));
    // Deben terminar al momento (cortan al llegar a infinito).
    try expect(std.math.isInf(builtin("npr", &.{ 1e15, 1e14 }).?));
    try expect(std.math.isInf(builtin("ncr", &.{ 1e15, 5e14 }).?));
    try expect(std.math.isInf(builtin("ncr", &.{ 2000, 1000 }).?));
}

test "builtins: random" {
    var i: usize = 0;
    var distintos = false;
    var prev: f64 = -1;
    while (i < 1000) : (i += 1) {
        const u = builtin("random", &.{}).?;
        try expect(u >= 0 and u < 1);
        if (u != prev and prev >= 0) distintos = true;
        prev = u;
        const v = builtin("aleatorio", &.{ -5, 5 }).?;
        try expect(v >= -5 and v < 5);
    }
    try expect(distintos);
    try expectEqual(@as(f64, 2), builtin("random", &.{ 2, 2 }).?);
    const grande = builtin("random", &.{ -1.7e308, 1.7e308 }).?;
    try expect(std.math.isFinite(grande));
    try expect(esNan(builtin("random", &.{ 0, std.math.inf(f64) })));
    try expectEqual(@as(?f64, null), builtin("random", &.{1}));
}

test "builtins: builtin_exists" {
    try expectEqual(@as(c_int, 1), builtin_exists("sin"));
    try expectEqual(@as(c_int, 1), builtin_exists("RANDOM"));
    try expectEqual(@as(c_int, 1), builtin_exists("mcm"));
    try expectEqual(@as(c_int, 1), builtin_exists("round"));
    try expectEqual(@as(c_int, 0), builtin_exists("noexiste"));
    try expectEqual(@as(c_int, 0), builtin_exists(""));
    try expectEqual(@as(c_int, 0), builtin_exists("si"));
    // Una función de una variable sigue reconocible con un argumento.
    try expect(builtin("sin", &.{0}) != null);
}
