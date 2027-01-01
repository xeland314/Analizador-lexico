//! Utilidades compartidas por los tests: ejecutar el parser sobre un texto.
const std = @import("std");
const builtin = @import("builtin");

/// Debe coincidir con Value de src/core/value.h.
pub const Value = extern struct {
    number: f64 = 0,
    imag: f64 = 0,
    list: ?*List = null,

    /// Los elementos; un número es una lista de uno.
    pub fn items(v: *const Value) []const f64 {
        const list = v.list orelse return @as(*const [1]f64, &v.number);
        const first: [*]const f64 = @ptrFromInt(@intFromPtr(list) + std.mem.alignForward(usize, @sizeOf(List), @alignOf(f64)));
        return first[0..list.count];
    }
};

const List = extern struct { refs: c_int, count: usize, cap: usize };

/// Debe coincidir con ParserContext de src/core/context.h.
pub const ParserContext = extern struct {
    last_result: Value = .{},
    is_sub_eval: c_int,
    nlines: c_int,
    skip: c_int,
    errors: c_int,
    jump: c_int = 0,
    jump_value: Value = .{},
    in_loop: c_int = 0,
    in_function: c_int = 0,
};

extern fn yy_scan_string(str: [*c]const u8) ?*anyopaque;
extern fn yy_delete_buffer(buffer: *anyopaque) void;
extern fn yyparse(ctx: *ParserContext) c_int;

// El ejecutor de tests de Zig usa el descriptor 1 para hablar con `zig build`,
// así que la salida del programa (printf de C) se desvía a /dev/null. También
// stderr, para que los errores de sintaxis esperados no ensucien el informe.
// En macOS stdout y stderr son macros sobre estas variables.
const is_darwin = builtin.os.tag.isDarwin();
const stdout = @extern(*?*anyopaque, .{ .name = if (is_darwin) "__stdoutp" else "stdout" });
const stderr = @extern(*?*anyopaque, .{ .name = if (is_darwin) "__stderrp" else "stderr" });
extern fn fopen(path: [*:0]const u8, mode: [*:0]const u8) ?*anyopaque;
var silenced = false;

fn silenceProgramOutput() void {
    if (silenced) return;
    if (fopen("/dev/null", "w")) |devnull| {
        stdout.* = devnull;
        stderr.* = devnull;
    }
    silenced = true;
}

/// Analiza `source` tal cual y devuelve el contexto final.
/// is_sub_eval = 0: como en la consola (los resultados van a /dev/null).
pub fn run(source: []const u8) !ParserContext {
    silenceProgramOutput();
    var buf: [2048]u8 = undefined;
    const text = try std.fmt.bufPrintZ(&buf, "{s}", .{source});

    const buffer = yy_scan_string(text.ptr) orelse return error.FlexError;
    defer yy_delete_buffer(buffer);

    var ctx = ParserContext{ .is_sub_eval = 0, .nlines = 0, .skip = 0, .errors = 0 };
    if (yyparse(&ctx) != 0) return error.ParseError;
    return ctx;
}

/// Evalúa una o varias líneas (terminando con `exit`) y devuelve el último resultado.
pub fn evaluate(input: []const u8) !f64 {
    var buf: [2048]u8 = undefined;
    const source = try std.fmt.bufPrint(&buf, "{s}\nexit\n", .{input});
    return (try run(source)).last_result.number; // NaN si es una lista
}

/// Como expectApprox, cuando el resultado es una lista.
pub fn expectList(expected: []const f64, input: []const u8) !void {
    var buf: [2048]u8 = undefined;
    const ctx = try run(try std.fmt.bufPrint(&buf, "{s}\nexit\n", .{input}));
    const got = ctx.last_result.items();
    const same = got.len == expected.len and for (got, expected) |g, e| {
        if (!approxEq(e, g)) break false;
    } else true;
    if (!same) {
        std.debug.print("\"{s}\": esperado {any}, obtenido {any}\n", .{ input, expected, got });
        return error.TestExpectedList;
    }
}

pub fn approxEq(expected: f64, got: f64) bool {
    return @abs(got - expected) <= 1e-9 * @max(1.0, @abs(expected));
}

pub fn expectApprox(expected: f64, input: []const u8) !void {
    const got = try evaluate(input);
    if (!approxEq(expected, got)) {
        std.debug.print("\"{s}\": esperado {d}, obtenido {d}\n", .{ input, expected, got });
        return error.TestExpectedApproxEq;
    }
}
