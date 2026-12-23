# HArmadillium Apache Configuration

This directory contains the consolidated `000-default.conf.template` virtual host template for the `HArmadillium` high-availability stack.

---

## Template Overview

`000-default.conf.template` defines:
- **HTTP redirect (`*:80`)**: Logs to `harmadillium_error.log` / `harmadillium_access.log` and redirects non-HTTPS requests (`301`) to `https://%{HTTP_HOST}:8443%{REQUEST_URI}`
- **HTTPS + WebSocket proxy (`*:8443`, guarded by `mod_ssl`)**: Configures TLS (`SSLProtocol all -SSLv3 -TLSv1 -TLSv1.1`, `SSLCipherSuite HIGH:!aNULL:!MD5`), forwards WebSocket upgrades via `mod_rewrite` (`ws://{{PRIMARY_UPSTREAM}}/$1`), proxies HTTP traffic to `http://{{PRIMARY_UPSTREAM}}/`, sets `X-Forwarded-Proto`/`X-Forwarded-Port`/`X-Forwarded-For`, and logs to `harmadillium_ssl_error.log` / `harmadillium_ssl_access.log`

### Template Placeholders

| Placeholder | Purpose | Example |
| :--- | :--- | :--- |
| `{{NODE_NAME}}` | ServerName for `:80` and `:8443` vhosts | `unbt01` |
| `{{SSL_CERT}}` | Path to TLS certificate | `/etc/ssl/certs/ssl-cert-snakeoil.pem` |
| `{{SSL_KEY}}` | Path to TLS private key | `/etc/ssl/private/ssl-cert-snakeoil.key` |
| `{{PRIMARY_UPSTREAM}}` | Backend host/port for WebSocket and HTTP | `127.0.0.1:8080`

## Prerequisites

Enable the modules used by the template:

```bash
sudo a2enmod ssl rewrite proxy proxy_http headers
```
