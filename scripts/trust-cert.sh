#!/usr/bin/env bash
# Rende affidabile la CA di NODO su questo Mac: dopo, il browser non mostra
# più l'avviso del certificato. Si lancia una volta sola.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CA_CERT="$ROOT_DIR/nodo-ca.pem"

case "$(uname -s)" in
    Darwin)
        [ -f "$CA_CERT" ] || {
            echo "Manca $CA_CERT: esegui prima 'npm run cert'."
            exit 1
        }
        echo "Aggiungo \"NODO Local CA\" ai certificati attendibili di sistema."
        echo "MacOS chiede la password del tuo account."
        sudo security add-trusted-cert -d -r trustRoot \
            -k /Library/Keychains/System.keychain "$CA_CERT"
        echo "Fatto. Chiudi e riapri il browser."
        ;;
    *)
        echo "Questo script gestisce macOS."
        echo "Su Linux: copia nodo-ca.pem in /usr/local/share/ca-certificates/ e lancia update-ca-certificates."
        echo "Su Windows: usa scripts\\trust-cert.ps1."
        exit 1
        ;;
esac
