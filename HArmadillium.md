[![Debian](https://img.shields.io/badge/Debian-D70A53?style=for-the-badge&logo=debian&logoColor=white)](https://www.debian.org/) [![Ubuntu](https://img.shields.io/badge/Ubuntu-E95420?style=for-the-badge&logo=ubuntu&logoColor=white)](https://ubuntu.com/)

##### [Support UniversalBit Project](https://github.com/universalbit-dev/universalbit-dev/tree/main/support) -- [Disambiguation](https://en.wikipedia.org/wiki/Wikipedia:Disambiguation)

---

## High Availability Cluster Setup

* **ThinClient Setup:** [Armadillium](https://github.com/universalbit-dev/armadillium)
* **Guide Concept:** [What is High Availability?](https://www.digitalocean.com/community/tutorials/what-is-high-availability)

### Quick Navigation

* [Prerequisites & Package Installation](#prerequisites--package-installation)
* [Network & Node Setup](#network--node-setup)
* [Corosync Engine Configuration](#corosync-engine-configuration)
* [PCS: Pacemaker Configuration System](#pcs-pacemaker-configuration-system)
* [Creating Resources & High Availability IP](#creating-resources--high-availability-ip)
* [Web Server & SSL Setup (Nginx)](#web-server--ssl-setup-nginx)
* [Troubleshooting Guide](#troubleshooting-guide)

---

<div id="prerequisites--package-installation"></div>

## Prerequisites & Package Installation

This guide complements the single-node sandbox script (`ha_cluster_setup.sh`) with the manual multi-node steps required to form a working cluster.

Run on **every node** in the cluster (Debian/Ubuntu):

```bash
sudo apt-get update
sudo apt-get install --no-install-recommends -y \
  corosync pacemaker fence-agents crmsh pcs \
  ufw nginx openssh-server openssh-client resource-agents-extra
```

---

<div id="network--node-setup"></div>

## Network & Node Setup

### 1. Static IP Addresses

Assign static IPs outside your DHCP range:

* **Cluster nodes:** `<NODE_1_IP>` through `<NODE_N_IP>`
* **Virtual/Floating IP (VIP):** `<VIRTUAL_IP>`

### 2. UFW Firewall Rules

On each node, allow SSH and cluster peer traffic (`2224/tcp` for `pcsd`, `3121/tcp` for Pacemaker remote if used, `5404`–`5405/udp` for Corosync):

```bash
sudo ufw allow OpenSSH
sudo ufw allow from <NODE_1_IP>
sudo ufw allow from <NODE_2_IP>
sudo ufw allow from <NODE_3_IP>
sudo ufw allow 5404:5405/udp
sudo ufw allow 2224/tcp
sudo ufw enable
```

---

<div id="corosync-engine-configuration"></div>

## Corosync Engine Configuration

### 1. `/etc/corosync/corosync.conf`

Use unique `nodeid` and `ring0_addr` values on every node (prefer the templates in `corosync/`):

```text
totem {
  version: 2
  cluster_name: HArmadillium
  transport: udpu
  interface {
    ringnumber: 0
    bindnetaddr: <SUBNET_ADDR>
    mcastport: 5405
  }
}

nodelist {
  node {
    ring0_addr: <NODE_1_IP>
    name: <NODE_1>
    nodeid: 1
  }
  node {
    ring0_addr: <NODE_2_IP>
    name: <NODE_2>
    nodeid: 2
  }
}

quorum {
  provider: corosync_votequorum
  # Enable two_node: 1 ONLY for 2-node clusters (omit for 3+ nodes)
  two_node: 1
}

logging {
  to_logfile: yes
  logfile: /var/log/corosync/corosync.log
  to_syslog: yes
  timestamp: on
}
```

### 2. Generate and Distribute `authkey`

On `<NODE_1>` only:

```bash
sudo corosync-keygen
scp /etc/corosync/authkey <ssh-user>@<NODE_2_IP>:/tmp/authkey
```

On every peer node:

```bash
sudo mv /tmp/authkey /etc/corosync/authkey
sudo chown root:root /etc/corosync/authkey
sudo chmod 400 /etc/corosync/authkey
```

Verify identical checksums across all nodes:

```bash
sudo sha256sum /etc/corosync/authkey
```

---

<div id="pcs-pacemaker-configuration-system"></div>

## PCS: Pacemaker Configuration System

### 1. Enable Cluster Daemons & Set `hacluster` Password

On **all nodes**:

```bash
sudo systemctl enable --now pcsd corosync pacemaker
sudo passwd hacluster
```

> **Service ownership:** If Pacemaker will manage `nginx`, `apache2`, or `haproxy`, disable their `systemd` autostart (`sudo systemctl disable nginx apache2 haproxy`) so boot does not race with the cluster manager.

### 2. Authenticate Cluster Nodes

From `<NODE_1>`:

```bash
sudo pcs client local-auth
sudo pcs host auth <NODE_1> <NODE_2> -u hacluster
```

### 3. Baseline Cluster Properties

For **isolated lab testing only**:

```bash
sudo pcs property set stonith-enabled=false
sudo pcs property set no-quorum-policy=ignore
```

> **Production:** Configure real STONITH/fencing and set `no-quorum-policy=stop` (or `freeze`) so a minority partition drops resources safely.

---

<div id="creating-resources--high-availability-ip"></div>

## Creating Resources & High Availability IP

### 1. Web Server Resource

```bash
sudo pcs resource create webserver ocf:heartbeat:nginx \
  configfile=/etc/nginx/nginx.conf \
  op monitor timeout="5s" interval="5s"
```

### 2. Floating IP Resource & Constraints

```bash
sudo pcs resource create virtual_ip ocf:heartbeat:IPaddr2 \
  ip=<VIRTUAL_IP> cidr_netmask=32 \
  op monitor interval=30s

sudo pcs constraint colocation add webserver with virtual_ip INFINITY
sudo pcs constraint order virtual_ip then webserver
```

### 3. Start and Enable Cluster Services

```bash
sudo pcs cluster start --all
sudo pcs cluster enable --all
```

---

<div id="web-server--ssl-setup-nginx"></div>

## Web Server & SSL Setup (Nginx)

Use the standardized helper in `ssl/` (which reads `distinguished.cnf` with `DYNAMIC_CN` and `SAN_ENTRIES`):

```bash
cd ~/HArmadillium/ssl
chmod +x generate_cert.sh
SAN_ENTRIES="DNS:<NODE_FQDN>,IP:<VIRTUAL_IP>,IP:127.0.0.1" ./generate_cert.sh nginx
```

Inspect the generated certificate:

```bash
sudo openssl x509 -in /etc/nginx/ssl/host.cert -noout -subject -dates -ext subjectAltName
```

See [ssl/readme.md](ssl/readme.md) for Apache2 and HAProxy PEM examples.

---

<div id="troubleshooting-guide"></div>

## Troubleshooting Guide

### Common Error: `401 Unauthorized` via `pcsd`

Ensure `pcsd` is running on all nodes and re-authenticate if needed:

```bash
ssh <ssh-user>@<NODE_IP> "sudo systemctl restart pcsd"
sudo pcs host auth <NODE_1> <NODE_2> -u hacluster
```

### Inspect Cluster Health

```bash
sudo corosync-quorumtool -s
sudo pcs status
sudo pcs property list
```

---

### Resources & References

* [ClusterLabs Documentation](https://clusterlabs.org/pacemaker/doc/2.1/Clusters_from_Scratch/html/index.html)
* [Debian High Availability Wiki](https://wiki.debian.org/Debian-HA)
* [NGINX High Availability Guides](https://docs.nginx.com/nginx/admin-guide/high-availability/)
