#!/usr/bin/env bash
# Doppio clic da Finder (macOS): apre il Terminale e ferma il server NODO.
cd "$(dirname "$0")" || exit 1
exec ./stop-server.sh "$@"
