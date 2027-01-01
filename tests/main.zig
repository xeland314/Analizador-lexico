//! Punto de entrada de `zig build test`: reúne todos los archivos de tests.
test {
    _ = @import("parser_test.zig");
    _ = @import("language_test.zig");
    _ = @import("list_test.zig");
    _ = @import("complex_test.zig");
    _ = @import("modules_test.zig");
    _ = @import("editor_test.zig");
    _ = @import("fuzz_test.zig");
}
