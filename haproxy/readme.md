# HArmadillium HAProxy Configuration

This directory contains the parameterized HAProxy configuration template for the `HArmadillium` high-availability stack.

## Directory Contents

- `haproxy.cfg.template`: Parameterized HAProxy configuration with HTTP-to-HTTPS redirect, TLS termination, WebSocket tunnel timeouts, and dynamic backend health checks.

## Template Placeholders

| Placeholder | Purpose | Example |
| :--- | :--- | :--- |
| `{{HTTP_PORT}}` | Frontend HTTP listener port | `80` |
| `{{HTTPS_PORT}}` | Frontend HTTPS listener port | `443` |
| `{{SSL_PEM}}` | Combined TLS certificate + key PEM path | `/etc/haproxy/certs/host.pem` |
| `{{HEALTH_CHECK_URI}}` | Backend HTTP health check path | `/` |
| `{{CLUSTER_HOST}}` | `Host` header sent during health checks | `<cluster-host>` |
| `{{BACKENDS}}` | Rendered `server` entries for upstream nodes | `server node1 <ip1>:8443 ssl verify none check` |

## Co-Existence With Nginx & Apache

- Avoid binding HAProxy and Nginx/Apache to the same `:80`/`:443` socket on the same host. If HAProxy terminates TLS on `:443`, configure upstream Nginx/Apache backends on an internal port (e.g., `:8443` or `:8080`) or remote peer IPs.
- Keep `haproxy` disabled when another proxy owns the edge ports or when Pacemaker manages failover.

## Offline Syntax Check

Render to `/tmp` and validate without touching `/etc/haproxy` or running services:

```bash
sed \
  -e 's/{{HTTP_PORT}}/80/g' \
  -e 's/{{HTTPS_PORT}}/443/g' \
  -e 's|{{SSL_PEM}}|/etc/haproxy/certs/host.pem|g' \
  -e 's|{{HEALTH_CHECK_URI}}|/|g' \
  -e 's/{{CLUSTER_HOST}}/localhost/g' \
  -e 's|{{BACKENDS}}|    server node1 127.0.0.1:8443 ssl verify none check|g' \
  haproxy.cfg.template > /tmp/haproxy-test.cfg

haproxy -c -f /tmp/haproxy-test.cfg
rm -f /tmp/haproxy-test.cfg

