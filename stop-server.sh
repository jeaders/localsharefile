#!/usr/bin/env bash
set -uo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PID_FILE="$PROJECT_DIR/.server.pid"
PGID_FILE="$PROJECT_DIR/.server.pid.pgid"
HELPER_PID_FILE="$PROJECT_DIR/.helper.pid"

source "$PROJECT_DIR/nodo-env.sh"
nodo_load_env_file "$PROJECT_DIR/.env"
HTTP_PORT="${NODO_HTTP_PORT:-3000}"
HTTPS_PORT="${NODO_HTTPS_PORT:-3443}"
APP_PORT="${NODO_APP_PORT:-3100}"
FORCE=0
[ "${1:-}" = "--force" ] && FORCE=1

# Vivo vuol dire che Next risponde sulla porta interna: le porte pubbliche
# risponderebbero 301 anche solo per un processo rimasto appeso.
server_alive() {
    curl -s --max-time 1 "http://127.0.0.1:$APP_PORT/api/health" >/dev/null 2>&1
}

INTERACTIVE=0
if [ -t 0 ] && [ -t 1 ]; then
    INTERACTIVE=1
fi

if [ "$INTERACTIVE" = "1" ]; then
    trap 'echo ""; echo "Premi Invio per chiudere..."; read -r _ || true' EXIT
fi

stop_pid() {
    local pid="$1" pgid="$2" i own_pgid
    own_pgid=$(ps -o pgid= -p $$ 2>/dev/null | tr -d ' ')
    # Il gruppo si termina solo se è davvero del server: su macOS il processo
    # eredita il gruppo della shell e ucciderlo chiuderebbe anche il terminale.
    if [ -n "$pgid" ] && [ "$pgid" != "$own_pgid" ]; then
        kill -- -"$pgid" 2>/dev/null || kill "$pid" 2>/dev/null || true
    else
        pkill -P "$pid" 2>/dev/null || true
        kill "$pid" 2>/dev/null || true
    fi

    for i in $(seq 1 10); do
        kill -0 "$pid" 2>/dev/null || return 0
        sleep 0.5
    done

    echo "Forzatura dell'arresto..."
    if [ -n "$pgid" ] && [ "$pgid" != "$own_pgid" ]; then
        kill -9 -- -"$pgid" 2>/dev/null || kill -9 "$pid" 2>/dev/null || true
    else
        pkill -9 -P "$pid" 2>/dev/null || true
        kill -9 "$pid" 2>/dev/null || true
    fi
}

if [ -f "$PID_FILE" ]; then
    PID=$(cat "$PID_FILE" 2>/dev/null || echo "")
    PGID=""
    [ -f "$PGID_FILE" ] && PGID=$(cat "$PGID_FILE" 2>/dev/null || echo "")

    if [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null; then
        echo "Arresto del server (PID: $PID)..."
        stop_pid "$PID" "$PGID"
        echo "Server arrestato."
    else
        echo "Nessun server in esecuzione (file PID obsoleto)."
    fi
    rm -f "$PID_FILE" "$PGID_FILE"
else
    echo "Nessun file PID trovato."
fi

# Arresta anche l'helper nativo avviato insieme al server.
if [ -f "$HELPER_PID_FILE" ]; then
    HPID=$(cat "$HELPER_PID_FILE" 2>/dev/null || echo "")
    if [ -n "$HPID" ] && kill -0 "$HPID" 2>/dev/null; then
        pkill -P "$HPID" 2>/dev/null || true
        kill "$HPID" 2>/dev/null || true
        echo "Helper input nativo arrestato."
    fi
    rm -f "$HELPER_PID_FILE"
fi

sleep 0.5

if server_alive; then
    if [ "$FORCE" = "1" ] && command -v lsof >/dev/null 2>&1; then
        # Solo le porte di NODO, e solo su richiesta esplicita (--force).
        PIDS=$(lsof -ti "tcp:$HTTP_PORT" "tcp:$HTTPS_PORT" "tcp:$APP_PORT" 2>/dev/null || true)
        if [ -n "$PIDS" ]; then
            echo "Arresto dei processi rimasti sulle porte $HTTP_PORT/$HTTPS_PORT: $PIDS"
            # shellcheck disable=SC2086
            kill $PIDS 2>/dev/null || true
            sleep 0.5
        fi
    else
        echo "ATTENZIONE: il server risponde ancora sulla porta interna $APP_PORT."
        echo "Se sei sicuro che sia NODO, rilancia con: npm run server:stop -- --force"
        exit 1
    fi
fi

if server_alive; then
    echo "ATTENZIONE: la porta $APP_PORT è ancora occupata."
    exit 1
fi

echo "Tutto fermo."
exit 0
