//! Tabla de símbolos (variables) y de funciones de usuario, exportadas a C.
const std = @import("std");
const builtin = @import("builtin");

const allocator = std.heap.c_allocator;

/// Debe coincidir con Value de value.h.
const Value = extern struct {
    number: f64 = 0,
    imag: f64 = 0,
    list: ?*List = null,

    fn retained(v: Value) Value {
        return .{ .number = v.number, .imag = v.imag, .list = list_retain(v.list) };
    }

    /// Reemplaza el valor guardado en `slot` por otra referencia a `v`.
    fn store(slot: *Value, v: Value) void {
        const old = slot.*;
        slot.* = v.retained();
        list_release(old.list);
    }
};

const List = opaque {};
extern fn list_retain(list: ?*List) ?*List;
extern fn list_release(list: ?*List) void;

var variables = std.StringHashMap(Value).init(allocator);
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

// --- Ámbitos -----------------------------------------------------------------

const Local = struct { name: []const u8, value: Value };

/// Variables locales de todas las llamadas activas, una detrás de otra. Cada
/// ámbito es el tramo final a partir de `start`: con las pocas variables que
/// tiene una función, recorrerlo es más barato que una tabla por llamada.
/// Un ámbito interior empieza donde el que lo contiene (así ve sus variables)
/// y al cerrarse solo borra las suyas, desde `own`.
var locals: std.ArrayList(Local) = .empty;

const Scope = struct { start: usize, own: usize, global: bool };
var scopes: std.ArrayList(Scope) = .empty;
/// Ámbitos que no se pudieron abrir por falta de memoria (para cerrar los justos).
var failed_scopes: usize = 0;

fn pushScope(start: usize, global: bool) bool {
    if (failed_scopes == 0) {
        if (scopes.append(allocator, .{ .start = start, .own = locals.items.len, .global = global })) |_| return true else |_| {}
    }
    failed_scopes += 1;
    return false;
}

export fn symbol_scope_push() callconv(.c) void {
    _ = pushScope(locals.items.len, false);
}

export fn symbol_scope_push_global() callconv(.c) void {
    _ = pushScope(locals.items.len, true);
}

/// Ámbito de una expresión en línea: ve las locales de donde está escrita, más
/// `name`, que tapa a cualquier otra con ese nombre.
export fn symbol_scope_push_inner(name: [*c]const u8, value: f64) callconv(.c) void {
    const start = if (scopes.getLastOrNull()) |outer| outer.start else locals.items.len;
    if (pushScope(start, false)) appendLocal(std.mem.span(name), .{ .number = value });
}

export fn symbol_scope_pop() callconv(.c) void {
    if (failed_scopes > 0) {
        failed_scopes -= 1;
        return;
    }
    const scope = scopes.pop() orelse return;
    for (locals.items[scope.own..]) |l| {
        allocator.free(l.name);
        list_release(l.value.list);
    }
    locals.shrinkRetainingCapacity(scope.own);
}

/// ¿Estamos dentro de una función o expresión en línea (y no en el nivel global)?
fn inFunction() bool {
    const scope = scopes.getLastOrNull() orelse return false;
    return !scope.global;
}

fn currentLocals() []Local {
    const scope = scopes.getLastOrNull() orelse return &.{};
    return locals.items[scope.start..];
}

fn findLocal(name: []const u8) ?*Local {
    // De la más interior a la más exterior.
    var it = std.mem.reverseIterator(currentLocals());
    while (it.nextPtr()) |l| {
        if (std.mem.eql(u8, l.name, name)) return l;
    }
    return null;
}

fn setLocal(name: []const u8, value: Value) void {
    if (findLocal(name)) |l| {
        l.value.store(value);
    } else appendLocal(name, value);
}

fn appendLocal(name: []const u8, value: Value) void {
    const owned = allocator.dupe(u8, name) catch return;
    locals.append(allocator, .{ .name = owned, .value = value }) catch {
        allocator.free(owned);
        return;
    };
    _ = list_retain(value.list);
}

// --- Variables ---------------------------------------------------------------

/// Último resultado mostrado. No está en la tabla: es de solo lectura.
var ans: Value = .{};

fn isAns(name: []const u8) bool {
    return std.mem.eql(u8, name, "ans");
}

/// La unidad imaginaria, activada con imaginarios(i). Tampoco está en la tabla:
/// al desactivarla reaparece la variable global que tapara.
var unit_name: [:0]const u8 = "i";
var unit_owned = false;
var unit_active = false;

fn isUnit(name: []const u8) bool {
    return unit_active and std.mem.eql(u8, name, unit_name);
}

export fn symbol_set_imaginary(name: [*c]const u8) callconv(.c) c_int {
    if (name == null) {
        unit_active = false;
        return 1;
    }
    const key = std.mem.span(name);
    if (isAns(key)) return 0;
    const copy = allocator.dupeZ(u8, key) catch return 0;
    if (unit_owned) allocator.free(unit_name);
    unit_name = copy;
    unit_owned = true;
    unit_active = true;
    return 1;
}

export fn symbol_imaginary_active() callconv(.c) c_int {
    return @intFromBool(unit_active);
}

export fn symbol_imaginary_name() callconv(.c) [*:0]const u8 {
    return unit_name.ptr;
}

export fn symbol_set_ans(value: *const Value) callconv(.c) void {
    ans.store(value.*);
}

fn setGlobal(name: []const u8, value: Value) void {
    if (variables.getPtr(name)) |slot| {
        slot.store(value);
    } else if (put(Value, &variables, name, value)) {
        _ = list_retain(value.list);
    }
}

export fn symbol_set(name: [*c]const u8, value: *const Value) callconv(.c) c_int {
    const key = std.mem.span(name);
    if (findLocal(key)) |l| {
        l.value.store(value.*);
    } else if (isAns(key)) {
        return 0;
    } else if (isUnit(key) and !inFunction()) {
        return 0;
    } else if (inFunction() and (isUnit(key) or !variables.contains(key))) {
        setLocal(key, value.*);
    } else {
        setGlobal(key, value.*);
    }
    return 1;
}

export fn symbol_set_local(name: [*c]const u8, value: *const Value) callconv(.c) void {
    setLocal(std.mem.span(name), value.*);
}

/// La variable en la tabla, para cambiar un elemento de su lista. `ans` no vale.
export fn symbol_ref(name: [*c]const u8) callconv(.c) ?*Value {
    const key = std.mem.span(name);
    if (findLocal(key)) |l| return &l.value;
    if (isAns(key) or isUnit(key)) return null;
    return variables.getPtr(key);
}

export fn symbol_get(name: [*c]const u8, out: *Value) callconv(.c) void {
    const key = std.mem.span(name);
    const found = if (findLocal(key)) |l| l.value else if (isAns(key)) ans else if (isUnit(key)) Value{ .imag = 1 } else variables.get(key) orelse Value{};
    out.* = found.retained();
}

export fn symbol_exists(name: [*c]const u8) callconv(.c) c_int {
    const key = std.mem.span(name);
    return @intFromBool(findLocal(key) != null or isAns(key) or isUnit(key) or variables.contains(key));
}

/// Elimina una variable global.
export fn symbol_remove(name: [*c]const u8) callconv(.c) void {
    if (variables.fetchRemove(std.mem.span(name))) |kv| {
        allocator.free(kv.key);
        list_release(kv.value.list);
    }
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
extern fn value_print(value: *const Value) void;

fn printVariable(name: []const u8, value: *const Value, note: [*:0]const u8) void {
    _ = printf("%.*s = ", @as(c_int, @intCast(name.len)), name.ptr);
    value_print(value);
    _ = printf("%s\n", note);
}

/// Usa printf de C para compartir el mismo stdout (y su orden) que el resto del programa.
export fn symbol_print_table() callconv(.c) void {
    _ = printf("\n--- Tabla de Símbolos ---\n");
    if (unit_active) _ = printf("%s (unidad imaginaria)\n", unit_name.ptr);
    for (currentLocals()) |*l| printVariable(l.name, &l.value, " (local)");
    var it = variables.iterator();
    while (it.next()) |entry| printVariable(entry.key_ptr.*, entry.value_ptr, "");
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
