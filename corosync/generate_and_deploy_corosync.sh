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

usage() {
    cat <<'EOF'
Usage: ./generate_and_deploy_corosync.sh [options]

Options:
  --nodes <name:ip,...>   Comma-separated cluster nodes (e.g. unbt01:10.0.2.161,unbt02:10.0.2.162)
  --bindnetaddr <ip>      Corosync interface bindnetaddr
  --cluster-name <name>   Cluster name (default: HArmadillium)
  --transport <proto>     Corosync transport (default: udpu)
  --mcastport <port>      Multicast/UDP port (default: 5405)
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
            --nodes)         NODES_INPUT="$2"; shift 2 ;;
            --bindnetaddr)   BINDNETADDR="$2"; shift 2 ;;
            --cluster-name)  CLUSTER_NAME="$2"; shift 2 ;;
            --transport)     TRANSPORT="$2"; shift 2 ;;
            --mcastport)     MCASTPORT="$2"; shift 2 ;;
            --ssh-user)      SSH_USER="$2"; shift 2 ;;
            --primary)       PRIMARY_HOST="$2"; shift 2 ;;
            --skip-keygen)   SKIP_KEYGEN=1; shift ;;
            --dry-run)       DRY_RUN=1; shift ;;
            -h|--help)       usage; exit 0 ;;
            *)               log_message "Error: Unknown option '$1'"; usage; exit 1 ;;
        esac
    done
}

check_prerequisites() {
    log_message "Checking prerequisites..."
    [[ -f "$TEMPLATE_FILE" ]] || { log_message "Error: Template not found at $TEMPLATE_FILE"; exit 1; }
    for cmd in awk ssh scp sudo; do
        command -v "$cmd" >/dev/null 2>&1 || { log_message "Error: '$cmd' not found."; exit 1; }
    done
    if [[ "$SKIP_KEYGEN" -eq 0 ]]; then
        command -v corosync-keygen >/dev/null 2>&1 || { log_message "Error: 'corosync-keygen' not found."; exit 1; }
    fi
}

prompt_if_missing() {
    local attempts=0 max_attempts=3

    if [[ -z "$BINDNETADDR" ]]; then
        while (( attempts < max_attempts )); do
            read -r -p "Enter bindnetaddr (e.g., 10.0.2.0): " BINDNETADDR
            [[ -n "$BINDNETADDR" ]] && break
            ((attempts++))
        done
        [[ -n "$BINDNETADDR" ]] || { log_message "Error: bindnetaddr is required."; exit 1; }
    fi

    if [[ -z "$NODES_INPUT" ]]; then
        attempts=0
        while (( attempts < max_attempts )); do
            read -r -p "Enter cluster nodes as name:ip (comma-separated): " NODES_INPUT
            [[ -n "$NODES_INPUT" ]] && break
            ((attempts++))
        done
        [[ -n "$NODES_INPUT" ]] || { log_message "Error: at least one node is required."; exit 1; }
    fi

    if [[ -z "$SSH_USER" && "$DRY_RUN" -eq 0 ]]; then
        read -r -p "Enter SSH username: " SSH_USER
        [[ -n "$SSH_USER" ]] || { log_message "Error: SSH username is required."; exit 1; }
    fi
}

parse_nodes() {
    local IFS=',' raw_nodes=() entry name ip
    read -r -a raw_nodes <<< "$NODES_INPUT"
    NODE_NAMES=()
    NODE_IPS=()

    for entry in "${raw_nodes[@]}"; do
        entry="${entry//[[:space:]]/}"
        [[ "$entry" == *:* ]] || { log_message "Error: Invalid node '$entry' (expected name:ip)."; exit 1; }
        name="${entry%%:*}"
        ip="${entry#*:}"
        [[ -n "$name" && -n "$ip" ]] || { log_message "Error: Invalid node '$entry'."; exit 1; }
        NODE_NAMES+=("$name")
        NODE_IPS+=("$ip")
    done

    if [[ -z "$PRIMARY_HOST" ]]; then
        PRIMARY_HOST="$(hostname -s 2>/dev/null || hostname)"
    fi
}

render_corosync_conf() {
    log_message "Rendering $OUTPUT_CONF from $TEMPLATE_FILE..."

    local nodelist="" i=0 nodeid
    for i in "${!NODE_NAMES[@]}"; do
        nodeid=$((i + 1))
        nodelist+="    node {\n"
        nodelist+="        ring0_addr: ${NODE_IPS[$i]}\n"
        nodelist+="        name: ${NODE_NAMES[$i]}\n"
        nodelist+="        nodeid: ${nodeid}\n"
        nodelist+="    }\n"
    done

    awk \
        -v cluster_name="$CLUSTER_NAME" \
        -v transport="$TRANSPORT" \
        -v bindnetaddr="$BINDNETADDR" \
        -v mcastport="$MCASTPORT" \
        -v logfile="$LOGFILE" \
        -v nodelist="$nodelist" \
        '{
            gsub(/\{\{CLUSTER_NAME\}\}/, cluster_name)
            gsub(/\{\{TRANSPORT\}\}/, transport)
            gsub(/\{\{BINDNETADDR\}\}/, bindnetaddr)
            gsub(/\{\{MCASTPORT\}\}/, mcastport)
            gsub(/\{\{LOGFILE\}\}/, logfile)
            if ($0 ~ /\{\{NODELIST\}\}/) {
                printf "%s", nodelist
            } else {
                print
            }
        }' "$TEMPLATE_FILE" > "$OUTPUT_CONF"

    if grep -q '{{' "$OUTPUT_CONF"; then
        log_message "Error: Unreplaced template placeholders found in $OUTPUT_CONF"
        exit 1
    fi
}

ensure_authkey() {
    if [[ "$SKIP_KEYGEN" -eq 1 ]]; then
        [[ -f /etc/corosync/authkey ]] || { log_message "Error: /etc/corosync/authkey missing."; exit 1; }
        return 0
    fi

    if [[ "$DRY_RUN" -eq 1 ]]; then
        log_message "[dry-run] Would generate /etc/corosync/authkey via sudo corosync-keygen"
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
            log_message "[dry-run] Would sync authkey + corosync.conf to ${NODE_NAMES[$i]} (${NODE_IPS[$i]})"
        done
        return 0
    fi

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
        scp /etc/corosync/authkey "${target}:/tmp/corosync-authkey.$$"
        scp "$OUTPUT_CONF" "${target}:/tmp/corosync.conf.$$"
        ssh "$target" "
            set -euo pipefail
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
    parse_nodes
    render_corosync_conf
    ensure_authkey
    deploy_to_cluster
}

main "$@"

