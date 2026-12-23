## 📢 Support the UniversalBit Project

Help us grow and continue innovating!

* [Support the UniversalBit Project](https://github.com/universalbit-dev/universalbit-dev/tree/main/support)
* [Learn about Disambiguation](https://en.wikipedia.org/wiki/Wikipedia:Disambiguation)
* [Bash Reference Manual](https://www.gnu.org/software/bash/manual/)

---

#### Unlimited Digital Development Environment for High Availability Clusters

<p align="center"> <img src="docs/assets/images/Bitto_Ascii.png" alt="Bitto mascotte" width="200" /> </p>

---

# High Availability Clusters with HArmadillium

Welcome to **HArmadillium**, an open-source educational and modular framework for preparing, deploying, validating, and hardening Linux High Availability clusters with:

* **Pacemaker**, **Corosync**, and **PCS**
* **Dynamic template-based web/proxy configs** (`nginx`, `apache2`, `haproxy`)
* **OpenSSL SAN certificates** (`ssl/distinguished.cnf` + `ssl/generate_cert.sh`)
* **UFW + Fail2Ban baseline security controls**

---

## 🗺️ HArmadillium Learning & Rollout Roadmap

```text
  [ Node ]
     │
     ├──► 1: Single-Node Sandbox (ha_cluster_setup.sh)
     │       └─ Prepare packages, baseline firewall, local SSL, and services safely (supports DRY_RUN=yes).
     │
     ├──► 2: Cluster Core (ssh/, corosync/, pcs/)
     │       └─ Passwordless SSH, Corosync membership/authkey, quorum, fencing, and VIP/resources.
     │
     └──► 3: TLS & Service Layer (ssl/, nginx/, apache/, haproxy/)
             └─ Generate SAN certs and render per-node runtime configs from templates.
```

---

## 🎯 Stage 1 — Single-Node Bootstrap (`ha_cluster_setup.sh`)

`ha_cluster_setup.sh` is a **node-level bootstrap tool**, not a full cluster orchestrator. It installs packages and prepares baseline services without mutating existing system state aggressively:

* Does **not** run `apt-get upgrade` unless `RUN_APT_UPGRADE=yes`
* Does **not** apply netplan unless `APPLY_NETWORK=yes`
* Does **not** reset UFW unless `RESET_FIREWALL=yes`
* Supports `DRY_RUN=yes` to preview changes safely
* Backs up modified configuration files with timestamps

Preview what it will do on a node:

```bash
chmod +x ha_cluster_setup.sh
bash -n ha_cluster_setup.sh
DRY_RUN=yes ./ha_cluster_setup.sh
```

> **Pacemaker note:** If Pacemaker will own `nginx`, `apache2`, or `haproxy`, disable their `systemd` autostart (`sudo systemctl disable nginx apache2 haproxy`) so boot sequences do not race with the cluster manager.

---

## 🚀 Stage 2 — Modular Cluster Setup

Use the dedicated directories for multi-node configuration instead of hardcoded lab IPs or hostnames:

* **`ssh/`** — Key-based Ed25519 SSH setup and peer connectivity checks (`ssh/readme.md`)
* **`ssl/`** — Self-signed RSA-2048 certificates with `SAN` support using `DYNAMIC_CN` and `SAN_ENTRIES` (`ssl/readme.md`)
* **`corosync/`** — Cluster membership and `authkey` deployment templates
* **`pcs/`** — Pacemaker resource, VIP, colocation, and ordering setup

---

## 🌐 Stage 3 — Utility Automation (`utility/`)

If using the automated multi-node installer suite:

```bash
git clone https://github.com/universalbit-dev/HArmadillium.git
cd HArmadillium/utility
chmod +x *.sh
sudo ./dynamic_installer.sh
```

* Choose `yes` only on the designated genesis node.
* Choose `no` on peer nodes and provide the genesis node address when prompted.

Optional utilities:

```bash
./make_certs.sh
./ha_rules.sh <MASTER_IP> <LOCAL_IP> [SSH_USER]
sudo ./ha_heartbeat.sh --nodes "<NODE_IP_1>,<NODE_IP_2>,<NODE_IP_3>"
```

---

## ✅ Validation Checklist

```bash
sudo corosync-quorumtool -s
sudo pcs status
sudo pcs status nodes
sudo systemctl status pcsd --no-pager
sudo systemctl status nginx --no-pager
sudo systemctl status apache2 --no-pager
sudo systemctl status ha-heartbeat.service --no-pager
sudo ufw status numbered
```

---

## 🔐 Security Guidance

* Use strong cluster credentials and restrict private key permissions (`chmod 600` on `*.key` / `id_ed25519`, `chmod 400` on `/etc/corosync/authkey`).
* Avoid `ssl verify none` outside isolated labs; sign node certificates with a local CA for backend verification.
* Never commit real internal hostnames, private IP ranges, or keys to public documentation or Git.

---

## 📚 Technical Documentation & External Resources

### Repository guides & modules

* [HArmadillium Core Architecture Guide](HArmadillium.md)
* [Cluster Resources & VIP Setup](HArmadillium.md#creating-resources--high-availability-ip)
* [Web Server & SSL Setup (Nginx)](HArmadillium.md#web-server--ssl-setup-nginx)
* [Single VIP vs. Upstream Load Balancing](vip.md)
* [SSH Setup & Key Distribution](ssh/readme.md)
* [SSL Certificate Generation (`distinguished.cnf` & `generate_cert.sh`)](ssl/readme.md)

### HA and security references

* [Pacemaker & Corosync — ClusterLabs](https://clusterlabs.org)
* [UFW Reference](https://manpages.ubuntu.com/manpages/bionic/en/man8/ufw.8.html)
* [Fail2Ban Project](https://github.com/fail2ban/fail2ban)

### Optional advanced inspection

* [SELKS / Clear NDR Community](https://www.stamus-networks.com/selks-archive)

---

## 📄 License

This project is licensed under the **MIT License**.\
See the [LICENSE](LICENSE) file for details.
