#!/usr/bin/env bash
set -euo pipefail

# ===============================================================
# Script Name: generate_and_deploy_pcs.sh
# Description: Configures pcs/pcsd, authenticates cluster nodes,
#              and sets up baseline Pacemaker resources and
#              constraints with validation and --dry-run support.
# ===============================================================

COROSYNC_CONF="${COROSYNC_CONF:-/etc/corosync/corosync.conf}"
NODES_INPUT=""
FLOATING_IP="${FLOATING_IP:-}"
CIDR_NETMASK="${CIDR_NETMASK:-32}"
NO_QUORUM_POLICY="${NO_QUORUM_POLICY:-stop}"
ENABLE_STONITH=0
DRY_RUN=0

REQUIRED_HOSTS=()
REQUIRED_IPS=()

usage() {
  cat <<'EOF'
Usage: ./generate_and_deploy_pcs.sh [options]

Options:
  --nodes <name:ip,...>     Comma-separated cluster nodes (e.g. <node1>:<ip1>,<node2>:<ip2>)
  --vip <ip>                Floating virtual IP address
  --cidr <prefix>           CIDR netmask for the VIP (default: 32)
  --no-quorum-policy <pol>  Pacemaker no-quorum-policy (default: stop)
  --enable-stonith          Keep STONITH enabled instead of setting stonith-enabled=false
  --corosync-conf <path>    Path to corosync.conf (default: /etc/corosync/corosync.conf)
  --dry-run                 Validate inputs and print commands without changing the cluster
  -h, --help                Show this help
EOF
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --nodes)            NODES_INPUT="$2"; shift 2 ;;
      --vip)              FLOATING_IP="$2"; shift 2 ;;
      --cidr)             CIDR_NETMASK="$2"; shift 2 ;;
      --no-quorum-policy) NO_QUORUM_POLICY="$2"; shift 2 ;;
      --enable-stonith)   ENABLE_STONITH=1; shift ;;
      --corosync-conf)    COROSYNC_CONF="$2"; shift 2 ;;
      --dry-run)          DRY_RUN=1; shift ;;
      -h|--help)          usage; exit 0 ;;
      *)                  echo "Error: Unknown option '$1'"; usage; exit 1 ;;
    esac
  done
}

run_cmd() {
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "[dry-run] $*"
  else
    "$@"
  fi
}

prompt_input() {
  local prompt_msg="$1"
  local default_val="${2:-}"
  local value=""
  if [[ -n "$default_val" ]]; then
    read -r -p "${prompt_msg} [${default_val}]: " value
    echo "${value:-$default_val}"
  else
    read -r -p "${prompt_msg}: " value
    echo "$value"
  fi
}

check_and_install_package() {
  local pkg="$1"
  if dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q "install ok installed"; then
    echo "$pkg is already installed."
  else
    echo "$pkg is not installed. Installing..."
    run_cmd sudo apt-get update
    run_cmd sudo apt-get install -y "$pkg"
  fi
}

validate_ip() {
  local ip="$1"
  [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
  local IFS='.' octet
  for octet in $ip; do
    (( octet >= 0 && octet <= 255 )) || return 1
  done
}

parse_and_validate_nodes() {
  if [[ -z "$NODES_INPUT" ]]; then
    NODES_INPUT="$(prompt_input "Enter cluster nodes as name:ip (comma-separated, e.g., <node1>:<ip1>,<node2>:<ip2>)")"
  fi

  local IFS=',' raw_nodes=() entry host ip
  read -r -a raw_nodes <<< "$NODES_INPUT"
  REQUIRED_HOSTS=()
  REQUIRED_IPS=()

  [[ ${#raw_nodes[@]} -gt 0 ]] || { echo "Error: At least one node is required."; exit 1; }

  for entry in "${raw_nodes[@]}"; do
    entry="${entry//[[:space:]]/}"
    [[ "$entry" == *:* ]] || { echo "Error: Invalid node '$entry' (expected name:ip)."; exit 1; }
    host="${entry%%:*}"
    ip="${entry#*:}"
    [[ -n "$host" ]] || { echo "Error: Empty hostname in '$entry'."; exit 1; }
    validate_ip "$ip" || { echo "Error: Invalid IP address '$ip'."; exit 1; }
    REQUIRED_HOSTS+=("$host")
    REQUIRED_IPS+=("$ip")
  done
}

validate_corosync_conf() {
  echo "Validating ${COROSYNC_CONF}..."
  if [[ ! -f "$COROSYNC_CONF" ]]; then
    echo "Error: corosync.conf not found at ${COROSYNC_CONF}."
    exit 1
  fi

  local i
  for i in "${!REQUIRED_HOSTS[@]}"; do
    if ! grep -Eq "(^|[[:space:]])${REQUIRED_HOSTS[$i]}([[:space:]]|$)" "$COROSYNC_CONF" || \
       ! grep -Eq "(^|[[:space:]])${REQUIRED_IPS[$i]}([[:space:]]|$)" "$COROSYNC_CONF"; then
      echo "Error: Missing exact entry for ${REQUIRED_HOSTS[$i]} (${REQUIRED_IPS[$i]}) in ${COROSYNC_CONF}."
      exit 1
    fi
  done
  echo "corosync.conf contains all specified nodes."
}

main() {
  parse_args "$@"
  parse_and_validate_nodes

  if [[ -z "$FLOATING_IP" ]]; then
    FLOATING_IP="$(prompt_input "Enter the floating VIP (e.g., <virtual-ip>)")"
  fi
  validate_ip "$FLOATING_IP" || { echo "Error: Invalid floating VIP '$FLOATING_IP'."; exit 1; }

  if [[ ! "$CIDR_NETMASK" =~ ^[0-9]+$ ]] || (( CIDR_NETMASK < 1 || CIDR_NETMASK > 32 )); then
    echo "Error: Invalid CIDR netmask '$CIDR_NETMASK' (expected 1-32)."
    exit 1
  fi

  check_and_install_package "pcs"
  check_and_install_package "pcsd"
  check_and_install_package "resource-agents-extra"

  run_cmd sudo systemctl enable --now pcsd
  validate_corosync_conf

  echo "Setting hacluster password and authenticating nodes..."
  run_cmd sudo passwd hacluster
  run_cmd sudo pcs client local-auth
  run_cmd sudo pcs host auth "${REQUIRED_HOSTS[@]}"

  if [[ "$ENABLE_STONITH" -eq 0 ]]; then
    echo "Lab mode: disabling STONITH..."
    run_cmd sudo pcs property set stonith-enabled=false
  else
    echo "Keeping STONITH enabled."
  fi
  run_cmd sudo pcs property set "no-quorum-policy=${NO_QUORUM_POLICY}"

  echo "Creating Virtual IP and WebServer resources..."
  run_cmd sudo pcs resource create virtual_ip ocf:heartbeat:IPaddr2 \
    "ip=${FLOATING_IP}" "cidr_netmask=${CIDR_NETMASK}" op monitor interval=30s
  run_cmd sudo pcs resource create webserver ocf:heartbeat:nginx \
    configfile=/etc/nginx/nginx.conf op monitor timeout="5s" interval="5s"

  echo "Adding colocation and ordering constraints (VIP first, then webserver)..."
  run_cmd sudo pcs constraint colocation add webserver with virtual_ip INFINITY
  run_cmd sudo pcs constraint order virtual_ip then webserver

  echo "Starting and enabling cluster on all nodes..."
  run_cmd sudo pcs cluster start --all
  run_cmd sudo pcs cluster enable --all

  echo "Done. Verify with: sudo pcs status"
}

main "$@"

