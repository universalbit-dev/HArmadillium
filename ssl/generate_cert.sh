#!/usr/bin/env bash
set -euo pipefail

TARGET="${1:-nginx}" # nginx | apache2 | haproxy
CN="${CN:-$(hostname -f 2>/dev/null || hostname)}"
SAN_ENTRIES="${SAN_ENTRIES:-DNS:${CN},DNS:localhost,IP:127.0.0.1}"
DAYS="${DAYS:-365}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CNF="${SCRIPT_DIR}/distinguished.cnf"

export DYNAMIC_CN="$CN"
export SAN_ENTRIES

case "$TARGET" in
  nginx)
    OUT_DIR="/etc/nginx/ssl"
    KEY_OUT="${OUT_DIR}/host.key"
    CRT_OUT="${OUT_DIR}/host.cert"
    ;;
  apache2)
    OUT_DIR="/etc/apache2/ssl"
    KEY_OUT="${OUT_DIR}/host.key"
    CRT_OUT="${OUT_DIR}/host.cert"
    ;;
  haproxy)
    OUT_DIR="/etc/haproxy/certs"
    KEY_OUT="/tmp/haproxy-host.key.$$"
    CRT_OUT="/tmp/haproxy-host.cert.$$"
    PEM_OUT="${OUT_DIR}/host.pem"
    ;;
  *)
    echo "Usage: $0 {nginx|apache2|haproxy}" >&2
    exit 1
    ;;
esac

sudo mkdir -p "$OUT_DIR"
tmp_key="$(mktemp)"
tmp_crt="$(mktemp)"
trap 'rm -f "$tmp_key" "$tmp_crt" "${KEY_OUT:-}" "${CRT_OUT:-}"' EXIT

SAN_ENTRIES="$SAN_ENTRIES" DYNAMIC_CN="$CN" \
  openssl req -x509 -newkey rsa:2048 -nodes \
    -config "$CNF" -extensions v3_req \
    -keyout "$tmp_key" -out "$tmp_crt" -days "$DAYS"

if [[ "$TARGET" == "haproxy" ]]; then
  cat "$tmp_crt" "$tmp_key" | sudo tee "$PEM_OUT" >/dev/null
  sudo chown root:haproxy "$PEM_OUT"
  sudo chmod 0640 "$PEM_OUT"
  echo "Generated $PEM_OUT (CN=$CN, SAN=$SAN_ENTRIES)"
else
  sudo mv "$tmp_key" "$KEY_OUT"
  sudo mv "$tmp_crt" "$CRT_OUT"
  sudo chown root:root "$KEY_OUT" "$CRT_OUT"
  sudo chmod 0600 "$KEY_OUT"
  sudo chmod 0644 "$CRT_OUT"
  echo "Generated $CRT_OUT and $KEY_OUT (CN=$CN, SAN=$SAN_ENTRIES)"
fi
