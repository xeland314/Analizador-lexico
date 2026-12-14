//! Editor de línea mínimo para el modo interactivo (sin dependencias).
//!
//! Flex obtiene su entrada a través de `line_editor_read` (ver YY_INPUT en
//! lexer.l). Si stdin y stdout son una terminal POSIX, la línea se edita en
//! modo raw con:
//!   ← →  / Ctrl-B Ctrl-F     mover el cursor (Ctrl/Alt + ← → por palabras)
//!   ↑ ↓  / Ctrl-P Ctrl-N     historial
//!   Inicio Fin / Ctrl-A Ctrl-E
//!   Retroceso, Supr, Ctrl-U (borrar hasta el inicio), Ctrl-K (hasta el final),
//!   Ctrl-W (palabra anterior), Ctrl-L (limpiar pantalla)
//!   Ctrl-C cancela la línea (y el bloque, for o función a medias), Ctrl-D en una línea vacía termina la entrada.
//!   Tab completa variables, funciones y palabras reservadas.
//! Además colorea la línea mientras se escribe (salvo con NO_COLOR) y guarda
//! el historial entre sesiones en $CALC_HISTORY o, por defecto, ~/.calc_history
//! (CALC_HISTORY vacío lo desactiva).
//! En cualquier otro caso (tuberías, archivos, WASM, Windows) se lee stdin tal cual.
const std = @import("std");
const builtin = @import("builtin");

pub const max_line = 1024;
pub const max_history = 256;
const prompt = "› ";
const prompt_style = "\x1b[1;36m";

// ---------------------------------------------------------------------------
// Historial
// ---------------------------------------------------------------------------

pub const History = struct {
    entries: [max_history][]u8 = undefined,
    len: usize = 0,
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) History {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *History) void {
        for (self.entries[0..self.len]) |e| self.allocator.free(e);
        self.len = 0;
    }

    /// Añade una línea, ignorando las vacías y las repetidas consecutivas.
    pub fn add(self: *History, line: []const u8) void {
        _ = self.push(line);
    }

    /// Como `add`, pero dice si la línea se añadió de verdad.
    pub fn push(self: *History, line: []const u8) bool {
        if (std.mem.trim(u8, line, " \t").len == 0) return false;
        if (self.len > 0 and std.mem.eql(u8, self.entries[self.len - 1], line)) return false;
        const copy = self.allocator.dupe(u8, line) catch return false;
        if (self.len == max_history) {
            self.allocator.free(self.entries[0]);
            std.mem.copyForwards([]u8, self.entries[0 .. max_history - 1], self.entries[1..]);
            self.len -= 1;
        }
        self.entries[self.len] = copy;
        self.len += 1;
        return true;
    }

    /// Carga las líneas de un archivo de historial. Devuelve cuántas líneas
    /// tenía (0 si no existe o no se puede leer).
    pub fn load(self: *History, dir: std.fs.Dir, path: []const u8) usize {
        const data = dir.readFileAlloc(self.allocator, path, 4 << 20) catch return 0;
        defer self.allocator.free(data);
        var lines: usize = 0;
        var it = std.mem.splitScalar(u8, data, '\n');
        while (it.next()) |l| {
            if (l.len == 0) continue;
            lines += 1;
            self.add(std.mem.trimRight(u8, l, "\r"));
        }
        return lines;
    }

    /// Reescribe el archivo solo con las entradas actuales (lo compacta).
    pub fn save(self: *const History, dir: std.fs.Dir, path: []const u8) void {
        const file = dir.createFile(path, .{ .mode = 0o600 }) catch return;
        defer file.close();
        for (self.entries[0..self.len]) |e| {
            file.writeAll(e) catch return;
            file.writeAll("\n") catch return;
        }
    }

    /// Añade una línea al final del archivo de historial.
    pub fn append(dir: std.fs.Dir, path: []const u8, line: []const u8) void {
        const file = dir.createFile(path, .{ .truncate = false, .mode = 0o600 }) catch return;
        defer file.close();
        file.seekFromEnd(0) catch return;
        file.writeAll(line) catch return;
        file.writeAll("\n") catch {};
    }
};

// ---------------------------------------------------------------------------
// Autocompletado
// ---------------------------------------------------------------------------

pub const max_candidates = 64;

pub const Candidate = struct {
    name: []const u8,
    /// Se llama con paréntesis: al completarlo se añade "(".
    call: bool,
};

pub const Candidates = struct {
    items: [max_candidates]Candidate = undefined,
    len: usize = 0,
    /// Había más candidatos de los que caben.
    overflow: bool = false,

    /// Añade `name` si empieza por `prefix` (sin distinguir mayúsculas) y no estaba ya.
    pub fn add(self: *Candidates, prefix: []const u8, name: []const u8, call: bool) void {
        if (!std.ascii.startsWithIgnoreCase(name, prefix)) return;
        for (self.items[0..self.len]) |c| {
            if (std.ascii.eqlIgnoreCase(c.name, name)) return;
        }
        if (self.len == max_candidates) {
            self.overflow = true;
            return;
        }
        self.items[self.len] = .{ .name = name, .call = call };
        self.len += 1;
    }

    pub fn slice(self: *Candidates) []Candidate {
        return self.items[0..self.len];
    }
};

/// Fuente de candidatos: llena `out` con los nombres que empiezan por `prefix`.
pub const Completer = struct {
    ctx: ?*anyopaque = null,
    collect: *const fn (ctx: ?*anyopaque, prefix: []const u8, out: *Candidates) void,
};

fn candidateLess(_: void, a: Candidate, b: Candidate) bool {
    return std.ascii.lessThanIgnoreCase(a.name, b.name);
}

/// Palabras reservadas del lenguaje (ver lexer.l). `call` = van seguidas de "(".
pub const keywords = [_]Candidate{
    .{ .name = "exit", .call = false },             .{ .name = "close", .call = false },
    .{ .name = "end", .call = false },              .{ .name = "help", .call = false },
    .{ .name = "info", .call = false },             .{ .name = "print", .call = true },
    .{ .name = "printline", .call = true },         .{ .name = "if", .call = true },
    .{ .name = "else", .call = false },             .{ .name = "pi", .call = false },
    .{ .name = "euler", .call = false },            .{ .name = "deg", .call = false },
    .{ .name = "xor", .call = false },              .{ .name = "nor", .call = false },
    .{ .name = "tabla_de_valores", .call = false }, .{ .name = "registro_de_valores", .call = false },
    .{ .name = "convertir", .call = true },         .{ .name = "convert", .call = true },
    .{ .name = "cambio_de_base", .call = true },    .{ .name = "bin", .call = true },
    .{ .name = "trn", .call = true },               .{ .name = "ctn", .call = true },
    .{ .name = "ptl", .call = true },               .{ .name = "quin", .call = true },
    .{ .name = "snr", .call = true },               .{ .name = "hpt", .call = true },
    .{ .name = "hep", .call = true },               .{ .name = "oct", .call = true },
    .{ .name = "nnr", .call = true },               .{ .name = "dec", .call = true },
    .{ .name = "hxl", .call = true },               .{ .name = "hex", .call = true },
    .{ .name = "rom", .call = true },               .{ .name = "for", .call = true },
    .{ .name = "in", .call = false },               .{ .name = "cargar", .call = true },
    .{ .name = "plot", .call = true },              .{ .name = "deriv", .call = true },
    .{ .name = "integral", .call = true },          .{ .name = "sum", .call = true },
    .{ .name = "decimales", .call = true },         .{ .name = "ans", .call = false },
    .{ .name = "break", .call = false },            .{ .name = "continue", .call = false },
    .{ .name = "return", .call = false },
};

fn isKeyword(word: []const u8) bool {
    for (keywords) |k| {
        if (std.ascii.eqlIgnoreCase(k.name, word)) return true;
    }
    return false;
}

// ---------------------------------------------------------------------------
// Resaltado de sintaxis
// ---------------------------------------------------------------------------

pub const color = struct {
    pub const number = "\x1b[33m";
    pub const keyword = "\x1b[35m";
    pub const func = "\x1b[34m";
    pub const literal = "\x1b[32m";
    pub const op = "\x1b[36m";
    pub const comment = "\x1b[90m";
    pub const reset = "\x1b[0m";
};

fn isIdent(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_';
}

fn isOperator(c: u8) bool {
    return std.mem.indexOfScalar(u8, "+-*/%^=<>!&|?:", c) != null;
}

/// Prefijos de los literales en otra base (b"101", x"ff", r"XIV"...).
fn isLiteralPrefix(c: u8) bool {
    return std.mem.indexOfScalar(u8, "bBtTcCqQpPxXsSoOnNhHrR", c) != null;
}

fn paint(w: *std.Io.Writer, style: []const u8, text: []const u8) !void {
    try w.writeAll(style);
    try w.writeAll(text);
    try w.writeAll(color.reset);
}

/// Escribe `s` coloreado: números, operadores, palabras reservadas,
/// llamadas a funciones, literales con base y comentarios. Solo añade
/// secuencias ANSI: el texto visible es idéntico a `s`.
pub fn highlight(w: *std.Io.Writer, s: []const u8) !void {
    var i: usize = 0;
    while (i < s.len) {
        const c = s[i];
        var j = i + 1;
        if (c == '#') {
            while (j < s.len and s[j] != '#') j += 1;
            if (j < s.len) j += 1;
            try paint(w, color.comment, s[i..j]);
        } else if (std.ascii.isDigit(c) or (c == '.' and j < s.len and std.ascii.isDigit(s[j]))) {
            while (j < s.len and (std.ascii.isDigit(s[j]) or s[j] == '.')) j += 1;
            if (j < s.len and (s[j] == 'e' or s[j] == 'E')) {
                var k = j + 1;
                if (k < s.len and (s[k] == '+' or s[k] == '-')) k += 1;
                if (k < s.len and std.ascii.isDigit(s[k])) {
                    j = k;
                    while (j < s.len and std.ascii.isDigit(s[j])) j += 1;
                }
            }
            try paint(w, color.number, s[i..j]);
        } else if (std.ascii.isAlphabetic(c)) {
            while (j < s.len and isIdent(s[j])) j += 1;
            const word = s[i..j];
            if (word.len == 1 and isLiteralPrefix(c) and j < s.len and s[j] == '"') {
                j += 1;
                while (j < s.len and s[j] != '"') j += 1;
                if (j < s.len) j += 1;
                try paint(w, color.literal, s[i..j]);
            } else if (isKeyword(word)) {
                try paint(w, color.keyword, word);
            } else {
                var k = j;
                while (k < s.len and (s[k] == ' ' or s[k] == '\t')) k += 1;
                if (k < s.len and s[k] == '(')
                    try paint(w, color.func, word)
                else
                    try w.writeAll(word);
            }
        } else if (isOperator(c)) {
            while (j < s.len and isOperator(s[j])) j += 1;
            try paint(w, color.op, s[i..j]);
        } else {
            try w.writeByte(c);
        }
        i = j;
    }
}

// ---------------------------------------------------------------------------
// Editor: máquina de estados alimentada byte a byte (independiente de la terminal)
// ---------------------------------------------------------------------------

pub const Action = enum { none, refresh, submit, eof, cancel, clear_screen, list_completions };

pub const Editor = struct {
    buf: [max_line]u8 = undefined,
    len: usize = 0,
    cursor: usize = 0, // en bytes, siempre al inicio de un carácter UTF-8
    history: *History,
    /// Posición en el historial; == history.len significa "línea nueva".
    hist_pos: usize,
    draft: [max_line]u8 = undefined, // la línea nueva mientras se navega el historial
    draft_len: usize = 0,
    state: enum { normal, esc, csi, ss3 } = .normal,
    params: [8]u8 = undefined,
    params_len: usize = 0,
    completer: ?Completer = null,
    /// Candidatos del último Tab ambiguo (para `.list_completions`).
    candidates: Candidates = .{},

    pub fn init(history: *History) Editor {
        return .{ .history = history, .hist_pos = history.len };
    }

    pub fn line(self: *const Editor) []const u8 {
        return self.buf[0..self.len];
    }

    /// Procesa un byte de entrada y dice qué debe hacer el llamador.
    pub fn feed(self: *Editor, byte: u8) Action {
        return switch (self.state) {
            .normal => self.feedNormal(byte),
            .esc => self.feedEsc(byte),
            .csi => self.feedCsi(byte),
            .ss3 => self.feedSs3(byte),
        };
    }

    fn feedNormal(self: *Editor, c: u8) Action {
        return switch (c) {
            '\r', '\n' => .submit,
            '\t' => self.complete(),
            0x1b => blk: {
                self.state = .esc;
                break :blk .none;
            },
            0x7f, 0x08 => self.backspace(),
            0x01 => self.moveTo(0), // Ctrl-A
            0x05 => self.moveTo(self.len), // Ctrl-E
            0x02 => self.left(), // Ctrl-B
            0x06 => self.right(), // Ctrl-F
            0x10 => self.historyPrev(), // Ctrl-P
            0x0e => self.historyNext(), // Ctrl-N
            0x03 => .cancel, // Ctrl-C
            0x04 => if (self.len == 0) .eof else self.delete(), // Ctrl-D
            0x0b => self.killRange(self.cursor, self.len), // Ctrl-K
            0x15 => self.killRange(0, self.cursor), // Ctrl-U
            0x17 => self.killRange(self.wordLeft(), self.cursor), // Ctrl-W
            0x0c => .clear_screen, // Ctrl-L
            else => if (c >= 0x20) self.insert(c) else .none,
        };
    }

    fn feedEsc(self: *Editor, c: u8) Action {
        self.state = .normal;
        return switch (c) {
            '[' => blk: {
                self.state = .csi;
                self.params_len = 0;
                break :blk .none;
            },
            'O' => blk: {
                self.state = .ss3;
                break :blk .none;
            },
            'b' => self.moveTo(self.wordLeft()), // Alt-B
            'f' => self.moveTo(self.wordRight()), // Alt-F
            else => .none,
        };
    }

    fn feedCsi(self: *Editor, c: u8) Action {
        // Parámetros (dígitos y ';') hasta el byte final 0x40..0x7e.
        if (c >= 0x30 and c <= 0x3f) {
            if (self.params_len < self.params.len) {
                self.params[self.params_len] = c;
                self.params_len += 1;
            }
            return .none;
        }
        self.state = .normal;
        const p = self.params[0..self.params_len];
        // Con modificador (Ctrl/Alt), p. ej. "1;5D": movimiento por palabras.
        const by_word = std.mem.indexOfScalar(u8, p, ';') != null;
        return switch (c) {
            'A' => self.historyPrev(),
            'B' => self.historyNext(),
            'C' => if (by_word) self.moveTo(self.wordRight()) else self.right(),
            'D' => if (by_word) self.moveTo(self.wordLeft()) else self.left(),
            'H' => self.moveTo(0),
            'F' => self.moveTo(self.len),
            '~' => if (std.mem.eql(u8, p, "1") or std.mem.eql(u8, p, "7"))
                self.moveTo(0)
            else if (std.mem.eql(u8, p, "4") or std.mem.eql(u8, p, "8"))
                self.moveTo(self.len)
            else if (std.mem.eql(u8, p, "3"))
                self.delete()
            else
                .none,
            else => .none,
        };
    }

    fn feedSs3(self: *Editor, c: u8) Action {
        self.state = .normal;
        return switch (c) {
            'A' => self.historyPrev(),
            'B' => self.historyNext(),
            'C' => self.right(),
            'D' => self.left(),
            'H' => self.moveTo(0),
            'F' => self.moveTo(self.len),
            else => .none,
        };
    }

    // --- edición ---

    fn insert(self: *Editor, c: u8) Action {
        if (self.len >= max_line - 1) return .none; // deja sitio para '\n'
        std.mem.copyBackwards(u8, self.buf[self.cursor + 1 .. self.len + 1], self.buf[self.cursor..self.len]);
        self.buf[self.cursor] = c;
        self.len += 1;
        self.cursor += 1;
        return .refresh;
    }

    fn insertSlice(self: *Editor, text: []const u8) bool {
        var changed = false;
        for (text) |c| {
            if (self.insert(c) == .none) break;
            changed = true;
        }
        return changed;
    }

    /// Tab: completa la palabra que hay antes del cursor. Con un solo
    /// candidato lo completa entero (y añade "(" si es una función); con
    /// varios, completa la parte común o pide que se listen.
    fn complete(self: *Editor) Action {
        const completer = self.completer orelse return .none;
        var start = self.cursor;
        while (start > 0 and isIdent(self.buf[start - 1])) start -= 1;
        if (start == self.cursor or !std.ascii.isAlphabetic(self.buf[start])) return .none;
        const typed = self.cursor - start;

        self.candidates = .{};
        completer.collect(completer.ctx, self.buf[start..self.cursor], &self.candidates);
        const cands = self.candidates.slice();
        if (cands.len == 0) return .none;
        std.mem.sort(Candidate, cands, {}, candidateLess);

        if (cands.len == 1) {
            var changed = self.insertSlice(cands[0].name[typed..]);
            const next_is_paren = self.cursor < self.len and self.buf[self.cursor] == '(';
            if (cands[0].call and !next_is_paren) changed = self.insertSlice("(") or changed;
            return if (changed) .refresh else .none;
        }

        var common = cands[0].name.len;
        for (cands[1..]) |c| {
            var i: usize = 0;
            while (i < common and i < c.name.len and
                std.ascii.toLower(c.name[i]) == std.ascii.toLower(cands[0].name[i])) i += 1;
            common = i;
        }
        if (common > typed and self.insertSlice(cands[0].name[typed..common])) return .refresh;
        return .list_completions;
    }

    fn backspace(self: *Editor) Action {
        if (self.cursor == 0) return .none;
        return self.killRange(prevChar(self.line(), self.cursor), self.cursor);
    }

    fn delete(self: *Editor) Action {
        if (self.cursor >= self.len) return .none;
        return self.killRange(self.cursor, nextChar(self.line(), self.cursor));
    }

    fn killRange(self: *Editor, from: usize, to: usize) Action {
        if (from >= to) return .none;
        std.mem.copyForwards(u8, self.buf[from..], self.buf[to..self.len]);
        self.len -= to - from;
        self.cursor = from;
        return .refresh;
    }

    fn left(self: *Editor) Action {
        return self.moveTo(prevChar(self.line(), self.cursor));
    }

    fn right(self: *Editor) Action {
        return self.moveTo(nextChar(self.line(), self.cursor));
    }

    fn moveTo(self: *Editor, pos: usize) Action {
        if (pos == self.cursor) return .none;
        self.cursor = pos;
        return .refresh;
    }

    fn wordLeft(self: *const Editor) usize {
        var i = self.cursor;
        while (i > 0 and !isWord(self.buf[i - 1])) i -= 1;
        while (i > 0 and isWord(self.buf[i - 1])) i -= 1;
        return i;
    }

    fn wordRight(self: *const Editor) usize {
        var i = self.cursor;
        while (i < self.len and !isWord(self.buf[i])) i += 1;
        while (i < self.len and isWord(self.buf[i])) i += 1;
        return i;
    }

    // --- historial ---

    fn historyPrev(self: *Editor) Action {
        if (self.hist_pos == 0) return .none;
        if (self.hist_pos == self.history.len) {
            @memcpy(self.draft[0..self.len], self.line());
            self.draft_len = self.len;
        }
        self.hist_pos -= 1;
        self.load(self.history.entries[self.hist_pos]);
        return .refresh;
    }

    fn historyNext(self: *Editor) Action {
        if (self.hist_pos >= self.history.len) return .none;
        self.hist_pos += 1;
        if (self.hist_pos == self.history.len)
            self.load(self.draft[0..self.draft_len])
        else
            self.load(self.history.entries[self.hist_pos]);
        return .refresh;
    }

    fn load(self: *Editor, text: []const u8) void {
        const n = @min(text.len, max_line - 1);
        std.mem.copyForwards(u8, self.buf[0..n], text[0..n]);
        self.len = n;
        self.cursor = n;
    }
};

fn isWord(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_' or c >= 0x80;
}

fn isContinuation(c: u8) bool {
    return c & 0xc0 == 0x80;
}

fn prevChar(s: []const u8, i: usize) usize {
    if (i == 0) return 0;
    var j = i - 1;
    while (j > 0 and isContinuation(s[j])) j -= 1;
    return j;
}

fn nextChar(s: []const u8, i: usize) usize {
    if (i >= s.len) return s.len;
    var j = i + 1;
    while (j < s.len and isContinuation(s[j])) j += 1;
    return j;
}

/// Columnas que ocupa `s` en pantalla (un carácter por punto de código).
pub fn displayWidth(s: []const u8) usize {
    var n: usize = 0;
    for (s) |c| {
        if (!isContinuation(c)) n += 1;
    }
    return n;
}

// ---------------------------------------------------------------------------
// Terminal
// ---------------------------------------------------------------------------

const has_termios = switch (builtin.os.tag) {
    .linux, .macos, .freebsd, .netbsd, .openbsd, .dragonfly => true,
    else => false,
};

const stdin_fd = 0;
const stdout_fd = 1;

fn writeOut(bytes: []const u8) void {
    std.fs.File.stdout().writeAll(bytes) catch {};
}

extern fn colors_enabled() c_int; // NO_COLOR, --no-color (ui/colors.c)

var use_color: ?bool = null;

fn colorEnabled() bool {
    if (use_color == null) {
        const term = std.posix.getenv("TERM") orelse "";
        use_color = colors_enabled() != 0 and !std.mem.eql(u8, term, "dumb");
    }
    return use_color.?;
}

fn refresh(ed: *const Editor) void {
    // Cada byte puede llevar como mucho un color y un reset alrededor.
    var out: [max_line * 12 + 64]u8 = undefined;
    var w = std.Io.Writer.fixed(&out);
    w.writeAll("\r") catch return;
    if (colorEnabled()) {
        paint(&w, prompt_style, prompt) catch return;
        highlight(&w, ed.line()) catch return;
    } else {
        w.writeAll(prompt) catch return;
        w.writeAll(ed.line()) catch return;
    }
    w.writeAll("\x1b[K") catch return;
    const back = displayWidth(ed.line()[ed.cursor..]);
    if (back > 0) w.print("\x1b[{d}D", .{back}) catch return;
    writeOut(w.buffered());
}

fn terminalWidth() usize {
    var ws: std.posix.winsize = undefined;
    const rc = std.posix.system.ioctl(stdout_fd, std.posix.T.IOCGWINSZ, @intFromPtr(&ws));
    if (std.posix.errno(rc) != .SUCCESS or ws.col == 0) return 80;
    return ws.col;
}

/// Muestra en columnas los candidatos de un Tab ambiguo.
fn listCompletions(ed: *Editor) void {
    const cands = ed.candidates.slice();
    var widest: usize = 0;
    for (cands) |c| widest = @max(widest, c.name.len);
    const col_w = widest + 2;
    const per_row = @max(1, terminalWidth() / col_w);
    writeOut("\n");
    for (cands, 0..) |c, i| {
        writeOut(c.name);
        const last_in_row = (i + 1) % per_row == 0 or i + 1 == cands.len;
        if (last_in_row) {
            writeOut("\n");
        } else {
            var pad: usize = col_w - c.name.len;
            while (pad > 0) : (pad -= 1) writeOut(" ");
        }
    }
    if (ed.candidates.overflow) writeOut("...\n");
}

// --- fuentes de candidatos: palabras reservadas, builtins (C) y símbolos (Zig) ---

extern fn builtin_names_at(i: usize) ?[*:0]const u8;
extern fn symbol_for_each_name(
    callback: *const fn (name: [*]const u8, len: usize, kind: c_int, ctx: ?*anyopaque) callconv(.c) void,
    ctx: ?*anyopaque,
) void;

const Collecting = struct { prefix: []const u8, out: *Candidates };

fn collectSymbol(name: [*]const u8, len: usize, kind: c_int, ctx: ?*anyopaque) callconv(.c) void {
    const c: *Collecting = @ptrCast(@alignCast(ctx.?));
    c.out.add(c.prefix, name[0..len], kind == 1);
}

fn collectAll(_: ?*anyopaque, prefix: []const u8, out: *Candidates) void {
    for (keywords) |k| out.add(prefix, k.name, k.call);
    var i: usize = 0;
    while (builtin_names_at(i)) |names| : (i += 1) {
        var it = std.mem.splitScalar(u8, std.mem.span(names), '|');
        while (it.next()) |alias| out.add(prefix, alias, true);
    }
    var ctx = Collecting{ .prefix = prefix, .out = out };
    symbol_for_each_name(collectSymbol, &ctx);
}

/// Lo que se entrega a flex cuando se pulsa Ctrl-C (ver lexer.l).
const cancel_text = "\x03";

/// Lee y edita una línea en modo raw. Devuelve null en EOF y `cancel_text` si
/// se cancela con Ctrl-C.
fn readInteractive(ed: *Editor) ?[]const u8 {
    const original = std.posix.tcgetattr(stdin_fd) catch return null;
    var raw = original;
    raw.lflag.ICANON = false;
    raw.lflag.ECHO = false;
    raw.lflag.ISIG = false; // Ctrl-C lo gestionamos nosotros para no dejar la terminal en raw
    raw.lflag.IEXTEN = false;
    raw.iflag.ICRNL = false;
    raw.iflag.IXON = false;
    raw.cc[@intFromEnum(std.posix.V.MIN)] = 1;
    raw.cc[@intFromEnum(std.posix.V.TIME)] = 0;
    std.posix.tcsetattr(stdin_fd, .FLUSH, raw) catch return null;
    defer std.posix.tcsetattr(stdin_fd, .FLUSH, original) catch {};

    refresh(ed);
    while (true) {
        var byte: [1]u8 = undefined;
        const n = std.posix.read(stdin_fd, &byte) catch return null;
        if (n == 0) return null;
        switch (ed.feed(byte[0])) {
            .none => {},
            .refresh => refresh(ed),
            .submit => {
                writeOut("\n");
                return ed.line();
            },
            .eof => {
                writeOut("\n");
                return null;
            },
            .cancel => {
                writeOut("^C\n");
                return cancel_text;
            },
            .clear_screen => {
                writeOut("\x1b[H\x1b[2J");
                refresh(ed);
            },
            .list_completions => {
                listCompletions(ed);
                refresh(ed);
            },
        }
    }
}

var global_history: ?History = null;
var history_path_buf: [std.fs.max_path_bytes]u8 = undefined;
var history_path: ?[]const u8 = null;

/// $CALC_HISTORY, o $HOME/.calc_history. null = no guardar.
fn historyPath() ?[]const u8 {
    if (std.posix.getenv("CALC_HISTORY")) |p| return if (p.len > 0) p else null;
    const home = std.posix.getenv("HOME") orelse return null;
    return std.fmt.bufPrint(&history_path_buf, "{s}/.calc_history", .{home}) catch null;
}

fn initHistory() void {
    global_history = History.init(std.heap.c_allocator);
    history_path = historyPath();
    const path = history_path orelse return;
    // Si el archivo ha crecido mucho, se reescribe con las últimas entradas.
    if (global_history.?.load(std.fs.cwd(), path) > 2 * max_history)
        global_history.?.save(std.fs.cwd(), path);
}
var pending: [max_line]u8 = undefined; // resto de la última línea no entregado aún a flex
var pending_start: usize = 0;
var pending_end: usize = 0;
var interactive: ?bool = null;
/// Lo entregado a flex es un Ctrl-C. Público para poder simularlo en los tests.
pub var cancel_pending = false;

export fn line_editor_take_cancel() callconv(.c) c_int {
    defer cancel_pending = false;
    return @intFromBool(cancel_pending);
}

fn isInteractive() bool {
    // En Windows la consola ya ofrece historial y flechas por sí misma.
    if (!has_termios) return false;
    if (interactive == null) {
        interactive = std.posix.isatty(stdin_fd) and std.posix.isatty(stdout_fd);
    }
    return interactive.?;
}

/// Punto de entrada para YY_INPUT: copia hasta `max` bytes en `buf`. 0 = EOF.
export fn line_editor_read(buf: [*c]u8, max: usize) callconv(.c) usize {
    if (max == 0) return 0;

    if (!has_termios or !isInteractive()) {
        return std.fs.File.stdin().read(buf[0..max]) catch 0;
    }

    if (pending_start == pending_end) {
        if (global_history == null) initHistory();
        var ed = Editor.init(&global_history.?);
        ed.completer = .{ .collect = collectAll };
        const text = readInteractive(&ed) orelse return 0;
        if (text.ptr == cancel_text.ptr) {
            cancel_pending = true;
        } else if (global_history.?.push(text)) {
            if (history_path) |path| History.append(std.fs.cwd(), path, text);
        }
        @memcpy(pending[0..text.len], text);
        pending[text.len] = '\n';
        pending_start = 0;
        pending_end = text.len + 1;
    }

    const n = @min(max, pending_end - pending_start);
    @memcpy(buf[0..n], pending[pending_start .. pending_start + n]);
    pending_start += n;
    return n;
}

/// Para yyerror: en modo interactivo la línea ya está en pantalla, así que
/// basta con señalar la columna bajo el prompt.
export fn line_editor_is_interactive() callconv(.c) c_int {
    return @intFromBool(isInteractive());
}

/// Ancho del prompt en columnas (para alinear el ^ de los errores).
export fn line_editor_prompt_width() callconv(.c) c_int {
    return @intCast(displayWidth(prompt));
}
