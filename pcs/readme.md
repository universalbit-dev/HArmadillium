# HArmadillium PCS Configuration

This directory contains the Pacemaker Configuration System (`pcs` / `pcsd`) bootstrap script for the `HArmadillium` high-availability stack. It assumes `corosync.conf` and `/etc/corosync/authkey` have already been deployed via `corosync/generate_and_deploy_corosync.sh`.

## Directory Contents

- `generate_and_deploy_pcs.sh`: Installs `pcs`/`pcsd`, validates `corosync.conf`, authenticates cluster nodes, sets quorum/fencing properties, creates `virtual_ip` and `webserver` resources, and applies colocation/ordering constraints.

## Prerequisites

- Valid `/etc/corosync/corosync.conf` and matching `/etc/corosync/authkey` on all nodes.
- `sudo` privileges on the node running the script.
- Managed web/proxy services (`nginx`, `apache2`, `haproxy`) disabled in `systemd` so Pacemaker owns service startup without boot races.

## Usage (`generate_and_deploy_pcs.sh`)

```bash
chmod +x generate_and_deploy_pcs.sh
./generate_and_deploy_pcs.sh [options]
```
