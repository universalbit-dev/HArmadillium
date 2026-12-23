#!/usr/bin/env bash
set -euo pipefail

# ===============================================================
# Script Name: generate_and_deploy_corosync.sh
# Description: Renders corosync-template.conf dynamically and deploys
#              authkey + corosync.conf across an HA cluster.
# ===============================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE_FILE="${SCRIPT_DIR}/corosync-template.conf"
OUTPUT_CONF="/tmp/harmadillium-corosync.conf"
LOG_FILE="/tmp/corosync_setup.log"

CLUSTER_NAME="${CLUSTER_NAME:-HArmadillium}"
TRANSPORT="${TRANSPORT:-udpu}"
BINDNETADDR="${BINDNETADDR:-}"
MCASTPORT="${MCASTPORT:-5405}"
LOGFILE="${LOGFILE:-/var/log/corosync/corosync.log}"
SSH_USER="${SSH_USER:-}"
PRIMARY_HOST="${PRIMARY_HOST:-}"
DRY_RUN=0
SKIP_KEYGEN=0
NODES_INPUT=""

NODE_NAMES=()
NODE_IPS=()

log_message() {
    local msg="$1"
    printf '%s - %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$msg" | tee -a "$LOG_FILE"
}

die() {
    log_message "Error: $*"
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

is_valid_port() {
    local port="$1"
    [[ "$port" =~ ^[0-9]+$ ]] && (( port >= 1 && port <= 65535 ))
}

usage() {
    cat <<'EOF'
Usage: ./generate_and_deploy_corosync.sh [options]

Options:
  --nodes <name:ip,...>   Comma-separated cluster nodes (e.g. <NODE_1>:<NODE_1_IP>,<NODE_2>:<NODE_2_IP>)
  --bindnetaddr <ip>      Corosync interface bindnetaddr (e.g. <SUBNET_BASE_IP>)
  --cluster-name <name>   Cluster name (default: HArmadillium)
  --transport <proto>     Corosync transport (default: udpu)
  --mcastport <port>      Multicast/UDP port (default: 5405, range: 1-65535)
  --ssh-user <user>       SSH username for remote peers
  --primary <host|ip>     Local primary node hostname or IP (skipped in peer sync)
  --skip-keygen           Reuse existing /etc/corosync/authkey on primary
  --dry-run               Render config and print actions without copying or restarting
  -h, --help              Show this help
EOF
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --nodes)         NODES_INPUT="${2:-}"; shift 2 ;;
            --bindnetaddr)   BINDNETADDR="${2:-}"; shift 2 ;;
            --cluster-name)  CLUSTER_NAME="${2:-}"; shift 2 ;;
            --transport)     TRANSPORT="${2:-}"; shift 2 ;;
            --mcastport)     MCASTPORT="${2:-}"; shift 2 ;;
            --ssh-user)      SSH_USER="${2:-}"; shift 2 ;;
            --primary)       PRIMARY_HOST="${2:-}"; shift 2 ;;
            --skip-keygen)   SKIP_KEYGEN=1; shift ;;
            --dry-run)       DRY_RUN=1; shift ;;
            -h|--help)       usage; exit 0 ;;
            *)               usage; die "Unknown option '$1'" ;;
        esac
    done
}

check_prerequisites() {
    log_message "Checking prerequisites..."
    [[ -f "$TEMPLATE_FILE" ]] || die "Template not found at $TEMPLATE_FILE"

    if [[ "$DRY_RUN" -eq 0 ]]; then
        for cmd in awk ssh scp sudo; do
            command -v "$cmd" >/dev/null 2>&1 || die "'$cmd' not found."
        done
        if [[ "$SKIP_KEYGEN" -eq 0 && ! -f /etc/corosync/authkey ]]; then
            command -v corosync-keygen >/dev/null 2>&1 || die "'corosync-keygen' not found."
        fi
    else
        command -v awk >/dev/null 2>&1 || die "'awk' not found."
    fi
}

prompt_if_missing() {
    local attempts=0 max_attempts=3

    if [[ -z "$BINDNETADDR" ]]; then
        while (( attempts < max_attempts )); do
            read -r -p "Enter bindnetaddr (e.g., <SUBNET_BASE_IP>): " BINDNETADDR
            [[ -n "$BINDNETADDR" ]] && break
            ((attempts++))
        done
        [[ -n "$BINDNETADDR" ]] || die "bindnetaddr is required."
    fi

    if [[ -z "$NODES_INPUT" ]]; then
        attempts=0
        while (( attempts < max_attempts )); do
            read -r -p "Enter cluster nodes as name:ip (comma-separated): " NODES_INPUT
            [[ -n "$NODES_INPUT" ]] && break
            ((attempts++))
        done
        [[ -n "$NODES_INPUT" ]] || die "at least one node is required."
    fi

    if [[ -z "$SSH_USER" && "$DRY_RUN" -eq 0 ]]; then
        read -r -p "Enter SSH username: " SSH_USER
        [[ -n "$SSH_USER" ]] || die "SSH username is required."
    fi
}

validate_network_params() {
    is_valid_ipv4 "$BINDNETADDR" || die "Invalid --bindnetaddr IPv4 address: '$BINDNETADDR'"
    is_valid_port "$MCASTPORT" || die "Invalid --mcastport (expected 1-65535): '$MCASTPORT'"
}

parse_nodes() {
    local IFS=',' raw_nodes=() entry name ip
    read -r -a raw_nodes <<< "$NODES_INPUT"
    NODE_NAMES=()
    NODE_IPS=()

    for entry in "${raw_nodes[@]}"; do
        entry="${entry//[[:space:]]/}"
        [[ -n "$entry" ]] || continue
        [[ "$entry" == *:* ]] || die "Invalid node '$entry' (expected name:ip)."
        name="${entry%%:*}"
        ip="${entry#*:}"
        [[ -n "$name" && -n "$ip" ]] || die "Invalid node '$entry'."
        is_valid_ipv4 "$ip" || die "Invalid IPv4 address for node '$name': '$ip'"

        # Evita nomi o IP duplicati
        if [[ " ${NODE_NAMES[*]-} " == *" ${name} "* ]]; then
            die "Duplicate node name detected: '$name'"
        fi
        if [[ " ${NODE_IPS[*]-} " == *" ${ip} "* ]]; then
            die "Duplicate node IP detected: '$ip'"
        fi

        NODE_NAMES+=("$name")
        NODE_IPS+=("$ip")
    done

    (( ${#NODE_NAMES[@]} > 0 )) || die "No valid nodes parsed from --nodes."

    if [[ -z "$PRIMARY_HOST" ]]; then
        PRIMARY_HOST="$(hostname -s 2>/dev/null || hostname)"
    fi
}

render_corosync_conf() {
    log_message "Rendering $OUTPUT_CONF from $TEMPLATE_FILE..."

    local nodelist_file i nodeid
    nodelist_file="$(mktemp)"
    trap 'rm -f "$nodelist_file"' RETURN

    for i in "${!NODE_NAMES[@]}"; do
        nodeid=$((i + 1))
        cat >> "$nodelist_file" <<EOF
    node {
        ring0_addr: ${NODE_IPS[$i]}
        name: ${NODE_NAMES[$i]}
        nodeid: ${nodeid}
    }
EOF
    done

    awk \
        -v cluster_name="$CLUSTER_NAME" \
        -v transport="$TRANSPORT" \
        -v bindnetaddr="$BINDNETADDR" \
        -v mcastport="$MCASTPORT" \
        -v logfile="$LOGFILE" \
        -v nodelist_file="$nodelist_file" \
        '{
            gsub(/\{\{CLUSTER_NAME\}\}/, cluster_name)
            gsub(/\{\{TRANSPORT\}\}/, transport)
            gsub(/\{\{BINDNETADDR\}\}/, bindnetaddr)
            gsub(/\{\{MCASTPORT\}\}/, mcastport)
            gsub(/\{\{LOGFILE\}\}/, logfile)
            if ($0 ~ /\{\{NODELIST\}\}/) {
                while ((getline line < nodelist_file) > 0) {
                    print line
                }
                close(nodelist_file)
            } else {
                print
            }
        }' "$TEMPLATE_FILE" > "$OUTPUT_CONF"

    if grep -q '{{' "$OUTPUT_CONF"; then
        die "Unreplaced template placeholders found in $OUTPUT_CONF"
    fi
}

ensure_authkey() {
    if [[ "$SKIP_KEYGEN" -eq 1 ]]; then
        [[ -f /etc/corosync/authkey ]] || die "/etc/corosync/authkey missing."
        return 0
    fi

    if [[ "$DRY_RUN" -eq 1 ]]; then
        log_message "[dry-run] Would generate /etc/corosync/authkey via sudo corosync-keygen (if missing)"
        return 0
    fi

    if [[ ! -f /etc/corosync/authkey ]]; then
        log_message "Generating /etc/corosync/authkey..."
        sudo corosync-keygen
    else
        log_message "/etc/corosync/authkey already exists; reusing."
    fi
}

is_local_primary() {
    local name="$1" ip="$2" local_short local_fqdn
    local_short="$(hostname -s 2>/dev/null || true)"
    local_fqdn="$(hostname -f 2>/dev/null || true)"
    [[ "$name" == "$PRIMARY_HOST" || "$ip" == "$PRIMARY_HOST" || "$name" == "$local_short" || "$name" == "$local_fqdn" ]]
}

deploy_to_cluster() {
    local i name ip target

    if [[ "$DRY_RUN" -eq 1 ]]; then
        log_message "[dry-run] Rendered config preview:"
        cat "$OUTPUT_CONF"
        for i in "${!NODE_NAMES[@]}"; do
            if is_local_primary "${NODE_NAMES[$i]}" "${NODE_IPS[$i]}"; then
                log_message "[dry-run] Skipping remote sync for local primary ${NODE_NAMES[$i]} (${NODE_IPS[$i]})"
            else
                log_message "[dry-run] Would sync authkey + corosync.conf to ${NODE_NAMES[$i]} (${NODE_IPS[$i]})"
            fi
        done
        return 0
    fi

    [[ -f /etc/corosync/authkey ]] || die "/etc/corosync/authkey not found before deployment."

    # Install locally first
    sudo cp /etc/corosync/authkey /etc/corosync/authkey.bak 2>/dev/null || true
    sudo chown root:root /etc/corosync/authkey
    sudo chmod 0400 /etc/corosync/authkey

    sudo cp /etc/corosync/corosync.conf /etc/corosync/corosync.conf.bak 2>/dev/null || true
    sudo cp "$OUTPUT_CONF" /etc/corosync/corosync.conf

    for i in "${!NODE_NAMES[@]}"; do
        name="${NODE_NAMES[$i]}"
        ip="${NODE_IPS[$i]}"
        if is_local_primary "$name" "$ip"; then
            continue
        fi

        target="${SSH_USER}@${ip}"
        log_message "Syncing authkey and corosync.conf to $name ($target)..."
        scp -o BatchMode=yes /etc/corosync/authkey "${target}:/tmp/corosync-authkey.$$"
        scp -o BatchMode=yes "$OUTPUT_CONF" "${target}:/tmp/corosync.conf.$$"
        ssh -o BatchMode=yes "$target" "
            set -euo pipefail
            trap 'rm -f /tmp/corosync-authkey.$$ /tmp/corosync.conf.$$' EXIT
            sudo cp /etc/corosync/authkey /etc/corosync/authkey.bak 2>/dev/null || true
            sudo mv /tmp/corosync-authkey.$$ /etc/corosync/authkey
            sudo chown root:root /etc/corosync/authkey
            sudo chmod 0400 /etc/corosync/authkey
            sudo cp /etc/corosync/corosync.conf /etc/corosync/corosync.conf.bak 2>/dev/null || true
            sudo mv /tmp/corosync.conf.$$ /etc/corosync/corosync.conf
            sudo systemctl enable --now corosync
            sudo systemctl restart corosync
        "
    done

    sudo systemctl enable --now corosync
    sudo systemctl restart corosync
    log_message "Corosync deployment completed."
}

main() {
    parse_args "$@"
    check_prerequisites
    prompt_if_missing
    validate_network_params
    parse_nodes
    render_corosync_conf
    ensure_authkey
    deploy_to_cluster
}

main "$@"

