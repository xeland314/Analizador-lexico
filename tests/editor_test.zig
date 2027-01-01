//! Editor de línea: se alimenta byte a byte, sin terminal.
const std = @import("std");
const le = @import("line_editor");
const helpers = @import("helpers.zig");
const Terminal = @import("terminal.zig").Terminal;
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

// --- Ctrl-R ---

const CTRL_R = "\x12";

fn searchHistory(h: *le.History) void {
    for ([_][]const u8{ "sin(1)", "x = 5", "2 + cos(0)", "sin(2)", "sin(2) ", "SIN(2) ", "7º", "y = 1" }) |l| h.add(l);
}

/// Comprueba lo que se ve: prompt, texto y cursor.
fn expectView(ed: *const le.Editor, prompt: []const u8, text: []const u8, cursor: usize) !void {
    var buf: [128]u8 = undefined;
    const v = ed.view(&buf);
    try expectEqualStrings(prompt, v.prompt);
    try expectEqualStrings(text, v.text);
    try expectEqual(cursor, v.cursor);
}

test "Ctrl-R: busca hacia atrás mientras se escribe" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    searchHistory(&h);
    var ed = le.Editor.init(&h);
    _ = typeKeys(&ed, "abc" ++ LEFT);
    try expectEqual(le.Action.refresh, typeKeys(&ed, CTRL_R));
    try expectView(&ed, "(búsqueda)`': ", "abc", 2); // sin texto, la línea original
    _ = typeKeys(&ed, CTRL_R);
    try expectView(&ed, "(búsqueda)`': ", "abc", 2);
    _ = typeKeys(&ed, " ");
    try expectView(&ed, "(búsqueda)` ': ", "y = 1", 1);
    _ = typeKeys(&ed, BS ++ "s");
    try expectView(&ed, "(búsqueda)`s': ", "SIN(2) ", 0);
    _ = typeKeys(&ed, CTRL_R ++ CTRL_R ++ CTRL_R);
    try expectView(&ed, "(búsqueda)`s': ", "2 + cos(0)", 6);
    _ = typeKeys(&ed, "i"); // la actual ya no vale: sigue hacia atrás
    try expectView(&ed, "(búsqueda)`si': ", "sin(1)", 0);
    _ = typeKeys(&ed, CTRL_R); // no hay más: conserva la última
    try expectView(&ed, "(búsqueda fallida)`si': ", "sin(1)", 0);
    _ = typeKeys(&ed, BS); // al acortar se vuelve a la más reciente
    try expectView(&ed, "(búsqueda)`s': ", "SIN(2) ", 0);
    _ = typeKeys(&ed, BS ++ BS);
    try expectView(&ed, "(búsqueda)`': ", "abc", 2);
    try expectLine(&ed, "abc", 2); // la línea no se ha tocado
    try expectEqual(le.Action.none, ed.feed("º"[0])); // un carácter a medias no busca
    try expectEqual(le.Action.refresh, ed.feed("º"[1]));
    try expectView(&ed, "(búsqueda)`º': ", "7º", 1);
    _ = typeKeys(&ed, BS);
    try expectView(&ed, "(búsqueda)`': ", "abc", 2); // borra los dos bytes
}

test "Ctrl-R: las líneas iguales se saltan" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    for ([_][]const u8{ "a1", "b", "a2", "b", "a2" }) |l| h.add(l);
    var ed = le.Editor.init(&h);
    _ = typeKeys(&ed, CTRL_R ++ "a" ++ CTRL_R);
    try expectView(&ed, "(búsqueda)`a': ", "a1", 0);
}

test "Ctrl-R: Enter ejecuta, Ctrl-C y Ctrl-G cancelan" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    searchHistory(&h);
    var ed = le.Editor.init(&h);
    try expectEqual(le.Action.submit, typeKeys(&ed, CTRL_R ++ "cos\r"));
    try expectEqualStrings("2 + cos(0)", ed.line());

    for ([_][]const u8{ "\x03", "\x07" }) |key| {
        ed = le.Editor.init(&h);
        _ = typeKeys(&ed, "abc" ++ LEFT ++ CTRL_R ++ "cos");
        try expectEqual(le.Action.refresh, typeKeys(&ed, key)); // no cancela la línea
        try expectView(&ed, "› ", "abc", 2);
        try expectLine(&ed, "abc", 2);
    }
    try expectEqual(le.Action.cancel, ed.feed(0x03)); // el segundo Ctrl-C, sí

    // Sin coincidencias, Enter ejecuta la línea original.
    ed = le.Editor.init(&h);
    _ = typeKeys(&ed, "abc" ++ CTRL_R ++ "zz");
    try expectView(&ed, "(búsqueda fallida)`zz': ", "abc", 3);
    try expectEqual(le.Action.submit, ed.feed('\r'));
    try expectLine(&ed, "abc", 3);
}

test "Ctrl-R: las teclas de edición aceptan la coincidencia" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    searchHistory(&h);
    const cases = [_]struct { []const u8, []const u8, usize }{
        .{ "\x1b", "2 + cos(0)", 4 },
        .{ RIGHT, "2 + cos(0)", 5 },
        .{ LEFT, "2 + cos(0)", 3 },
        .{ HOME, "2 + cos(0)", 0 },
        .{ END, "2 + cos(0)", 10 },
        .{ "\x01", "2 + cos(0)", 0 }, // Ctrl-A
        .{ "\x0b", "2 + ", 4 }, // Ctrl-K
        .{ DEL, "2 + os(0)", 4 },
        .{ UP, "x = 5", 5 }, // el historial sigue desde la coincidencia
        .{ DOWN, "sin(2)", 6 },
        .{ "\x07\x1b", "borrador", 8 },
    };
    for (cases) |case| {
        var ed = le.Editor.init(&h);
        _ = typeKeys(&ed, "borrador" ++ CTRL_R ++ "cos");
        try expectEqual(le.Action.refresh, typeKeys(&ed, case[0]));
        try expectLine(&ed, case[1], case[2]);
        var buf: [128]u8 = undefined;
        try expectEqualStrings("› ", ed.view(&buf).prompt);
    }
    // El borrador se recupera bajando por el historial.
    var ed = le.Editor.init(&h);
    _ = typeKeys(&ed, "borrador" ++ CTRL_R ++ "y =" ++ "\x1b");
    ed.loneEscape(); // tras un Esc suelto se puede escribir enseguida
    _ = typeKeys(&ed, "b");
    try expectLine(&ed, "by = 1", 1);
    _ = typeKeys(&ed, DOWN);
    try expectLine(&ed, "borrador", 8);
}

test "Ctrl-R: historial vacío, búsqueda demasiado larga y líneas enormes" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    var ed = le.Editor.init(&h);
    _ = typeKeys(&ed, CTRL_R ++ CTRL_R ++ "x" ++ CTRL_R);
    try expectView(&ed, "(búsqueda fallida)`x': ", "", 0);
    try expectEqual(le.Action.eof, ed.feed(0x04)); // Ctrl-D sigue saliendo

    h.add("z" ** (le.max_line + 100) ++ "fin"); // no cabe en el editor: se recorta
    ed = le.Editor.init(&h);
    _ = typeKeys(&ed, CTRL_R ++ "fin");
    try expectView(&ed, "(búsqueda fallida)`fin': ", "", 0);
    _ = typeKeys(&ed, BS ** 3 ++ "z" ** 100);
    _ = typeKeys(&ed, "\x1b");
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
        try expectEqual(@as(f64, 7), ctx.last_result.number);
        try expectEqual(@as(c_int, 0), ctx.errors);
    }
    // El error siguiente se sigue contando.
    try expectEqual(@as(c_int, 1), (try runCancelled("{ 1\n", "1 ++ 2")).errors);
}

test "un byte 0x03 que no viene del editor es un carácter no válido" {
    const ctx = try helpers.run("\x03\n5\n");
    try expectEqual(@as(c_int, 1), ctx.errors);
    try expectEqual(@as(f64, 5), ctx.last_result.number);
}

// --- Líneas de varias filas, sobre un emulador de terminal ---

/// Un editor conectado a una terminal emulada, con una salida anterior encima.
const Console = struct {
    term: Terminal,
    ed: le.Editor,
    painter: le.Painter = .{},
    out: [32 * 1024]u8 = undefined,
    done: bool = false,

    fn init(h: *le.History, width: usize) !Console {
        var c = Console{ .term = .init(width, 40), .ed = editorWithCompleter(h) };
        try c.term.write("antes\r\n");
        try c.perform(.refresh);
        return c;
    }

    fn perform(self: *Console, action: le.Action) !void {
        var w = std.Io.Writer.fixed(&self.out);
        self.done = try le.perform(action, &self.ed, &self.painter, &w, self.term.width);
        try self.term.write(w.buffered());
    }

    fn keys(self: *Console, bytes: []const u8) !void {
        for (bytes) |b| try self.perform(self.ed.feed(b));
    }

    /// La pantalla, desde la fila 1, debe ser la de pintar la línea de una vez.
    fn expectFresh(self: *Console) !void {
        try self.term.expectRow(0, "antes");
        var fresh = Terminal.init(self.term.width, self.term.height);
        try fresh.write("antes\r\n› ");
        try fresh.write(self.ed.line());
        var a: [1024]u8 = undefined;
        for (1..fresh.height) |y| try self.term.expectRow(y, fresh.rowText(&a, y));
        // El cursor está donde lo dejaría escribir solo lo que tiene delante.
        var before = Terminal.init(self.term.width, self.term.height);
        try before.write("antes\r\n› ");
        try before.write(self.ed.line()[0..self.ed.cursor]);
        const next = self.ed.line()[self.ed.cursor..];
        const wide = next.len > 0 and le.displayWidth(next[0..try std.unicode.utf8ByteSequenceLength(next[0])]) == 2;
        if (before.pending_wrap or (wide and before.col + 2 > before.width)) {
            before.row += 1;
            before.col = 0;
        }
        try self.term.expectCursor(before.row, before.col);
    }
};

test "Ancho en columnas: CJK y emoji ocupan 2, los combinantes 0" {
    try expectEqual(@as(usize, 4), le.displayWidth("漢字"));
    try expectEqual(@as(usize, 3), le.displayWidth("a😀"));
    try expectEqual(@as(usize, 1), le.displayWidth("e\u{301}"));
    try expectEqual(@as(usize, 2), le.displayWidth("\u{26a1}\u{fe0f}"));
    try expectEqual(@as(usize, 3), le.displayWidth("›º·"));
    try expectEqual(@as(usize, 3), le.displayWidth("\xff\t\xc3")); // se pintan como "? ?"
}

test "Una línea larga se reparte en filas y se edita en cualquiera" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    var c = try Console.init(&h, 10);
    try c.keys("1234567");
    try c.term.expectCursor(1, 9);
    try c.keys("8"); // llena la fila: el cursor pasa a la siguiente
    try c.term.expectRow(1, "› 12345678");
    try c.term.expectCursor(2, 0);
    try c.keys("9abcdefghij");
    try c.term.expectRow(2, "9abcdefghi");
    try c.term.expectRow(3, "j");
    try c.term.expectCursor(3, 1);
    try c.keys(HOME ++ DEL);
    try c.term.expectRow(1, "› 23456789");
    try c.term.expectRow(2, "abcdefghij");
    try c.term.expectRow(3, "");
    try c.term.expectCursor(1, 2);
    try c.keys("\x0b"); // Ctrl-K: no quedan restos en las filas de abajo
    try c.term.expectRow(1, "›");
    try c.term.expectRow(2, "");
    try c.expectFresh();
}

test "Un carácter ancho que no cabe al final salta entero" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    var c = try Console.init(&h, 9);
    try c.keys("123456漢x");
    try c.term.expectRow(1, "› 123456");
    try c.term.expectRow(2, "漢x");
    try c.term.expectCursor(2, 3);
    try c.keys(LEFT ++ LEFT); // sobre 漢, no en el hueco de la fila anterior
    try c.term.expectCursor(2, 0);
    try c.keys(BS);
    try c.term.expectRow(1, "› 12345漢");
    try c.term.expectCursor(1, 7);
    try c.keys("e\u{301}" ++ END);
    try c.expectFresh();
}

test "Enter, Ctrl-C y Ctrl-D dejan el cursor bajo la última fila" {
    for ([_]usize{ 7, 8, 9, 10, 11, 18, 19 }) |len| { // 8 y 18 llenan la fila justa
        for ([_][]const u8{ "", HOME, HOME ++ RIGHT ++ RIGHT, LEFT }) |move| {
            for ([_][]const u8{ "\r", "\x03" }) |key| {
                var h = le.History.init(std.testing.allocator);
                defer h.deinit();
                var c = try Console.init(&h, 10);
                try c.keys("123456789abcdefghij"[0..len]);
                try c.keys(move);
                try c.keys(key);
                try expect(c.done);
                const cells = 2 + len + @as(usize, if (key[0] == 3) 2 else 0);
                const rows = (cells + 9) / 10;
                try c.term.expectCursor(1 + rows, 0); // sin filas en blanco de más
                try c.term.write("salida\r\n");
                var buf: [64]u8 = undefined;
                try c.term.expectRow(1, try std.fmt.bufPrint(&buf, "› {s}{s}", .{
                    "123456789"[0..@min(len, 8)], if (key[0] == 3 and len == 7) "^" else "",
                }));
                try c.term.expectRow(1 + rows, "salida");
            }
        }
    }
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    var c = try Console.init(&h, 10);
    try c.keys("\x04");
    try expect(c.done);
    try c.term.expectCursor(2, 0);
}

test "Ctrl-L y la lista de Tab con el cursor en una fila intermedia" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    var c = try Console.init(&h, 12);
    try c.keys("cos + 1234567890123456789" ++ HOME ++ RIGHT ++ RIGHT ++ RIGHT ++ "\t");
    try c.term.expectRow(1, "› cos + 1234");
    try c.term.expectRow(3, "789");
    try c.term.expectRow(4, "cos   cosh");
    try c.term.expectRow(5, "› cos + 1234");
    try c.term.expectRow(7, "789");
    try c.term.expectCursor(5, 5);
    try c.keys("\x0c");
    try c.term.expectRow(0, "› cos + 1234");
    try c.term.expectRow(2, "789");
    try c.term.expectRow(3, "");
    try c.term.expectCursor(0, 5);
    try c.keys(END ++ "+");
    try c.term.expectRow(2, "789+");
    try c.term.expectCursor(2, 4);
}

test "En la última fila de la pantalla el texto se desplaza y sigue cuadrando" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    var c = try Console.init(&h, 10);
    try c.keys("\r");
    while (c.term.row + 1 < c.term.height) try c.term.write("x\r\n");
    try c.term.write("previa\r\n");
    try c.perform(.refresh);
    try c.keys("12345678901234567890123456789" ++ HOME ++ "0");
    const last = c.term.height - 1;
    try c.term.expectRow(last - 4, "previa");
    try c.term.expectRow(last - 3, "› 01234567");
    try c.term.expectRow(last - 2, "8901234567");
    try c.term.expectRow(last - 1, "8901234567");
    try c.term.expectRow(last, "89");
    try c.term.expectCursor(last - 3, 3);
}

test "Cambiar el ancho de la ventana entre repintados" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    const text = "12345678漢90abcdefghijklmnñopq漢rst";
    var from: usize = 8;
    while (from <= 45) : (from += 1) {
        var to: usize = 8;
        while (to <= 45) : (to += 3) {
            for ([_]usize{ 0, 3, 8, 20 }) |moves| {
                var c = try Console.init(&h, from);
                // Cortar el texto hace que unas veces llene justo la última fila.
                try c.keys(text[0 .. 11 + (from + to) % 10]);
                for (0..moves) |_| try c.keys(LEFT);
                c.term.resize(to);
                try c.keys("+");
                c.expectFresh() catch |err| {
                    std.debug.print("de {d} a {d} columnas, {d} a la izquierda\n", .{ from, to, moves });
                    return err;
                };
            }
        }
    }
}

test "Ediciones al azar: la pantalla es siempre la de pintar de una vez" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    h.add("1 + 2");
    h.add("sin(0.123456789) * 漢字漢字漢字 + cos(90º) - 1234567890");
    const choices = [_][]const u8{
        "1",  "+",  "x = ",  "漢",      "😀",     "e\u{301}",  "º",                             "sin(",                         LEFT,                             RIGHT,
        HOME, END,  DEL,     BS,         UP,         DOWN,        "\x17",                           "\x0b",                         "\x15",                           "\x1b[1;5D",
        LEFT, LEFT, "# a #", "12345678", "87654321", "\x1b[1;5C", CTRL_R ++ "1" ++ CTRL_R ++ RIGHT, CTRL_R ++ "(x" ++ BS ++ "\x07", CTRL_R ++ "漢" ++ CTRL_R ++ END,
    };
    var prng = std.Random.DefaultPrng.init(314);
    const random = prng.random();
    for (5..40) |width| {
        for ([_]bool{ false, true }) |color| {
            var c = try Console.init(&h, width);
            c.painter.color = color;
            for (0..100) |_| {
                if (c.ed.len > 50) try c.keys("\x15");
                const key = choices[random.uintLessThan(usize, choices.len)];
                try c.keys(key);
                c.expectFresh() catch |err| {
                    std.debug.print("ancho {d}, tras {x}: \"{s}\", cursor {d}\n", .{ width, key, c.ed.line(), c.ed.cursor });
                    return err;
                };
            }
        }
    }
}

test "Lo que no se puede pintar se sustituye sin descuadrar el cursor" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    h.add("a\tb\x1b[2Jc\xffd"); // de un archivo de historial editado a mano
    var c = try Console.init(&h, 8);
    try c.keys(UP);
    try c.term.expectRow(1, "› a b?[2");
    try c.term.expectRow(2, "Jc?d");
    try c.term.expectCursor(2, 4);
    try expectEqualStrings(h.entries[0], c.ed.line()); // la línea no cambia
}

test "Un UTF-8 a medias no se pinta" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    var ed = le.Editor.init(&h);
    try expectEqual(le.Action.none, ed.feed("漢"[0]));
    try expectEqual(le.Action.none, ed.feed("漢"[1]));
    try expectEqual(le.Action.refresh, ed.feed("漢"[2]));
}

// --- El ^ de los errores de sintaxis ---

test "^ bajo el error cuando está en la última fila de la pantalla" {
    const S = struct {
        fn col(s: []const u8, at: usize, width: usize) ?usize {
            return if (le.markOnScreen(s, at, width)) |m| m.col else null;
        }
    };
    try expectEqual(@as(?usize, 5), S.col("1 ++ 2", 3, 80));
    try expectEqual(@as(?usize, 8), S.col("漢字 ++ 2", 8, 80)); // 2 + 4 + 1 + 1
    try expectEqual(@as(?usize, 3), S.col("e\u{301} 2", 3, 80));
    try expectEqual(@as(?usize, null), S.col("1 ++ 2345678", 3, 10)); // en la primera de dos filas
    try expectEqual(@as(?usize, 1), S.col("12345678 ++ 1", 9, 10)); // en la segunda
    try expectEqual(@as(?usize, 9), S.col("1234567+", 8, 10)); // tras una fila llena
}

test "^ en la línea repetida, entera o recortada" {
    var out: [2048]u8 = undefined;
    var m = le.markExcerpt(&out, "1 ++ 漢", 3, 80);
    try expectEqualStrings("1 ++ 漢", m.excerpt);
    try expectEqual(@as(usize, 6), m.col);

    // Para cualquier posición y ancho: cabe en una fila y el ^ señala al error.
    const s = "12345678漢90abcdefghijklmnñopq漢rst";
    for (16..60) |width| {
        var at: usize = 0;
        while (at <= s.len) : (at += if (at < s.len) try std.unicode.utf8ByteSequenceLength(s[at]) else 1) {
            m = le.markExcerpt(&out, s, at, width);
            try expect(3 + le.displayWidth(m.excerpt) <= width);
            try expect(m.col < width);
            var term = Terminal.init(width, 4);
            try term.write("   ");
            try term.write(m.excerpt);
            try expectEqual(@as(usize, 0), term.row);
            if (at < s.len) {
                const n = try std.unicode.utf8ByteSequenceLength(s[at]);
                try expectEqual(try std.unicode.utf8Decode(s[at..][0..n]), term.rows[0].cells[m.col]);
            }
        }
    }
}

test "Ctrl-R en pantalla: la búsqueda puede ocupar varias filas" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    h.add("123456789 + cos(1)");
    var c = try Console.init(&h, 20);
    try c.keys("abc" ++ CTRL_R);
    try c.term.expectRow(1, "(búsqueda)`': abc");
    try c.keys("cos");
    try c.term.expectRow(1, "(búsqueda)`cos': 123");
    try c.term.expectRow(2, "456789 + cos(1)");
    try c.term.expectCursor(2, 9);
    try c.keys("x");
    try c.term.expectRow(1, "(búsqueda fallida)`c");
    try c.term.expectRow(2, "osx': 123456789 + co");
    try c.term.expectRow(3, "s(1)");
    try c.term.expectCursor(2, 18);
    try c.keys("\x07");
    try c.term.expectRow(1, "› abc");
    try c.term.expectRow(2, "");
    try c.term.expectCursor(1, 5);
    try c.keys(CTRL_R ++ "cos" ++ "\r"); // Enter deja la línea con su prompt
    try c.term.expectRow(1, "› 123456789 + cos(1)");
    try c.term.expectCursor(2, 0);
    try c.term.expectRow(2, "");
}

/// El texto es UTF-8 válido y el cursor está entre dos caracteres.
fn expectWhole(ed: *const le.Editor) !void {
    try expect(ed.cursor <= ed.len and ed.len < le.max_line);
    try expect(std.unicode.utf8ValidateSlice(ed.line()[0..ed.cursor]));
    try expect(std.unicode.utf8ValidateSlice(ed.line()[ed.cursor..]));
}

test "Con la línea llena, un carácter entra entero o no entra" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    for ([_][]const u8{ "é", "€", "😀" }) |char| {
        for (1..char.len + 1) |room| {
            var ed = le.Editor.init(&h);
            _ = typeKeys(&ed, "a" ** (le.max_line - 1));
            for (0..room) |_| _ = ed.feed(0x7f);
            _ = typeKeys(&ed, char);
            try expectWhole(&ed);
            try expectEqual(le.max_line - 1 - room + if (room == char.len) char.len else 0, ed.len);
        }
    }
}

test "Una línea enorme del historial no se recorta a mitad de carácter" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    h.add("é" ** le.max_line);
    var ed = le.Editor.init(&h);
    _ = typeKeys(&ed, UP);
    try expectWhole(&ed);
    try expectEqual(le.max_line - 2, ed.len);
}

test "Ctrl-R: la búsqueda llena no guarda un carácter a medias" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    var ed = le.Editor.init(&h);
    _ = typeKeys(&ed, "\x12" ++ "a" ** 63 ++ "é");
    var buf: [128]u8 = undefined;
    try expect(std.unicode.utf8ValidateSlice(ed.view(&buf).prompt));
}

test "Cualquier secuencia de bytes deja texto válido y el cursor entre caracteres" {
    var h = le.History.init(std.testing.allocator);
    defer h.deinit();
    h.add("sin(30º) # ángulo");
    h.add("€" ** 400);
    h.add("x = 😀");
    const keys = [_][]const u8{ LEFT, RIGHT, UP, DOWN, HOME, END, DEL, BS, "\x1bb", "\x1bf", "\x17", "\x12", "\x03", "\t", "é", "€", "😀", "a", "(", " " };
    var prng = std.Random.DefaultPrng.init(42);
    const random = prng.random();
    for (0..200) |_| {
        var ed = le.Editor.init(&h);
        if (random.boolean()) _ = typeKeys(&ed, "ñ" ** 510);
        for (0..200) |_| {
            if (random.uintLessThan(u8, 4) == 0)
                _ = ed.feed(random.int(u8))
            else
                _ = typeKeys(&ed, keys[random.uintLessThan(usize, keys.len)]);
            try expectWhole(&ed);
        }
    }
}
