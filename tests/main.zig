//! Punto de entrada de `zig build test`: reúne todos los archivos de tests.
test {
    _ = @import("parser_test.zig");
}
