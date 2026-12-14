//! Utilidades compartidas por los tests: ejecutar el parser sobre un texto.
const std = @import("std");
const builtin = @import("builtin");

/// Debe coincidir con ParserContext de src/core/context.h.
pub const ParserContext = extern struct {
    last_result: f64,
    is_sub_eval: c_int,
    nlines: c_int,
    skip: c_int,
    errors: c_int,
    jump: c_int = 0,
    jump_value: f64 = 0,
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

    var ctx = ParserContext{ .last_result = 0, .is_sub_eval = 0, .nlines = 0, .skip = 0, .errors = 0 };
    if (yyparse(&ctx) != 0) return error.ParseError;
    return ctx;
}

/// Evalúa una o varias líneas (terminando con `exit`) y devuelve el último resultado.
pub fn evaluate(input: []const u8) !f64 {
    var buf: [2048]u8 = undefined;
    const source = try std.fmt.bufPrint(&buf, "{s}\nexit\n", .{input});
    return (try run(source)).last_result;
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
