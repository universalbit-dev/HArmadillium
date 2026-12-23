#!/usr/bin/env bash
set -euo pipefail

echo "=========================================================="
echo " HArmadillium Dynamic HA Firewall Component               "
echo "=========================================================="

# Usage:
#   ./ha_rules.sh --nodes <NODE_1_IP>,<NODE_2_IP>[,<NODE_3_IP>,<NODE_4_IP>]
# Optional:
#   --ssh-port 22        (1-65535)
#   --no-reset           (keep existing UFW rules instead of resetting)
#   --dry-run            (print planned ufw commands without mutating firewall)

NODES_CSV=""
SSH_PORT="22"
DO_RESET="yes"
DRY_RUN="no"

die() {
  echo "❌ $*" >&2
  exit 1
}

is_valid_ipv4() {
  local ip="$1"
  [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
  local IFS='.'
  read -r -a octets <<< "$ip"
  for o in "${octets[@]}"; do
    (( o >= 0 && o <= 255 )) || return 1
  done
  return 0
}

run_ufw() {
  if [[ "$DRY_RUN" == "yes" ]]; then
    printf '[dry-run] ufw'
    printf ' %q' "$@"
    printf '\n'
  else
    sudo ufw "$@"
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --nodes)    NODES_CSV="${2:-}"; shift 2 ;;
    --ssh-port) SSH_PORT="${2:-22}"; shift 2 ;;
    --no-reset) DO_RESET="no"; shift 1 ;;
    --dry-run)  DRY_RUN="yes"; shift 1 ;;
    -h|--help)
      echo "Usage: $0 --nodes <ip1,ip2[,ip3,ip4]> [--ssh-port 22] [--no-reset] [--dry-run]"
      exit 0
      ;;
    *)
      die "Unknown argument: $1"
      ;;
  esac
done

[[ -n "$NODES_CSV" ]] || die "Missing --nodes. Usage: $0 --nodes <ip1,ip2[,ip3,ip4]> [--ssh-port 22] [--no-reset] [--dry-run]"

if ! [[ "$SSH_PORT" =~ ^[0-9]+$ ]] || (( SSH_PORT < 1 || SSH_PORT > 65535 )); then
  die "Invalid --ssh-port: $SSH_PORT"
fi

IFS=',' read -r -a RAW_NODES <<< "$NODES_CSV"
NODES=()
for ip in "${RAW_NODES[@]}"; do
  ip="${ip//[[:space:]]/}"
  [[ -n "$ip" ]] || continue
  is_valid_ipv4 "$ip" || die "Invalid IPv4 address in --nodes: $ip"
  # Deduplicate while preserving order
  if [[ " ${NODES[*]-} " != *" ${ip} "* ]]; then
    NODES+=("$ip")
  fi
done

(( ${#NODES[@]} > 0 )) || die "No valid node IPs parsed from --nodes"

# Detect local IP, preferring a member of NODES if present
HOST_IPS="$(hostname -I 2>/dev/null || true)"
LOCAL_IP=""
for ip in "${NODES[@]}"; do
  if [[ " $HOST_IPS " == *" $ip "* ]]; then
    LOCAL_IP="$ip"
    break
  fi
done
if [[ -z "$LOCAL_IP" ]]; then
  for ip in $HOST_IPS; do
    if is_valid_ipv4 "$ip" && [[ "$ip" != "127.0.0.1" ]]; then
      LOCAL_IP="$ip"
      break
    fi
  done
fi

echo "ℹ️ Local IP detected: ${LOCAL_IP:-unknown}"
echo "ℹ️ Cluster nodes (${#NODES[@]}): ${NODES[*]}"
[[ "$DRY_RUN" == "yes" ]] && echo "ℹ️ Dry-run mode enabled (no changes will be applied)."

if [[ "$DO_RESET" == "yes" ]]; then
  echo "🧱 Resetting UFW..."
  run_ufw --force reset
  run_ufw default deny incoming
  run_ufw default allow outgoing
fi

# Public management / edge
run_ufw allow "${SSH_PORT}/tcp" comment 'HArmadillium Management SSH'
run_ufw allow 80/tcp   comment 'HArmadillium HTTP Redirect Edge'
run_ufw allow 443/tcp  comment 'HArmadillium Nginx TLS Edge'
run_ufw allow 3001/tcp comment 'HArmadillium Custom Dashboard UI'
run_ufw allow 4433/tcp comment 'HArmadillium Apache2 Secure Backend'

# HA mesh from peer cluster nodes (skip self if matched)
for NODE_IP in "${NODES[@]}"; do
  if [[ -n "$LOCAL_IP" && "$NODE_IP" == "$LOCAL_IP" ]]; then
    echo "ℹ️ Skipping self mesh rules for $NODE_IP"
    continue
  fi
  run_ufw allow from "$NODE_IP" to any port 2224 proto tcp comment "HA Cluster Mesh: PCSD from $NODE_IP"
  run_ufw allow from "$NODE_IP" to any port 3121 proto tcp comment "HA Cluster Mesh: Pacemaker CRM from $NODE_IP"
  run_ufw allow from "$NODE_IP" to any port 5404:5405 proto udp comment "HA Cluster Mesh: Totem Ring from $NODE_IP"
  run_ufw allow from "$NODE_IP" to any port 9929 proto tcp comment "HA Cluster Mesh: Corosync/QNetd from $NODE_IP"
done

# App exposure policy
run_ufw deny  8000/tcp comment 'Block Direct Unencrypted CNCjs Access'
run_ufw allow 8443/tcp comment 'UniversalBit CNCjs Secure Proxy'
run_ufw allow 9443/tcp comment 'GeoLibre secure reverse proxy'

run_ufw --force enable
echo "✅ Done."
if [[ "$DRY_RUN" == "no" ]]; then
  sudo ufw status verbose
fi
