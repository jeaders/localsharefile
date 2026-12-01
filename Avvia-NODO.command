#!/usr/bin/env bash
# Doppio clic da Finder (macOS): apre il Terminale ed esegue lo stesso avvio di `npm run server`.
cd "$(dirname "$0")" || exit 1
exec ./start-server.sh
