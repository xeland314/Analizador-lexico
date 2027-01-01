# Atajos sobre `zig build`, que genera el parser (bison) y el lexer (flex) por sí mismo.
ZIG ?= $(HOME)/mybin/zig-x86_64-linux-0.15.2/zig
EXEC = zig-out/bin/calculadora

.PHONY: all run test test-cli fuzz fuzz-asan sanitize wasm example install uninstall clean

all:
	$(ZIG) build

run:
	$(ZIG) build run

test:
	$(ZIG) build test --summary all

# El ejecutable de verdad: ejemplo, opciones y códigos de salida
test-cli: all
	tests/cli/run.sh $(EXEC)

# Fuzzing continuo del parser (tests/fuzz_test.zig); Ctrl-C para parar.
# En ReleaseSafe porque el backend propio de Zig (Debug, x86_64) no
# instrumenta la cobertura y el fuzzer de Zig 0.15 falla sin ella.
fuzz:
	$(ZIG) build test --fuzz -Doptimize=ReleaseSafe

# Parser + módulos C con gcc -fsanitize=address,undefined sobre el ejemplo
# y los casos de tests/sanitize/casos/ (fugas, accesos inválidos, UB).
sanitize:
	ZIG=$(ZIG) tests/sanitize/run.sh

# Entradas aleatorias guiadas por cobertura con ASan y UBSan (clang).
# SECONDS_MAX=600 para buscar más tiempo.
fuzz-asan:
	ZIG=$(ZIG) tests/sanitize/fuzz.sh

wasm:
	$(ZIG) build -Doptimize=ReleaseSmall -Dtarget=wasm32-wasi

# Ejecuta el ejemplo y regenera la salida esperada
example: all
	$(EXEC) < examples/entrada.txt > examples/salida.txt

# Instalador para Linux (ver packaging/install.sh): binario, man, menú y docs.
# PREFIX=~/.local para instalar sin permisos de administrador.
PREFIX ?= /usr/local
install:
	ZIG=$(ZIG) packaging/install.sh --prefix $(PREFIX)

uninstall:
	packaging/install.sh --prefix $(PREFIX) --uninstall

clean:
	rm -rf zig-out/ .zig-cache/
