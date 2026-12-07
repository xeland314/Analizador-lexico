# Atajos sobre `zig build`, que genera el parser (bison) y el lexer (flex) por sí mismo.
ZIG ?= $(HOME)/mybin/zig-x86_64-linux-0.15.2/zig
EXEC = zig-out/bin/calculadora

.PHONY: all run test fuzz sanitize wasm example install clean

all:
	$(ZIG) build

run:
	$(ZIG) build run

test:
	$(ZIG) build test --summary all

# Fuzzing continuo del parser (tests/fuzz_test.zig); Ctrl-C para parar.
# En ReleaseSafe porque el backend propio de Zig (Debug, x86_64) no
# instrumenta la cobertura y el fuzzer de Zig 0.15 falla sin ella.
fuzz:
	$(ZIG) build test --fuzz -Doptimize=ReleaseSafe

# Parser + módulos C con gcc -fsanitize=address,undefined sobre el ejemplo
# y los casos de tests/sanitize/casos/ (fugas, accesos inválidos, UB).
sanitize:
	ZIG=$(ZIG) tests/sanitize/run.sh

wasm:
	$(ZIG) build -Doptimize=ReleaseSmall -Dtarget=wasm32-wasi

# Ejecuta el ejemplo y regenera la salida esperada
example: all
	$(EXEC) < examples/entrada.txt > examples/salida.txt

install: all
	sudo cp $(EXEC) /usr/local/bin/calculadora
	@echo "Instalado como 'calculadora' en /usr/local/bin"

clean:
	rm -rf zig-out/ .zig-cache/
