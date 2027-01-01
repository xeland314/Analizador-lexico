const std = @import("std");

/// Último release más lo que haya después. Los releases la fijan desde la etiqueta con -Dversion.
const dev_version = "3.6.1+dev";

/// Fuentes C escritas a mano (rutas relativas a src/).
const c_sources = [_][]const u8{
    "core/value.c",
    "core/functions.c",
    "core/control.c",
    "core/text.c",
    "math/calculus/calculus.c",
    "math/lists/lists.c",
    "math/complex/complex.c",
    "math/operators/operators.c",
    "math/builtins/math_builtins.c",
    "math/base_conversion/base_conv.c",
    "math/romans/romans.c",
    "ui/colors.c",
    "ui/report.c",
    "ui/format.c",
    "ui/help.c",
};

const c_flags = [_][]const u8{ "-std=c99", "-Wall", "-Wno-unused-function" };

/// Archivos producidos por bison y flex.
const Generated = struct {
    parser: std.Build.LazyPath,
    header: std.Build.LazyPath,
    lexer: std.Build.LazyPath,
};

fn generate(b: *std.Build) Generated {
    const bison = b.addSystemCommand(&.{ "bison", "-Wall", "-Werror" });
    const header = bison.addPrefixedOutputFileArg("--defines=", "grammar.tab.h");
    const parser = bison.addPrefixedOutputFileArg("--output=", "grammar.tab.c");
    bison.addFileArg(b.path("src/language/grammar.y"));

    const flex = b.addSystemCommand(&.{"flex"});
    const lexer = flex.addPrefixedOutputFileArg("--outfile=", "lexer.c");
    flex.addFileArg(b.path("src/language/lexer.l"));

    return .{ .parser = parser, .header = header, .lexer = lexer };
}

/// Añade al artefacto todo el código de la calculadora salvo main.c.
fn addCalculator(b: *std.Build, step: *std.Build.Step.Compile, gen: Generated, symbols: *std.Build.Step.Compile) void {
    step.addIncludePath(b.path("src"));
    step.addIncludePath(gen.header.dirname());
    step.addCSourceFile(.{ .file = gen.parser, .flags = &c_flags });
    // El código generado por flex no es nuestro: sin advertencias, salvo las
    // funciones sin declarar. Con -std=c99, strdup y fileno solo se declaran si
    // se pide POSIX; sin declarar, strdup "devuelve int" y trunca el puntero.
    step.addCSourceFile(.{ .file = gen.lexer, .flags = &.{
        "-std=c99",
        "-D_POSIX_C_SOURCE=200809L",
        "-Wno-everything",
        "-Werror=implicit-function-declaration",
    } });
    step.addCSourceFiles(.{ .root = b.path("src"), .files = &c_sources, .flags = &c_flags });
    step.addObject(symbols);
    step.linkLibC();
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = .{ .cpu_model = .native } });
    const optimize = b.standardOptimizeOption(.{});
    const version = b.option([]const u8, "version", "Versión que muestra --version") orelse dev_version;
    const is_wasm = target.result.cpu.arch == .wasm32;

    const gen = generate(b);

    const symbols = b.addObject(.{
        .name = "symbols",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/core/symbols.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    symbols.linkLibC();

    // Editor de línea (Zig): lo usa el lexer como fuente de entrada.
    const editor_mod = b.createModule(.{
        .root_source_file = b.path("src/ui/line_editor.zig"),
        .target = target,
        .optimize = optimize,
    });
    const editor = b.addObject(.{ .name = "line_editor", .root_module = editor_mod });
    editor.linkLibC();

    // Ejecutable
    const exe = b.addExecutable(.{
        .name = "calculadora",
        .root_module = b.createModule(.{ .target = target, .optimize = optimize }),
        .win32_manifest = b.path("packaging/calculadora.manifest"), // solo en Windows
    });
    addCalculator(b, exe, gen, symbols);
    exe.addObject(editor);
    exe.addCSourceFile(.{ .file = b.path("src/main.c"), .flags = &c_flags });
    exe.root_module.addCMacro("CALC_VERSION", b.fmt("\"{s}\"", .{version}));
    if (is_wasm) {
        exe.rdynamic = true;
        exe.entry = .disabled;
    }
    b.installArtifact(exe);

    const run = b.addRunArtifact(exe);
    if (b.args) |args| run.addArgs(args);
    b.step("run", "Ejecuta la calculadora").dependOn(&run.step);

    // Tests
    const tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("tests/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    addCalculator(b, tests, gen, symbols);
    // Los tests importan el editor como módulo: así prueban Editor/History y
    // a la vez aportan line_editor_read, que necesita el lexer.
    tests.root_module.addImport("line_editor", editor_mod);
    const run_tests = b.addRunArtifact(tests);
    // El límite real (10^7) tarda cerca de un minuto en Debug.
    run_tests.setEnvironmentVariable("CALC_MAX_CALLS", "200000");
    b.step("test", "Ejecuta los tests").dependOn(&run_tests.step);
}
