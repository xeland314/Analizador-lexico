//! Editor de línea: se alimenta byte a byte, sin terminal.
const std = @import("std");
const le = @import("line_editor");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const UP = "\x1b[A";
const DOWN = "\x1b[B";
const RIGHT = "\x1b[C";
const LEFT = "\x1b[D";
const HOME = "\x1b[H";
const END = "\x1b[F";
const DEL = "\x1b[3~";
const BS = "\x7f";

/// Envía `keys` al editor y devuelve la última acción distinta de `.none`.
fn typeKeys(ed: *le.Editor, keys: []const u8) le.Action {
    var last: le.Action = .none;
    for (keys) |c| {
        const a = ed.feed(c);
        if (a != .none) last = a;
    }
    return last;
}

fn expectLine(ed: *const le.Editor, text: []const u8, cursor: usize) !void {
    try expectEqualStrings(text, ed.line());
    try expectEqual(cursor, ed.cursor);
}

test "Escritura e inserción en medio" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    var ed = le.Editor.init(&h);
    try expectEqual(le.Action.refresh, typeKeys(&ed, "12+3"));
    _ = typeKeys(&ed, LEFT ++ LEFT ++ "0");
    try expectLine(&ed, "120+3", 3);
    try expectEqual(le.Action.submit, typeKeys(&ed, "\r"));
    try expectEqual(le.Action.submit, ed.feed('\n'));
}

test "Flechas en los extremos no hacen nada" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    var ed = le.Editor.init(&h);
    try expectEqual(le.Action.none, typeKeys(&ed, LEFT ++ RIGHT ++ HOME ++ END));
    _ = typeKeys(&ed, "ab");
    try expectEqual(le.Action.none, typeKeys(&ed, RIGHT));
    _ = typeKeys(&ed, HOME);
    try expectEqual(le.Action.none, typeKeys(&ed, LEFT ++ BS));
    try expectLine(&ed, "ab", 0);
}

test "Inicio, Fin y variantes de las teclas" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    var ed = le.Editor.init(&h);
    _ = typeKeys(&ed, "abc");
    for ([_][]const u8{ HOME, "\x1bOH", "\x1b[1~", "\x1b[7~", "\x01" }) |key| {
        _ = typeKeys(&ed, END);
        _ = typeKeys(&ed, key);
        try expectEqual(@as(usize, 0), ed.cursor);
    }
    for ([_][]const u8{ END, "\x1bOF", "\x1b[4~", "\x1b[8~", "\x05" }) |key| {
        _ = typeKeys(&ed, HOME);
        _ = typeKeys(&ed, key);
        try expectEqual(@as(usize, 3), ed.cursor);
    }
    // Flechas en modo aplicación (SS3) y con Ctrl-B / Ctrl-F.
    _ = typeKeys(&ed, "\x1bOD\x02");
    try expectEqual(@as(usize, 1), ed.cursor);
    _ = typeKeys(&ed, "\x1bOC\x06");
    try expectEqual(@as(usize, 3), ed.cursor);
}

test "Borrado: retroceso, Supr, Ctrl-D, Ctrl-U, Ctrl-K, Ctrl-W" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    var ed = le.Editor.init(&h);
    _ = typeKeys(&ed, "7 + 8" ++ HOME ++ DEL ++ "9");
    try expectLine(&ed, "9 + 8", 1);
    _ = typeKeys(&ed, END ++ BS ++ "\x08");
    try expectLine(&ed, "9 +", 3);
    _ = typeKeys(&ed, HOME ++ "\x04");
    try expectLine(&ed, " +", 0);

    _ = typeKeys(&ed, "\x0b"); // Ctrl-K: hasta el final
    try expectLine(&ed, "", 0);
    _ = typeKeys(&ed, "abc def" ++ LEFT ++ LEFT ++ "\x15"); // Ctrl-U: hasta el inicio
    try expectLine(&ed, "ef", 0);
    _ = typeKeys(&ed, "\x0b" ++ "x = sin(ang" ++ "\x17"); // Ctrl-W: palabra anterior
    try expectLine(&ed, "x = sin(", 8);
}

test "Movimiento por palabras" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    var ed = le.Editor.init(&h);
    _ = typeKeys(&ed, "radio_2 * pi");
    _ = typeKeys(&ed, "\x1b[1;5D"); // Ctrl-←
    try expectEqual(@as(usize, 10), ed.cursor);
    _ = typeKeys(&ed, "\x1bb"); // Alt-B
    try expectEqual(@as(usize, 0), ed.cursor);
    _ = typeKeys(&ed, "\x1b[1;3C"); // Alt-→
    try expectEqual(@as(usize, 7), ed.cursor);
    _ = typeKeys(&ed, "\x1bf"); // Alt-F
    try expectEqual(@as(usize, 12), ed.cursor);
}

test "UTF-8: el cursor salta caracteres de varios bytes" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    var ed = le.Editor.init(&h);
    _ = typeKeys(&ed, "sen(90º)");
    try expectEqual(@as(usize, 9), ed.len); // º ocupa 2 bytes
    _ = typeKeys(&ed, LEFT ++ LEFT);
    try expectEqual(@as(usize, 6), ed.cursor); // justo antes de º
    _ = typeKeys(&ed, BS ++ "0");
    try expectLine(&ed, "sen(90º)", 6);
    _ = typeKeys(&ed, RIGHT);
    try expectEqual(@as(usize, 8), ed.cursor); // salta los 2 bytes de º
    _ = typeKeys(&ed, BS); // borra º entero
    try expectLine(&ed, "sen(90)", 6);
    try expectEqual(@as(usize, 3), le.displayWidth("ºá°"));
}

test "Historial: subir, bajar y recuperar el borrador" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    h.add("1+1");
    h.add("2+2");
    var ed = le.Editor.init(&h);
    _ = typeKeys(&ed, "borrador");
    _ = typeKeys(&ed, UP);
    try expectLine(&ed, "2+2", 3);
    _ = typeKeys(&ed, UP);
    try expectLine(&ed, "1+1", 3);
    try expectEqual(le.Action.none, typeKeys(&ed, UP)); // ya en la más antigua
    _ = typeKeys(&ed, DOWN ++ DOWN);
    try expectLine(&ed, "borrador", 8);
    try expectEqual(le.Action.none, typeKeys(&ed, DOWN));
    // Ctrl-P / Ctrl-N equivalen a ↑ / ↓, y se puede editar lo recuperado.
    _ = typeKeys(&ed, "\x10" ++ "*3");
    try expectLine(&ed, "2+2*3", 5);
    _ = typeKeys(&ed, "\x0e");
    try expectLine(&ed, "borrador", 8);
}

test "Historial: ignora vacías y repetidas, y tiene tope" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    h.add("");
    h.add("   ");
    h.add("a");
    h.add("a");
    h.add("b");
    h.add("a");
    try expectEqual(@as(usize, 3), h.len);
    var i: usize = 0;
    while (i < le.max_history + 10) : (i += 1) {
        var buf: [16]u8 = undefined;
        h.add(try std.fmt.bufPrint(&buf, "l{d}", .{i}));
    }
    try expectEqual(@as(usize, le.max_history), h.len);
    try expectEqualStrings("l10", h.entries[0]); // se descartan las más antiguas
}

test "Ctrl-C, Ctrl-D, Ctrl-L y teclas desconocidas" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    var ed = le.Editor.init(&h);
    try expectEqual(le.Action.eof, ed.feed(0x04)); // Ctrl-D con línea vacía
    _ = typeKeys(&ed, "abc");
    try expectEqual(le.Action.cancel, ed.feed(0x03));
    try expectEqual(le.Action.clear_screen, ed.feed(0x0c));
    // Secuencias y controles sin significado no alteran la línea.
    try expectEqual(le.Action.none, typeKeys(&ed, "\x1b[15~" ++ "\x1b[Z" ++ "\x1bx" ++ "\x07\x09"));
    try expectLine(&ed, "abc", 3);
    _ = typeKeys(&ed, "d"); // tras una secuencia, se vuelve a insertar con normalidad
    try expectLine(&ed, "abcd", 4);
}

test "La línea no supera el máximo" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    var ed = le.Editor.init(&h);
    var i: usize = 0;
    while (i < le.max_line + 50) : (i += 1) _ = ed.feed('9');
    try expectEqual(@as(usize, le.max_line - 1), ed.len);
}
