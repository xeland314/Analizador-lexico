//! Editor de línea mínimo para el modo interactivo (sin dependencias).
//!
//! Flex obtiene su entrada a través de `line_editor_read` (ver YY_INPUT en
//! lexer.l). Si stdin y stdout son una terminal POSIX, la línea se edita en
//! modo raw con:
//!   ← →  / Ctrl-B Ctrl-F     mover el cursor (Ctrl/Alt + ← → por palabras)
//!   ↑ ↓  / Ctrl-P Ctrl-N     historial; Ctrl-R busca en él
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
const charWidth = @import("char_width.zig").charWidth;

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
    .{ .name = "return", .call = false },           .{ .name = "len", .call = true },
    .{ .name = "imaginarios", .call = true },       .{ .name = "conj", .call = true },
    .{ .name = "re", .call = true },                .{ .name = "im", .call = true },
    .{ .name = "arg", .call = true },
    .{ .name = "ordenar", .call = true },           .{ .name = "media", .call = true },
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

/// Búsqueda con Ctrl-R. La línea original sigue en `Editor.buf` hasta que se
/// acepta una coincidencia, así que cancelar es olvidar la búsqueda.
const Search = struct {
    query: [64]u8 = undefined,
    len: usize = 0,
    match: ?usize = null, // posición en el historial
    at: usize = 0, // dónde empieza lo buscado dentro de la coincidencia
    /// No hay más coincidencias: se sigue mostrando la última.
    failed: bool = false,

    fn text(self: *const Search) []const u8 {
        return self.query[0..self.len];
    }
};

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
    search: ?Search = null,
    params: [8]u8 = undefined,
    params_len: usize = 0,
    /// Bytes ya recibidos de un carácter UTF-8 que aún no está completo.
    partial: [4]u8 = undefined,
    partial_len: usize = 0,
    completer: ?Completer = null,
    /// Candidatos del último Tab ambiguo (para `.list_completions`).
    candidates: Candidates = .{},

    pub fn init(history: *History) Editor {
        return .{ .history = history, .hist_pos = history.len };
    }

    pub fn line(self: *const Editor) []const u8 {
        return self.buf[0..self.len];
    }

    /// Lo que debe verse en pantalla. El prompt de la búsqueda se escribe en `buf`.
    pub fn view(self: *const Editor, buf: *[128]u8) View {
        const own = View{ .text = self.line(), .cursor = self.cursor };
        const search = if (self.search) |*found| found else return own;
        const label = if (search.failed) "búsqueda fallida" else "búsqueda";
        return .{
            .prompt = std.fmt.bufPrint(buf, "({s})`{s}': ", .{ label, search.text() }) catch unreachable,
            .text = if (search.match) |m| self.historyLine(m) else own.text,
            .cursor = if (search.match != null) search.at else own.cursor,
        };
    }

    /// Tras un Esc no ha llegado nada más: era la tecla, no una secuencia.
    pub fn loneEscape(self: *Editor) void {
        if (self.state == .esc) self.state = .normal;
    }

    /// Procesa un byte de entrada y dice qué debe hacer el llamador.
    /// El texto es siempre UTF-8 válido si lo es el historial (ver formal/Calculadora/Editor.lean).
    pub fn feed(self: *Editor, byte: u8) Action {
        if (!isContinuation(byte)) self.partial_len = 0;
        return switch (self.state) {
            .normal => if (self.search != null) self.feedSearch(byte) else self.feedNormal(byte),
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
            0x12 => blk: { // Ctrl-R
                self.search = .{};
                break :blk .refresh;
            },
            0x03 => .cancel, // Ctrl-C
            0x04 => if (self.len == 0) .eof else self.delete(), // Ctrl-D
            0x0b => self.killRange(self.cursor, self.len), // Ctrl-K
            0x15 => self.killRange(0, self.cursor), // Ctrl-U
            0x17 => self.killRange(self.wordLeft(), self.cursor), // Ctrl-W
            0x0c => .clear_screen, // Ctrl-L
            else => if (c >= 0x20) self.typed(c) else .none,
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

    /// Junta los bytes tecleados y devuelve el carácter cuando está completo.
    /// Los que no forman un carácter UTF-8 se descartan.
    fn gather(self: *Editor, c: u8) ?[]const u8 {
        self.partial[self.partial_len] = c;
        self.partial_len += 1;
        const n = std.unicode.utf8ByteSequenceLength(self.partial[0]) catch {
            self.partial_len = 0;
            return null;
        };
        if (self.partial_len < n) return null;
        self.partial_len = 0;
        const char = self.partial[0..n];
        return if (std.unicode.utf8ValidateSlice(char)) char else null;
    }

    /// Inserta un carácter tecleado: entero, o nada si no cabe.
    fn typed(self: *Editor, c: u8) Action {
        const char = self.gather(c) orelse return .none;
        if (self.len + char.len > max_line - 1) return .none;
        return if (self.insertSlice(char)) .refresh else .none;
    }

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
        const typed_len = self.cursor - start;

        self.candidates = .{};
        completer.collect(completer.ctx, self.buf[start..self.cursor], &self.candidates);
        const cands = self.candidates.slice();
        if (cands.len == 0) return .none;
        std.mem.sort(Candidate, cands, {}, candidateLess);

        if (cands.len == 1) {
            var changed = self.insertSlice(cands[0].name[typed_len..]);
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
        if (common > typed_len and self.insertSlice(cands[0].name[typed_len..common])) return .refresh;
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
        self.goToHistory(self.hist_pos - 1);
        return .refresh;
    }

    fn goToHistory(self: *Editor, pos: usize) void {
        if (self.hist_pos == self.history.len) {
            @memcpy(self.draft[0..self.len], self.line());
            self.draft_len = self.len;
        }
        self.hist_pos = pos;
        self.load(self.historyLine(pos));
    }

    /// Una línea del historial, recortada a los caracteres enteros que admite el editor.
    fn historyLine(self: *const Editor, pos: usize) []const u8 {
        const entry = self.history.entries[pos];
        if (entry.len < max_line) return entry;
        var end: usize = max_line - 1;
        while (end > 0 and isContinuation(entry[end])) end -= 1;
        return entry[0..end];
    }

    fn historyNext(self: *Editor) Action {
        if (self.hist_pos >= self.history.len) return .none;
        self.hist_pos += 1;
        if (self.hist_pos == self.history.len)
            self.load(self.draft[0..self.draft_len])
        else
            self.load(self.historyLine(self.hist_pos));
        return .refresh;
    }

    fn load(self: *Editor, text: []const u8) void {
        @memcpy(self.buf[0..text.len], text);
        self.len = text.len;
        self.cursor = text.len;
    }

    // --- búsqueda en el historial ---

    fn feedSearch(self: *Editor, c: u8) Action {
        const search = &self.search.?;
        switch (c) {
            0x12 => if (search.len > 0) self.searchBack(search.match orelse self.history.len), // Ctrl-R: otra anterior
            0x7f, 0x08 => {
                // Con menos texto puede valer una más reciente: se empieza de nuevo.
                search.len = prevChar(search.text(), search.len);
                search.match = null;
                search.failed = false;
                if (search.len > 0) self.searchBack(self.history.len);
            },
            0x03, 0x07 => self.search = null, // Ctrl-C, Ctrl-G
            else => {
                if (c >= 0x20) {
                    const char = self.gather(c) orelse return .none;
                    if (search.len + char.len > search.query.len) return .none;
                    @memcpy(search.query[search.len..][0..char.len], char);
                    search.len += char.len;
                    // La coincidencia actual puede seguir valiendo.
                    self.searchBack(if (search.match) |m| m + 1 else self.history.len);
                    return .refresh;
                }
                // Enter, Esc y las demás teclas aceptan la coincidencia y luego
                // hacen lo de siempre.
                self.acceptSearch();
                const action = self.feedNormal(c);
                return if (action == .none) .refresh else action;
            },
        }
        return .refresh;
    }

    /// Busca la coincidencia más reciente anterior a `end`, sin distinguir
    /// mayúsculas, como el autocompletado.
    fn searchBack(self: *Editor, end: usize) void {
        const search = &self.search.?;
        var i = end;
        while (i > 0) {
            i -= 1;
            const text = self.historyLine(i);
            const at = std.ascii.indexOfIgnoreCase(text, search.text()) orelse continue;
            // Otro Ctrl-R debe cambiar lo que se ve: las repetidas se saltan.
            if (search.match) |m| {
                if (i < m and std.mem.eql(u8, text, self.historyLine(m))) continue;
            }
            search.match = i;
            search.at = at;
            search.failed = false;
            return;
        }
        search.failed = true;
    }

    fn acceptSearch(self: *Editor) void {
        const search = self.search.?;
        self.search = null;
        const m = search.match orelse return;
        self.goToHistory(m); // ↑ y ↓ siguen desde aquí, y el borrador no se pierde
        self.cursor = search.at;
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

// ---------------------------------------------------------------------------
// Disposición en pantalla: qué fila y columna ocupa cada carácter
// ---------------------------------------------------------------------------

const Char = struct { len: usize, width: usize, printable: bool };

/// Carácter que empieza en `s[i]`. Los controles (pueden llegar del archivo de
/// historial) y los bytes que no son UTF-8 cuentan uno a uno como una columna,
/// porque `sanitize` los sustituye al pintarlos.
fn charAt(s: []const u8, i: usize) Char {
    const bad = Char{ .len = 1, .width = 1, .printable = false };
    const n = std.unicode.utf8ByteSequenceLength(s[i]) catch return bad;
    if (i + n > s.len) return bad;
    const cp = std.unicode.utf8Decode(s[i..][0..n]) catch return bad;
    if (cp < 0x20 or (cp >= 0x7f and cp < 0xa0)) return bad;
    return .{ .len = n, .width = charWidth(cp), .printable = true };
}

/// Copia `s` en `out` cambiando lo que no se puede pintar por un espacio
/// (tabulador) o un '?'. Conserva la longitud, así que los índices siguen
/// valiendo. Devuelve lo que cabe.
fn sanitize(out: []u8, s: []const u8) []u8 {
    var i: usize = 0;
    while (i < s.len) {
        const ch = charAt(s, i);
        if (i + ch.len > out.len) break;
        if (ch.printable)
            @memcpy(out[i..][0..ch.len], s[i..][0..ch.len])
        else
            out[i] = if (s[i] == '\t') ' ' else '?';
        i += ch.len;
    }
    return out[0..i];
}

/// Columnas que ocupa `s` en pantalla si cabe en una fila.
pub fn displayWidth(s: []const u8) usize {
    return flow(s, s.len, std.math.maxInt(usize)).col;
}

pub const Pos = struct { row: usize = 0, col: usize = 0 };

/// Dónde queda la terminal tras escribir `s[0..at]` desde el principio de una
/// fila. Con la fila llena se queda en `col == width`: las terminales no saltan
/// de fila hasta que llega el carácter siguiente.
fn flow(s: []const u8, at: usize, width: usize) Pos {
    var pos = Pos{};
    var i: usize = 0;
    while (i < at) {
        const ch = charAt(s, i);
        // Un carácter ancho que no cabe al final pasa entero a la fila siguiente.
        if (ch.width > 0 and pos.col > 0 and pos.col + ch.width > width)
            pos = .{ .row = pos.row + 1 };
        pos.col += ch.width;
        i += ch.len;
    }
    return pos;
}

/// Celda del carácter que empieza en `s[at]` (o del que se escribiría al final).
pub fn locate(s: []const u8, at: usize, width: usize) Pos {
    const pos = flow(s, at, width);
    const next = if (at < s.len) @max(1, charAt(s, at).width) else 1;
    return if (pos.col > 0 and pos.col + next > width) .{ .row = pos.row + 1 } else pos;
}

pub const View = struct { prompt: []const u8 = prompt, text: []const u8, cursor: usize };

/// Pinta la línea, que puede ocupar varias filas, y recuerda lo pintado para
/// volver a la primera fila la próxima vez. Solo escribe en `w` y recibe el
/// ancho, así que no necesita una terminal.
pub const Painter = struct {
    color: bool = false,
    /// Lo último pintado (prompt y texto) y el cursor dentro de ello. Con el
    /// texto, y no solo la fila, se sabe dónde está el cursor aunque haya
    /// cambiado el ancho, porque la terminal redistribuye las filas.
    shown: [max_line + 256]u8 = undefined,
    len: usize = 0,
    cursor: usize = 0,

    /// Repinta con el cursor en su sitio.
    pub fn refresh(self: *Painter, w: *std.Io.Writer, v: View, width: usize) !void {
        try self.draw(w, v, width);
        const shown = self.shown[0..self.len];
        // Un espacio tras el texto, para que siempre haya una celda bajo el
        // cursor: con la fila llena obliga a pasar a la siguiente, y si cambia
        // el ancho el cursor se mueve con esa celda.
        try w.writeAll(" ");
        const end = locate(shown, shown.len, width);
        const target = locate(shown, self.cursor, width);
        if (end.row > target.row) try w.print("\x1b[{d}A", .{end.row - target.row});
        try w.writeAll("\r");
        if (target.col > 0) try w.print("\x1b[{d}C", .{target.col});
    }

    /// Deja la línea completa seguida de `suffix` y baja a la fila siguiente,
    /// esté donde esté el cursor, para que no la pise la salida que venga.
    pub fn finish(self: *Painter, w: *std.Io.Writer, v: View, width: usize, suffix: []const u8) !void {
        try self.draw(w, v, width);
        try w.writeAll(suffix);
        try w.writeAll("\r\n");
        self.reset();
    }

    /// El cursor ya no está en la línea pintada, sino al principio de una fila libre.
    pub fn reset(self: *Painter) void {
        self.len = 0;
        self.cursor = 0;
    }

    /// Borra lo anterior y escribe el texto; el cursor queda al final.
    fn draw(self: *Painter, w: *std.Io.Writer, v: View, width: usize) !void {
        const up = locate(self.shown[0..self.len], self.cursor, width).row;
        if (up > 0) try w.print("\x1b[{d}A", .{up});
        try w.writeAll("\r\x1b[J");

        const head = sanitize(&self.shown, v.prompt);
        const text = sanitize(self.shown[head.len..], v.text);
        self.len = head.len + text.len;
        self.cursor = head.len + @min(v.cursor, text.len);
        if (self.color) {
            try paint(w, prompt_style, head);
            try highlight(w, text);
        } else {
            try w.writeAll(self.shown[0..self.len]);
        }
    }
};

/// Muestra en columnas los candidatos de un Tab ambiguo.
pub fn listCompletions(w: *std.Io.Writer, candidates: *Candidates, width: usize) !void {
    const cands = candidates.slice();
    var widest: usize = 0;
    for (cands) |c| widest = @max(widest, c.name.len);
    const col_w = widest + 2;
    const per_row = @max(1, width / col_w);
    for (cands, 0..) |c, i| {
        try w.writeAll(c.name);
        const last_in_row = (i + 1) % per_row == 0 or i + 1 == cands.len;
        if (last_in_row)
            try w.writeAll("\r\n")
        else
            try w.splatByteAll(' ', col_w - c.name.len);
    }
    if (candidates.overflow) try w.writeAll("...\r\n");
}

const error_indent = 3; // la línea repetida se alinea con el texto tras ">> "

/// Cómo señalar un error de sintaxis: la columna del ^ y lo que hay que
/// escribir encima, vacío si la línea ya está en pantalla justo encima.
pub const ErrorMark = struct { col: usize, excerpt: []const u8 };

/// El error está en `s[at]`, pintado tras el prompt: basta el ^ si cae en la
/// última fila. Si no, hay que repetir la línea (null).
pub fn markOnScreen(s: []const u8, at: usize, width: usize) ?ErrorMark {
    var buf: [max_line + prompt.len]u8 = undefined;
    @memcpy(buf[0..prompt.len], prompt);
    const shown = buf[0 .. prompt.len + sanitize(buf[prompt.len..], s).len];
    const pos = locate(shown, prompt.len + @min(at, shown.len - prompt.len), width);
    const last = flow(shown, shown.len, width).row;
    if (pos.row < last) return null;
    // Al final de una fila llena el ^ no cabe detrás: va bajo el último carácter.
    return .{ .col = if (pos.row > last) width - 1 else pos.col, .excerpt = "" };
}

/// Repite la línea en `out` o, si no cabe en una fila, el trozo que rodea al
/// error entre puntos suspensivos.
pub fn markExcerpt(out: []u8, s: []const u8, at: usize, width: usize) ErrorMark {
    const dots = "…";
    var buf: [max_line]u8 = undefined;
    const text = sanitize(&buf, s);
    const col = @min(at, text.len);
    var from: usize = 0;
    var to = text.len;
    if (displayWidth(text) + error_indent >= width) {
        // Sitio para el sangrado, los puntos de ambos lados y el ^ al final.
        const room = @max(width, error_indent + 10) - error_indent - 3;
        from = col;
        to = col;
        var used: usize = 0;
        takeLeft(text, &from, &used, room / 2);
        while (to < text.len) {
            const ch = charAt(text, to);
            if (used + ch.width > room) break;
            used += ch.width;
            to += ch.len;
        }
        takeLeft(text, &from, &used, room);
    }
    var w = std.Io.Writer.fixed(out);
    if (from > 0) w.writeAll(dots) catch {};
    w.writeAll(text[from..to]) catch {};
    if (to < text.len) w.writeAll(dots) catch {};
    return .{
        .col = error_indent + displayWidth(text[from..col]) + @as(usize, if (from > 0) 1 else 0),
        .excerpt = w.buffered(),
    };
}

/// Retrocede `from` mientras quepa en `room` columnas.
fn takeLeft(s: []const u8, from: *usize, used: *usize, room: usize) void {
    while (from.* > 0) {
        const p = prevChar(s, from.*);
        const n = displayWidth(s[p..from.*]);
        if (used.* + n > room) return;
        used.* += n;
        from.* = p;
    }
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
const stderr_fd = 2;

extern fn colors_enabled() c_int; // NO_COLOR, --no-color (ui/colors.c)

var use_color: ?bool = null;

fn colorEnabled() bool {
    if (use_color == null) {
        const term = std.posix.getenv("TERM") orelse "";
        use_color = colors_enabled() != 0 and !std.mem.eql(u8, term, "dumb");
    }
    return use_color.?;
}

/// Ancho de la terminal conectada a `fd`, o null si no lo es o no lo dice.
fn terminalWidth(fd: c_int) ?usize {
    if (!has_termios) return null;
    var ws: std.posix.winsize = undefined;
    const rc = std.posix.system.ioctl(fd, std.posix.T.IOCGWINSZ, @intFromPtr(&ws));
    if (std.posix.errno(rc) != .SUCCESS or ws.col == 0) return null;
    return ws.col;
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
    // Sin vaciar la entrada (.FLUSH): al pegar varias líneas, las siguientes ya
    // están esperando.
    std.posix.tcsetattr(stdin_fd, .DRAIN, raw) catch return null;
    defer std.posix.tcsetattr(stdin_fd, .DRAIN, original) catch {};

    var out: [16 * 1024]u8 = undefined; // un repintado entero en una sola escritura
    var stdout = std.fs.File.stdout().writerStreaming(&out);
    const w = &stdout.interface;
    var painter = Painter{ .color = colorEnabled() };
    var action: Action = .refresh;
    while (true) {
        // En cada vuelta, por si ha cambiado el tamaño de la ventana.
        const width = terminalWidth(stdout_fd) orelse 80;
        const done = perform(action, ed, &painter, w, width) catch false;
        w.flush() catch {};
        if (done) return switch (action) {
            .submit => ed.line(),
            .cancel => cancel_text,
            else => null,
        };
        var byte: [1]u8 = undefined;
        const n = std.posix.read(stdin_fd, &byte) catch return null;
        if (n == 0) return null;
        action = ed.feed(byte[0]);
        if (byte[0] == 0x1b and !inputWithin(100)) ed.loneEscape();
    }
}

/// ¿Llega algo por stdin en `ms` milisegundos? Los bytes de una tecla como ←
/// (Esc [ D) llegan juntos, así que distingue la tecla Esc de una secuencia.
fn inputWithin(ms: i32) bool {
    var fds = [_]std.posix.pollfd{.{ .fd = stdin_fd, .events = std.posix.POLL.IN, .revents = 0 }};
    return (std.posix.poll(&fds, ms) catch 1) != 0;
}

/// Lleva a la pantalla una acción del editor. Devuelve true si la línea ha terminado.
pub fn perform(action: Action, ed: *Editor, painter: *Painter, w: *std.Io.Writer, width: usize) !bool {
    var buf: [128]u8 = undefined;
    const view = ed.view(&buf);
    switch (action) {
        .none => {},
        .refresh => try painter.refresh(w, view, width),
        .submit, .eof, .cancel => {
            try painter.finish(w, view, width, if (action == .cancel) "^C" else "");
            return true;
        },
        .clear_screen => {
            try w.writeAll("\x1b[H\x1b[2J");
            painter.reset();
            try painter.refresh(w, view, width);
        },
        .list_completions => {
            try painter.finish(w, view, width, "");
            try listCompletions(w, &ed.candidates, width);
            try painter.refresh(w, view, width);
        },
    }
    return false;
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

/// Para yyerror: devuelve la columna del ^ que señala `line[col]` y deja en
/// `out` el texto que hay que escribir encima (vacío: ya está en pantalla).
export fn line_editor_mark_error(line: [*:0]const u8, col: usize, out: [*]u8, cap: usize) callconv(.c) c_int {
    const text = std.mem.span(line);
    const mark = blk: {
        // La línea solo está en pantalla si es la última tecleada; la de un
        // archivo, el cuerpo de una función o un bloque anterior, no.
        if (isInteractive() and pending_end > 0 and std.mem.eql(u8, text, pending[0 .. pending_end - 1])) {
            if (markOnScreen(text, col, terminalWidth(stdout_fd) orelse 80)) |m| break :blk m;
        }
        break :blk markExcerpt(out[0 .. cap - 1], text, col, terminalWidth(stderr_fd) orelse std.math.maxInt(u16));
    };
    out[mark.excerpt.len] = 0;
    return @intCast(mark.col);
}
