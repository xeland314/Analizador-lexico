//! Tabla de símbolos (variables) y de funciones de usuario, exportadas a C.
const std = @import("std");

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

export fn symbol_set(name: [*c]const u8, value: f64) callconv(.c) void {
    _ = put(f64, &variables, std.mem.span(name), value);
}

export fn symbol_get(name: [*c]const u8) callconv(.c) f64 {
    return variables.get(std.mem.span(name)) orelse 0.0;
}

export fn symbol_exists(name: [*c]const u8) callconv(.c) c_int {
    return @intFromBool(variables.contains(std.mem.span(name)));
}

export fn symbol_remove(name: [*c]const u8) callconv(.c) void {
    if (variables.fetchRemove(std.mem.span(name))) |kv| allocator.free(kv.key);
}

extern fn printf(format: [*:0]const u8, ...) c_int;

/// Usa printf de C para compartir el mismo stdout (y su orden) que el resto del programa.
export fn symbol_print_table() callconv(.c) void {
    _ = printf("\n--- Tabla de Símbolos ---\n");
    var it = variables.iterator();
    while (it.next()) |entry| {
        const name = entry.key_ptr.*;
        _ = printf("%.*s = %.4f\n", @as(c_int, @intCast(name.len)), name.ptr, entry.value_ptr.*);
    }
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
