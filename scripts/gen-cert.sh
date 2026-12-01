#!/usr/bin/env bash
# Genera (o rigenera) il certificato TLS del proxy HTTPS.
# Il certificato è firmato da una CA locale (nodo-ca.pem): installando la CA
# su un altro PC, il suo browser smette di mostrare l'avviso. Gli IP reali
# della macchina finiscono nel SAN, quindi niente indirizzi cablati nel repo.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CERT_FILE="$ROOT_DIR/localhost-cert.pem"
KEY_FILE="$ROOT_DIR/localhost-key.pem"
CA_CERT="$ROOT_DIR/nodo-ca.pem"
CA_KEY="$ROOT_DIR/nodo-ca-key.pem"

collect_ips() {
    local ips=""
    case "$(uname -s)" in
        Darwin)
            ips="$(ifconfig 2>/dev/null | awk '/inet /{print $2}' | grep -v '^127\.' || true)"
            ;;
        *)
            ips="$(ip -4 -o addr show scope global 2>/dev/null | awk '{split($4,a,"/"); print a[1]}' || true)"
            if [ -z "$ips" ]; then
                ips="$(hostname -I 2>/dev/null || true)"
            fi
            ;;
    esac
    printf '%s\n' $ips
}

SAN="DNS:localhost,DNS:*.local,IP:127.0.0.1,IP:::1"
while IFS= read -r ip; do
    [ -z "$ip" ] && continue
    SAN="$SAN,IP:$ip"
done < <(collect_ips | sort -u)

CA_CONF="$(mktemp)"
LEAF_CONF="$(mktemp)"
EXT_CONF="$(mktemp)"
CSR="$(mktemp)"
cleanup() { rm -f "$CA_CONF" "$LEAF_CONF" "$EXT_CONF" "$CSR"; }
trap cleanup EXIT

cat >"$CA_CONF" <<EOF
[req]
distinguished_name = dn
prompt = no
x509_extensions = v3_ca

[dn]
CN = NODO Local CA
O = NODO - rete locale

[v3_ca]
basicConstraints = critical,CA:TRUE
keyUsage = critical,keyCertSign,cRLSign
subjectKeyIdentifier = hash
EOF

cat >"$LEAF_CONF" <<EOF
[req]
distinguished_name = dn
prompt = no

[dn]
CN = localhost
O = NODO - rete locale
EOF

cat >"$EXT_CONF" <<EOF
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature,keyEncipherment
extendedKeyUsage = serverAuth
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid,issuer
subjectAltName = $SAN
EOF

# La CA non viene rigenerata se esiste già: i PC che l'hanno installata
# continuano a fidarsi anche dopo un nuovo `npm run cert` (cambio IP, scadenza).
if [ ! -f "$CA_CERT" ] || [ ! -f "$CA_KEY" ]; then
    echo "[NODO] Creo la CA locale (nodo-ca.pem)..."
    openssl req -x509 -nodes -newkey rsa:2048 -sha256 -days 3650 \
        -config "$CA_CONF" -keyout "$CA_KEY" -out "$CA_CERT" 2>/dev/null
    chmod 600 "$CA_KEY"
    chmod 644 "$CA_CERT"
fi

openssl req -new -nodes -newkey rsa:2048 -sha256 \
    -config "$LEAF_CONF" -keyout "$KEY_FILE" -out "$CSR" 2>/dev/null

openssl x509 -req -in "$CSR" \
    -CA "$CA_CERT" -CAkey "$CA_KEY" -CAcreateserial \
    -days 397 -sha256 -extfile "$EXT_CONF" -out "$CERT_FILE" 2>/dev/null

rm -f "$ROOT_DIR/nodo-ca.srl"

chmod 600 "$KEY_FILE"
chmod 644 "$CERT_FILE"

echo "Certificato del server creato:"
echo "  $CERT_FILE"
echo "  $KEY_FILE"
echo "Firmato dalla CA locale:"
echo "  $CA_CERT"
echo "SAN: $SAN"
echo ""
echo "Sul secondo PC, una volta sola:"
echo "  1. scarica la CA da  http://<IP-del-server>:3000/api/ca"
echo "  2. Windows: scripts\\trust-cert.ps1  (PowerShell come amministratore)"
echo "  3. macOS:   npm run cert:trust"
