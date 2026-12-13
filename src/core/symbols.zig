//! Tabla de símbolos (variables) y de funciones de usuario, exportadas a C.
const std = @import("std");
const builtin = @import("builtin");

const allocator = std.heap.c_allocator;

var variables = std.StringHashMap(f64).init(allocator);
var functions = std.StringHashMap([]const u8).init(allocator);

/// Inserta o reemplaza `key`, duplicando la clave solo la primera vez.
fn put(comptime V: type, map: *std.StringHashMap(V), key: []const u8, value: V) bool {
    if (map.getPtr(key)) |slot| {
        slot.* = value;
        return true;
    }
    const owned = allocator.dupe(u8, key) catch return false;
    map.put(owned, value) catch {
        allocator.free(owned);
        return false;
    };
    return true;
}

/// Último resultado mostrado. No está en la tabla: es de solo lectura.
var ans: f64 = 0;

fn isAns(name: []const u8) bool {
    return std.mem.eql(u8, name, "ans");
}

export fn symbol_set_ans(value: f64) callconv(.c) void {
    ans = value;
}

export fn symbol_set(name: [*c]const u8, value: f64) callconv(.c) c_int {
    const key = std.mem.span(name);
    if (isAns(key)) return 0;
    _ = put(f64, &variables, key, value);
    return 1;
}

export fn symbol_get(name: [*c]const u8) callconv(.c) f64 {
    const key = std.mem.span(name);
    if (isAns(key)) return ans;
    return variables.get(key) orelse 0.0;
}

export fn symbol_exists(name: [*c]const u8) callconv(.c) c_int {
    const key = std.mem.span(name);
    return @intFromBool(isAns(key) or variables.contains(key));
}

export fn symbol_remove(name: [*c]const u8) callconv(.c) void {
    if (variables.fetchRemove(std.mem.span(name))) |kv| allocator.free(kv.key);
}

/// Semilla del generador de random() (math_builtins.c).
export fn system_entropy() callconv(.c) u64 {
    if (builtin.os.tag == .wasi) {
        // Directo a WASI: std.crypto arrastra importaciones que la página no ofrece.
        var bytes: [8]u8 = undefined;
        _ = std.os.wasi.random_get(&bytes, bytes.len);
        return @bitCast(bytes);
    }
    return std.crypto.random.int(u64);
}

extern fn printf(format: [*:0]const u8, ...) c_int;
extern fn format_number(out: [*]u8, cap: usize, value: f64) [*:0]u8;

fn printVariable(name: []const u8, value: f64) void {
    var buf: [352]u8 = undefined; // FORMAT_BUFFER de ui/format.h
    _ = printf("%.*s = %s\n", @as(c_int, @intCast(name.len)), name.ptr, format_number(&buf, buf.len, value));
}


/// Usa printf de C para compartir el mismo stdout (y su orden) que el resto del programa.
export fn symbol_print_table() callconv(.c) void {
    _ = printf("\n--- Tabla de Símbolos ---\n");
    var it = variables.iterator();
    while (it.next()) |entry| printVariable(entry.key_ptr.*, entry.value_ptr.*);
}

/// Guarda la definición como "param1,param2|cuerpo" (terminada en NUL).
export fn function_define(name: [*c]const u8, params: [*c]const u8, body: [*c]const u8) callconv(.c) void {
    const def = std.fmt.allocPrintSentinel(allocator, "{s}|{s}", .{ std.mem.span(params), std.mem.span(body) }, 0) catch return;
    const key = std.mem.span(name);
    if (functions.get(key)) |old| allocator.free(old);
    if (!put([]const u8, &functions, key, def)) allocator.free(def);
}

export fn function_get(name: [*c]const u8) callconv(.c) [*c]const u8 {
    const def = functions.get(std.mem.span(name)) orelse return null;
    return def.ptr;
}

/// Recorre los nombres de variables (kind 0) y funciones de usuario (kind 1).
/// Lo usa el autocompletado del editor de línea.
export fn symbol_for_each_name(
    callback: *const fn (name: [*]const u8, len: usize, kind: c_int, ctx: ?*anyopaque) callconv(.c) void,
    ctx: ?*anyopaque,
) callconv(.c) void {
    var vars = variables.keyIterator();
    while (vars.next()) |k| callback(k.ptr, k.len, 0, ctx);
    var funcs = functions.keyIterator();
    while (funcs.next()) |k| callback(k.ptr, k.len, 1, ctx);
}
