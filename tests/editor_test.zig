//! Editor de línea: se alimenta byte a byte, sin terminal.
const std = @import("std");
const le = @import("line_editor");
const helpers = @import("helpers.zig");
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

// --- Autocompletado ---

fn fakeCollect(_: ?*anyopaque, prefix: []const u8, out: *le.Candidates) void {
    for ([_]le.Candidate{
        .{ .name = "radio", .call = false },
        .{ .name = "atan", .call = true },
        .{ .name = "atan2", .call = true },
        .{ .name = "atanh", .call = true },
        .{ .name = "cos", .call = true },
        .{ .name = "cosh", .call = true },
    }) |c| out.add(prefix, c.name, c.call);
}

fn editorWithCompleter(h: *le.History) le.Editor {
    var ed = le.Editor.init(h);
    ed.completer = .{ .collect = fakeCollect };
    return ed;
}

test "Tab: un solo candidato se completa entero" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    var ed = editorWithCompleter(&h);
    try expectEqual(le.Action.refresh, typeKeys(&ed, "2*ra\t"));
    try expectLine(&ed, "2*radio", 7); // variable: sin paréntesis
    _ = typeKeys(&ed, "+COSH" ++ BS);
    try expectEqual(le.Action.list_completions, ed.feed('\t')); // "COS": cos o cosh
    try expectLine(&ed, "2*radio+COS", 11);
    _ = typeKeys(&ed, "h\t"); // sin distinguir mayúsculas: "COSh" → "COSh("
    try expectLine(&ed, "2*radio+COSh(", 13);
    _ = typeKeys(&ed, "\x15" ++ "atanh\t");
    try expectLine(&ed, "atanh(", 6); // función: añade "("
}

test "Tab: varios candidatos completan la parte común o se listan" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    var ed = editorWithCompleter(&h);
    try expectEqual(le.Action.refresh, typeKeys(&ed, "at\t"));
    try expectLine(&ed, "atan", 4);
    try expectEqual(le.Action.list_completions, ed.feed('\t'));
    try expectEqual(@as(usize, 3), ed.candidates.len);
    try expectEqualStrings("atan", ed.candidates.items[0].name);
    try expectEqualStrings("atanh", ed.candidates.items[2].name);
}

test "Tab: sin candidatos, sin palabra o sin completador no hace nada" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    var ed = editorWithCompleter(&h);
    _ = typeKeys(&ed, "zz");
    try expectEqual(le.Action.none, ed.feed('\t'));
    _ = typeKeys(&ed, " ");
    try expectEqual(le.Action.none, ed.feed('\t'));
    _ = typeKeys(&ed, "12");
    try expectEqual(le.Action.none, ed.feed('\t')); // no empieza por letra
    try expectLine(&ed, "zz 12", 5);
    var plain = le.Editor.init(&h);
    _ = typeKeys(&plain, "at");
    try expectEqual(le.Action.none, plain.feed('\t'));
    // Completar en medio de la línea respeta un "(" ya escrito.
    _ = typeKeys(&ed, "\x15" ++ "ata(1)" ++ LEFT ++ LEFT ++ LEFT ++ "nh\t");
    try expectLine(&ed, "atanh(1)", 5);
}

test "Candidatos: sin repetidos y con tope" {
    var c = le.Candidates{};
    c.add("s", "sin", true);
    c.add("s", "SIN", true);
    c.add("s", "cos", true);
    try expectEqual(@as(usize, 1), c.len);
    var i: usize = 0;
    var names: [le.max_candidates + 5][8]u8 = undefined;
    while (i < names.len) : (i += 1) c.add("", try std.fmt.bufPrint(&names[i], "v{d}", .{i}), false);
    try expectEqual(@as(usize, le.max_candidates), c.len);
    try expect(c.overflow);
}

// --- Resaltado ---

fn highlighted(buf: []u8, s: []const u8) ![]const u8 {
    var w = std.Io.Writer.fixed(buf);
    try le.highlight(&w, s);
    return w.buffered();
}

fn stripAnsi(buf: []u8, s: []const u8) []const u8 {
    var n: usize = 0;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] == 0x1b) {
            while (i < s.len and s[i] != 'm') i += 1;
            continue;
        }
        buf[n] = s[i];
        n += 1;
    }
    return buf[0..n];
}

test "Resaltado: colorea cada clase de token sin alterar el texto" {
    var buf: [1024]u8 = undefined;
    var plain: [256]u8 = undefined;
    const src = "if (x >= 1.5e3) sin(b\"101\") # nota # xor rom(pi)";
    const out = try highlighted(&buf, src);
    try expectEqualStrings(src, stripAnsi(&plain, out));
    const C = le.color;
    try expect(std.mem.indexOf(u8, out, C.keyword ++ "if" ++ C.reset) != null);
    try expect(std.mem.indexOf(u8, out, C.op ++ ">=" ++ C.reset) != null);
    try expect(std.mem.indexOf(u8, out, C.number ++ "1.5e3" ++ C.reset) != null);
    try expect(std.mem.indexOf(u8, out, C.func ++ "sin" ++ C.reset) != null);
    try expect(std.mem.indexOf(u8, out, C.literal ++ "b\"101\"" ++ C.reset) != null);
    try expect(std.mem.indexOf(u8, out, C.comment ++ "# nota #" ++ C.reset) != null);
    try expect(std.mem.indexOf(u8, out, C.keyword ++ "xor" ++ C.reset) != null);
    try expect(std.mem.indexOf(u8, out, C.keyword ++ "rom" ++ C.reset) != null);
    // Una variable normal no lleva color.
    try expect(std.mem.indexOf(u8, out, "(x ") != null);
}

test "Resaltado: entradas incompletas o raras no fallan" {
    var buf: [1024]u8 = undefined;
    var plain: [256]u8 = undefined;
    for ([_][]const u8{ "", "#sin cerrar", "x\"12", "1e", "1e+", ".5", "sen(90º)", "a_b2 (", "\"" }) |src| {
        try expectEqualStrings(src, stripAnsi(&plain, try highlighted(&buf, src)));
    }
}

// --- Historial en archivo ---

test "Historial: se guarda y se recupera de un archivo" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    {
        var h = le.History.init(std.testing.allocator);
        defer h.deinit();
        for ([_][]const u8{ "1+1", "x = 2", "x = 2", "  ", "rom(4500)" }) |l| {
            if (h.push(l)) le.History.append(tmp.dir, "hist", l);
        }
    }
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    try expectEqual(@as(usize, 3), h.load(tmp.dir, "hist"));
    try expectEqual(@as(usize, 3), h.len);
    try expectEqualStrings("rom(4500)", h.entries[2]);
    // Un archivo que no existe no es un error.
    try expectEqual(@as(usize, 0), h.load(tmp.dir, "no-existe"));
}

test "Historial: save compacta el archivo a las últimas entradas" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var i: usize = 0;
    while (i < le.max_history * 3) : (i += 1) {
        var b: [16]u8 = undefined;
        le.History.append(tmp.dir, "hist", try std.fmt.bufPrint(&b, "l{d}", .{i}));
    }
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    try expectEqual(@as(usize, le.max_history * 3), h.load(tmp.dir, "hist"));
    h.save(tmp.dir, "hist");
    var h2 = le.History.init(std.testing.allocator);
    defer h2.deinit();
    try expectEqual(@as(usize, le.max_history), h2.load(tmp.dir, "hist"));
    try expectEqualStrings(h.entries[0], h2.entries[0]);
}

// --- Ctrl-C a medias: el editor entrega "\x03\n" y el lexer lo reconoce ---

/// Analiza `before`, un Ctrl-C y `after` como si se teclearan.
fn runCancelled(comptime before: []const u8, comptime after: []const u8) !helpers.ParserContext {
    le.cancel_pending = true;
    defer le.cancel_pending = false;
    return helpers.run(before ++ "\x03\n" ++ after ++ "\n");
}

test "Ctrl-C abandona un for, una función o un bloque a medias" {
    inline for (.{
        "", // sin nada a medias
        "for (i = 0; i < 3; i++) {\n 100\n",
        "for (i = 0;\n",
        "cancelada(x) => {\n x + 100\n",
        "{ 100\n",
        "if (0) { 100\n", // ctx->skip queda a cero
        "{ for (i = 0; i < 3; i++) {\n",
    }) |before| {
        const ctx = try runCancelled(before, "cc = 6\ncc + 1");
        try expectEqual(@as(f64, 7), ctx.last_result);
        try expectEqual(@as(c_int, 0), ctx.errors);
    }
    // El error siguiente se sigue contando.
    try expectEqual(@as(c_int, 1), (try runCancelled("{ 1\n", "1 ++ 2")).errors);
}

test "un byte 0x03 que no viene del editor es un carácter no válido" {
    const ctx = try helpers.run("\x03\n5\n");
    try expectEqual(@as(c_int, 1), ctx.errors);
    try expectEqual(@as(f64, 5), ctx.last_result);
}
