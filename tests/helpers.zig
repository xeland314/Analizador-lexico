//! Utilidades compartidas por los tests: ejecutar el parser sobre un texto.
const std = @import("std");

/// Debe coincidir con ParserContext de src/core/context.h.
pub const ParserContext = extern struct {
    last_result: f64,
    is_sub_eval: c_int,
    nlines: c_int,
    skip: c_int,
};

extern fn yy_scan_string(str: [*c]const u8) ?*anyopaque;
extern fn yy_delete_buffer(buffer: *anyopaque) void;
extern fn yyparse(ctx: *ParserContext) c_int;

/// Analiza `source` tal cual y devuelve el contexto final.
/// is_sub_eval = 1 evita imprimir cada resultado durante los tests.
pub fn run(source: []const u8) !ParserContext {
    var buf: [2048]u8 = undefined;
    const text = try std.fmt.bufPrintZ(&buf, "{s}", .{source});

    const buffer = yy_scan_string(text.ptr) orelse return error.FlexError;
    defer yy_delete_buffer(buffer);

    var ctx = ParserContext{ .last_result = 0, .is_sub_eval = 1, .nlines = 0, .skip = 0 };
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
