# HArmadillium Corosync Configuration

This directory contains the dynamic Corosync template and deployment script for the `HArmadillium` high-availability stack. It assumes base packages and node networking have already been prepared by `dynamic_installer.sh`.

## Directory Contents

- `corosync-template.conf`: Parameterized cluster configuration template (`totem`, `nodelist`, `logging`, and `service` blocks).
- `generate_and_deploy_corosync.sh`: Renders `corosync-template.conf` for any cluster size (`N` nodes), manages `/etc/corosync/authkey`, and syncs configuration to all nodes over SSH/SCP.

## Template Placeholders (`corosync-template.conf`)

| Placeholder | Purpose | Default / Example |
| :--- | :--- | :--- |
| `{{CLUSTER_NAME}}` | Corosync cluster name | `HArmadillium` |
| `{{TRANSPORT}}` | Corosync transport protocol | `udpu` |
| `{{BINDNETADDR}}` | Local network bind address | `<network-address>` |
| `{{MCASTPORT}}` | Corosync UDP/multicast port | `5405` |
| `{{LOGFILE}}` | Corosync log file path | `/var/log/corosync/corosync.log` |
| `{{NODELIST}}` | Expanded `node { ... }` blocks | Generated from `--nodes` |

## Prerequisites

- `corosync-keygen`, `awk`, `ssh`, `scp`, and `sudo` available on the primary node.
- SSH access to all peer nodes with sudo privileges for `/etc/corosync/` and `systemctl`.

## Usage (`generate_and_deploy_corosync.sh`)

```bash
chmod +x generate_and_deploy_corosync.sh
./generate_and_deploy_corosync.sh [options]
```

