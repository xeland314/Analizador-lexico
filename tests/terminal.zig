//! Emulador de terminal mínimo: interpreta lo que escribe el editor para poder
//! comprobar la pantalla y el cursor resultantes. Falla ante una secuencia que
//! no conoce. Las anchuras van aparte de las del editor a propósito.
const std = @import("std");

pub const max_width = 200;
pub const max_height = 80;
/// Celda en la que no se ha escrito; un espacio escrito sí es texto.
const blank: u21 = 1;
/// Segunda celda de un carácter ancho.
const tail: u21 = 0;

const Row = struct {
    cells: [max_width]u21 = @splat(blank),
    /// La fila sigue en la de abajo porque el texto no cabía.
    wrapped: bool = false,
};

pub const Terminal = struct {
    width: usize,
    height: usize,
    rows: [max_height]Row = @splat(.{}),
    row: usize = 0,
    col: usize = 0,
    /// Última columna ocupada: el salto espera al carácter siguiente.
    pending_wrap: bool = false,
    scrolled: usize = 0,

    pub fn init(width: usize, height: usize) Terminal {
        return .{ .width = width, .height = height };
    }

    fn cellWidth(cp: u21) usize {
        return switch (cp) {
            0x300...0x36f, 0x200d, 0xfe0f => 0,
            0x4e00...0x9fff, 0x1f600...0x1f64f => 2,
            else => 1,
        };
    }

    fn lineFeed(self: *Terminal) void {
        self.pending_wrap = false;
        if (self.row + 1 < self.height) {
            self.row += 1;
            return;
        }
        std.mem.copyForwards(Row, self.rows[0 .. self.height - 1], self.rows[1..self.height]);
        self.rows[self.height - 1] = .{};
        self.scrolled += 1;
    }

    fn put(self: *Terminal, cp: u21) void {
        const w = cellWidth(cp);
        if (w == 0) return; // se superpone al anterior: no mueve nada
        if (self.pending_wrap or self.col + w > self.width) {
            self.rows[self.row].wrapped = true;
            self.lineFeed();
            self.col = 0;
        }
        const cells = &self.rows[self.row].cells;
        cells[self.col] = cp;
        if (w == 2) cells[self.col + 1] = tail;
        self.col += w;
        if (self.col == self.width) {
            self.col -= 1;
            self.pending_wrap = true;
        }
    }

    fn eraseBelow(self: *Terminal) void {
        // Como xterm: con el salto pendiente también se borra la última celda.
        @memset(self.rows[self.row].cells[self.col..], blank);
        self.rows[self.row].wrapped = false;
        for (self.rows[self.row + 1 .. self.height]) |*r| r.* = .{};
    }

    pub fn write(self: *Terminal, bytes: []const u8) !void {
        var i: usize = 0;
        while (i < bytes.len) {
            const c = bytes[i];
            if (c == '\r') {
                self.col = 0;
                self.pending_wrap = false;
                i += 1;
            } else if (c == '\n') {
                self.lineFeed();
                i += 1;
            } else if (c == 0x1b) {
                if (bytes[i + 1] != '[') return error.UnknownSequence;
                const end = std.mem.indexOfNonePos(u8, bytes, i + 2, "0123456789;") orelse return error.CutSequence;
                const params = bytes[i + 2 .. end];
                const n = std.fmt.parseInt(usize, params, 10) catch 1;
                switch (bytes[end]) {
                    'm' => {}, // el color no desplaza el cursor ni anula el salto pendiente
                    'A' => {
                        if (n == 0) return error.ZeroMove; // \x1b[0A sube una fila
                        self.row -|= n;
                        self.pending_wrap = false;
                    },
                    'C' => {
                        if (n == 0) return error.ZeroMove;
                        self.col = @min(self.col + n, self.width - 1);
                        self.pending_wrap = false;
                    },
                    'H' => {
                        self.row = 0;
                        self.col = 0;
                        self.pending_wrap = false;
                    },
                    'J' => if (std.mem.eql(u8, params, "2")) {
                        self.rows = @splat(.{});
                    } else self.eraseBelow(),
                    else => return error.UnknownSequence,
                }
                i = end + 1;
            } else {
                if (c < 0x20) return error.UnexpectedControl;
                const n = try std.unicode.utf8ByteSequenceLength(c);
                self.put(try std.unicode.utf8Decode(bytes[i..][0..n]));
                i += n;
            }
        }
    }

    /// Cambia el ancho redistribuyendo las filas, como hacen VTE, kitty o iTerm.
    pub fn resize(self: *Terminal, width: usize) void {
        const old = self.*;
        self.* = init(width, old.height);
        var cursor: ?struct { usize, usize } = null;
        for (old.rows[0..old.height], 0..) |r, y| {
            for (r.cells[0..old.width], 0..) |cp, x| {
                if (y == old.row and x == old.col) {
                    // Donde cae el carácter que hay bajo el cursor. Si no hay
                    // ninguno, el cursor se queda en la fila, como en kitty.
                    const wraps = cp != blank and (self.pending_wrap or self.col + cellWidth(cp) > width);
                    cursor = if (wraps) .{ self.row + 1, 0 } else .{ self.row, self.col };
                }
                const rest_blank = std.mem.allEqual(u21, r.cells[x..old.width], blank);
                if (cp == tail or (rest_blank and !r.wrapped)) continue;
                if (cp == blank and x + 1 == old.width and old.rows[y + 1].cells[1] == tail) continue;
                self.put(cp);
            }
            // El editor no deja nada debajo de la línea en la que está el cursor.
            if (y >= old.row and !r.wrapped) break;
            if (!r.wrapped) {
                self.lineFeed();
                self.col = 0;
            }
        }
        self.row = cursor.?[0];
        self.col = cursor.?[1];
        self.pending_wrap = false;
    }

    /// Texto de una fila, sin los espacios del final.
    pub fn rowText(self: *const Terminal, buf: []u8, y: usize) []const u8 {
        var n: usize = 0;
        for (self.rows[y].cells[0..self.width]) |cp| {
            if (cp != tail) n += std.unicode.utf8Encode(if (cp == blank) ' ' else cp, buf[n..]) catch unreachable;
        }
        return std.mem.trimRight(u8, buf[0..n], " ");
    }

    pub fn expectRow(self: *const Terminal, y: usize, text: []const u8) !void {
        var buf: [max_width * 4]u8 = undefined;
        try std.testing.expectEqualStrings(text, self.rowText(&buf, y));
    }

    pub fn expectCursor(self: *const Terminal, row: usize, col: usize) !void {
        try std.testing.expectEqual(row, self.row);
        try std.testing.expectEqual(col, self.col);
    }
};
