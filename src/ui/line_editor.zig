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
//!   Ctrl-C cancela la línea, Ctrl-D en una línea vacía termina la entrada.
//! En cualquier otro caso (tuberías, archivos, WASM, Windows) se lee stdin tal cual.
const std = @import("std");
const builtin = @import("builtin");

pub const max_line = 1024;
pub const max_history = 256;
const prompt = "\x1b[1;36m›\x1b[0m ";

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
        if (std.mem.trim(u8, line, " \t").len == 0) return;
        if (self.len > 0 and std.mem.eql(u8, self.entries[self.len - 1], line)) return;
        const copy = self.allocator.dupe(u8, line) catch return;
        if (self.len == max_history) {
            self.allocator.free(self.entries[0]);
            std.mem.copyForwards([]u8, self.entries[0 .. max_history - 1], self.entries[1..]);
            self.len -= 1;
        }
        self.entries[self.len] = copy;
        self.len += 1;
    }
};

// ---------------------------------------------------------------------------
// Editor: máquina de estados alimentada byte a byte (independiente de la terminal)
// ---------------------------------------------------------------------------

pub const Action = enum { none, refresh, submit, eof, cancel, clear_screen };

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

fn refresh(ed: *const Editor) void {
    var out: [max_line * 2 + 64]u8 = undefined;
    const back = displayWidth(ed.line()[ed.cursor..]);
    const text = if (back > 0)
        std.fmt.bufPrint(&out, "\r{s}{s}\x1b[K\x1b[{d}D", .{ prompt, ed.line(), back })
    else
        std.fmt.bufPrint(&out, "\r{s}{s}\x1b[K", .{ prompt, ed.line() });
    writeOut(text catch return);
}

/// Lee y edita una línea en modo raw. Devuelve null en EOF.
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
                ed.* = Editor.init(ed.history);
                refresh(ed);
            },
            .clear_screen => {
                writeOut("\x1b[H\x1b[2J");
                refresh(ed);
            },
        }
    }
}

var global_history: ?History = null;
var pending: [max_line]u8 = undefined; // resto de la última línea no entregado aún a flex
var pending_start: usize = 0;
var pending_end: usize = 0;
var interactive: ?bool = null;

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
        if (global_history == null) global_history = History.init(std.heap.c_allocator);
        var ed = Editor.init(&global_history.?);
        const text = readInteractive(&ed) orelse return 0;
        global_history.?.add(text);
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
