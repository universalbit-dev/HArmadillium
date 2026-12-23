# HArmadillium SSH Setup

Guidelines and templates for passwordless SSH access between cluster nodes used by `corosync/generate_and_deploy_corosync.sh` and `pcs/generate_and_deploy_pcs.sh`.

## Directory Contents

- `readme.md`: SSH connection, key-distribution, and hardening notes.

## Prerequisites

- `openssh-server` installed and running on every cluster node.
- `sudo` privileges on target nodes (passwordless `sudo` or interactive prompt support for `/etc/corosync/` and `systemctl` operations).
- Reachable management/cluster interfaces without hardcoded node assumptions.

## Key Generation & Distribution

Generate an Ed25519 keypair on the primary/control node and distribute the public key to each peer:

```bash
ssh-keygen -t ed25519 -C "harmadillium-cluster"
ssh-copy-id <ssh-user>@<peer-ip>
```

Test non-interactive connectivity before running cluster scripts:

```bash
ssh -o BatchMode=yes <ssh-user>@<peer-ip> 'hostname && sudo -n true && echo OK'
```

## Optional `~/.ssh/config` Template

Use a local alias block instead of repeating raw IPs in scripts or notes:

```sshconfig
Host harmadillium-peer
    HostName <peer-ip>
    User <ssh-user>
    IdentityFile ~/.ssh/id_ed25519
    IdentitiesOnly yes
```

## Security & Hygiene Notes

- Keep private keys (`id_ed25519`) out of Git and set `chmod 600` on private keys / `chmod 700` on `~/.ssh`.
- Avoid committing lab hostnames or private IP ranges to `ssh/readme.md`.
- Prefer key-based authentication and disable password SSH logins once verified.

