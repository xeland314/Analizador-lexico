#!/bin/sh
# Instalador de la calculadora para Linux.
#
#   packaging/install.sh                  compila e instala en /usr/local
#   packaging/install.sh --user           instala en ~/.local (sin sudo)
#   packaging/install.sh --prefix DIR     instala en DIR
#   packaging/install.sh --binary RUTA    instala un binario ya compilado
#                                         (en un release, el que trae al lado)
#   packaging/install.sh --uninstall      desinstala (con el mismo prefijo)
#
# Instala el ejecutable, la página de manual, una entrada de menú (se abre
# en una terminal) y la documentación. Si el destino necesita permisos de
# administrador, pide la contraseña con una ventana gráfica (askpass de
# LXQt u otro disponible) y, sin entorno gráfico, en la terminal.
set -eu

NAME=calculadora
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
PREFIX=/usr/local
BINARY=
BUILD=
ACTION=install

usage() { sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-0}"; }
say()   { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
fail()  { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case $1 in
        --user)      PREFIX=$HOME/.local ;;
        --prefix)    [ $# -ge 2 ] || usage 1; PREFIX=$2; shift ;;
        --prefix=*)  PREFIX=${1#*=} ;;
        --binary)    [ $# -ge 2 ] || usage 1; BINARY=$2; shift ;;
        --uninstall) ACTION=uninstall ;;
        -h|--help)   usage ;;
        *)           printf 'Opción desconocida: %s\n\n' "$1" >&2; usage 1 ;;
    esac
    shift
done

BINDIR=$PREFIX/bin
MANDIR=$PREFIX/share/man/man1
APPDIR=$PREFIX/share/applications
DOCDIR=$PREFIX/share/doc/$NAME
MANIFEST=$DOCDIR/manifest.txt

# --- Ejecutar como administrador solo si hace falta ---------------------------

# ¿Se puede escribir en $1 (o en el primer directorio existente por encima)?
writable() {
    d=$1
    while [ ! -e "$d" ]; do d=$(dirname -- "$d"); done
    [ -w "$d" ]
}

as_root() {
    if [ "$(id -u)" -eq 0 ]; then
        "$@"
        return
    fi
    if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
        for askpass in "${SUDO_ASKPASS:-}" lxqt-openssh-askpass ssh-askpass ksshaskpass; do
            [ -n "$askpass" ] || continue
            if path=$(command -v "$askpass" 2>/dev/null); then
                SUDO_ASKPASS=$path sudo -A -p "Contraseña para instalar $NAME: " -- "$@"
                return
            fi
        done
        if command -v pkexec >/dev/null 2>&1; then
            pkexec "$@"
            return
        fi
    fi
    command -v sudo >/dev/null 2>&1 || fail "se necesitan permisos de administrador y no hay sudo; prueba con --user"
    sudo -- "$@"
}

# --- Desinstalar ----------------------------------------------------------------

if [ "$ACTION" = uninstall ]; then
    [ -f "$MANIFEST" ] || fail "no hay una instalación en $PREFIX (falta $MANIFEST)"
    say "Desinstalando de $PREFIX"
    # El manifiesto lista los archivos instalados; se borran junto con él.
    set -- "$MANIFEST"
    while IFS= read -r f; do
        case $f in "$PREFIX"/*) set -- "$@" "$f" ;; esac
    done < "$MANIFEST"
    if writable "$DOCDIR"; then run=; else run=as_root; fi
    $run rm -f -- "$@"
    $run rmdir -- "$DOCDIR" 2>/dev/null || true
    command -v update-desktop-database >/dev/null 2>&1 && \
        { $run update-desktop-database -q "$APPDIR" 2>/dev/null || true; }
    say "Listo."
    exit 0
fi

# --- Compilar -------------------------------------------------------------------

# Descomprimido de un release no hay código fuente, sino el binario ya compilado.
if [ -z "$BINARY" ] && [ ! -f "$ROOT/build.zig" ] && [ -x "$ROOT/$NAME" ]; then
    BINARY=$ROOT/$NAME
fi
if [ -z "$BINARY" ]; then
    ZIG=${ZIG:-}
    if [ -z "$ZIG" ]; then
        if command -v zig >/dev/null 2>&1; then ZIG=zig
        elif [ -x "$HOME/mybin/zig-x86_64-linux-0.15.2/zig" ]; then ZIG=$HOME/mybin/zig-x86_64-linux-0.15.2/zig
        else fail "no se encontró zig 0.15 (define ZIG=/ruta/a/zig o usa --binary)"
        fi
    fi
    for tool in bison flex; do
        command -v "$tool" >/dev/null 2>&1 || fail "falta $tool (p. ej.: sudo apt install bison flex)"
    done
    say "Compilando (ReleaseSafe) con $ZIG"
    BUILD=$(mktemp -d)
    trap 'rm -rf "$BUILD"' EXIT INT TERM
    (cd "$ROOT" && "$ZIG" build -Doptimize=ReleaseSafe --prefix "$BUILD")
    BINARY=$BUILD/bin/$NAME
fi
[ -x "$BINARY" ] || fail "no existe el ejecutable $BINARY"
echo 2+2 | "$BINARY" >/dev/null 2>&1 || fail "el ejecutable $BINARY no funciona en este sistema"

# --- Preparar los archivos y copiarlos de una vez ---------------------------------

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE" ${BUILD:+"$BUILD"}' EXIT INT TERM

install -Dm755 "$BINARY"                          "$STAGE/bin/$NAME"
# Los binarios anteriores a la v3.5 no tienen --version: ignoran los argumentos.
VERSION=$("$BINARY" --version </dev/null | sed -n "s/^$NAME \([0-9][0-9A-Za-z.+-]*\)\$/\1/p")
install -d "$STAGE/share/man/man1"
sed "1s/ @VERSION@/${VERSION:+ $VERSION}/" "$ROOT/packaging/$NAME.1" > "$STAGE/share/man/man1/$NAME.1"
chmod 644 "$STAGE/share/man/man1/$NAME.1"
gzip -9n "$STAGE/share/man/man1/$NAME.1"
install -Dm644 "$ROOT/packaging/$NAME.desktop"    "$STAGE/share/applications/$NAME.desktop"
install -Dm644 "$ROOT/README.md"                  "$STAGE/share/doc/$NAME/README.md"
install -Dm644 "$ROOT/LICENSE"                    "$STAGE/share/doc/$NAME/LICENSE"
install -Dm644 "$ROOT/examples/entrada.txt"       "$STAGE/share/doc/$NAME/ejemplos/entrada.txt"
(cd "$STAGE" && find . -type f | sed "s|^\.|$PREFIX|" | sort) > "$STAGE/share/doc/$NAME/manifest.txt"

say "Instalando en $PREFIX"
if writable "$PREFIX"; then
    mkdir -p "$PREFIX" && cp -R --remove-destination "$STAGE/." "$PREFIX/"
else
    as_root sh -c 'mkdir -p "$1" && cp -R --remove-destination "$2/." "$1/" && chmod -R u+rwX,go+rX "$1/bin/calculadora" "$1/share/doc/calculadora"' \
        sh "$PREFIX" "$STAGE"
fi

command -v update-desktop-database >/dev/null 2>&1 && \
    { update-desktop-database -q "$APPDIR" 2>/dev/null || true; }

say "Instalado:"
sed 's/^/    /' "$STAGE/share/doc/$NAME/manifest.txt"
case ":$PATH:" in
    *":$BINDIR:"*) say "Ejecuta '$NAME' (o 'man $NAME')." ;;
    *)             say "Añade $BINDIR a tu PATH para ejecutar '$NAME'." ;;
esac
