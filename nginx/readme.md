# Nginx Webserver in HArmadillium Cluster

### Introduction
The Nginx reverse proxy and webserver plays a critical role in the HArmadillium High Availability (HA) cluster. It terminates TLS, proxies WebSocket and HTTP/HTTPS traffic across cluster nodes, and preserves isolated routing for GeoLibre on `node01` without maintaining duplicate per-node config trees.

---

### Configuration Layout
`nginx/` uses a single source of truth rendered by `utility/dynamic_installer.sh` (Stage 3):

- `nginx/default.template` — Canonical template rendered to `/etc/nginx/sites-enabled/default` using `{{NODE_NAME}}`, `{{NODE_IP}}`, `{{UPSTREAM_BACKENDS}}`, `{{SSL_CERT}}`, and `{{SSL_KEY}}`.
- `nginx/readme.md` — This documentation file.

---

### Cluster Architecture
Clients connect to the cluster Virtual IP (`<VIP_IP>`) and HTTPS edge (`:443`, redirecting `:80` and `:8001`), with Pacemaker managing VIP and proxy failover between `node01` (Genesis Master) and `node02` (Cluster Node), while `node01` continues to expose GeoLibre on `:9444` backed by `127.0.0.1:8081`.

---

### Role of Nginx in HArmadillium
1. **Single-Template Reverse Proxy**: Renders `default.template` per node with `nginx -t` validation and automatic backup rollback on failure.
2. **Virtual IP (VIP)**: A floating IP ([VIP docs](https://github.com/universalbit-dev/HArmadillium/blob/main/vip.md)) directs traffic to the active node without hardcoding a single host.
3. **GeoLibre Isolation**: The `:9444` server block and `geolibre_backend` (`127.0.0.1:8081`) remain intact on `node01` and should not be overwritten by worker-node renders.

---

### Template Variables & Upstream Rules
When running Stage 3 in `utility/dynamic_installer.sh`:

- `NODE_NAME`: Hostname for `server_name` (for example, `node01` or `node02`).
- `NODE_IP`: Node IPv4 address (for example, `<NODE01_IP>` or `<NODE02_IP>`).
- `UPSTREAM_BACKENDS`: Comma-separated `ip:port` application backends (for example, `<NODE01_IP>:3000`). Do **not** put external CDNs or self-referencing `:80`/`:443` entries in `upstream websocket`.
- `SSL_CERT` / `SSL_KEY`: TLS certificate and key paths (keep `/etc/nginx/ssl/host.cert` and `/etc/nginx/ssl/host.key` on `node01` for `:9444`).

---

### Steps to Configure Nginx in the Cluster
1. **Install Nginx and Dependencies**:
   ```bash
   sudo apt update
   sudo apt install -y nginx openssl
