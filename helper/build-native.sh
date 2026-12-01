#!/usr/bin/env bash
# Compila l'iniettore nativo di NODO per macOS.
# Perché non nut.js: su questa macchina il suo binario precompilato viene
# rifiutato dalla policy di sistema e l'import resta appeso per sempre.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$HERE/native/nodo-input.swift"
OUT="$HERE/nodo-input"

if [ "$(uname -s)" != "Darwin" ]; then
    echo "[NODO-HELPER] build-native.sh serve solo su macOS." >&2
    exit 0
fi

if ! command -v swiftc >/dev/null 2>&1 && ! xcrun --find swiftc >/dev/null 2>&1; then
    echo "[NODO-HELPER] swiftc non trovato: installa i Command Line Tools (xcode-select --install)." >&2
    exit 1
fi

swiftc -O -o "$OUT" "$SRC"
# Firma ad-hoc: senza, macOS può rifiutare il caricamento/esecuzione.
codesign --force --sign - "$OUT" >/dev/null 2>&1 || true

echo "[NODO-HELPER] Binario nativo pronto: $OUT"
"$OUT" screen || true
