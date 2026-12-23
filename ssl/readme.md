# HArmadillium SSL Setup

Generates self-signed TLS certificates with Subject Alternative Names (`SAN`) for internal testing across `nginx`, `apache2`, and `haproxy` nodes.

## Directory Contents

* `distinguished.cnf`: OpenSSL configuration template using `DYNAMIC_CN` and `SAN_ENTRIES` environment variables, with `[ v3_req ]` leaf extensions and `[ ca_ext ]` CA extensions.
* `generate_cert.sh`: Helper script that generates RSA-2048 keys and X.509 certificates for `nginx`, `apache2`, or a combined PEM file for `haproxy`.

## Prerequisites

* `openssl` installed on the target node:

  ```bash
  sudo apt-get update && sudo apt-get install -y openssl
  ```
* Clone the repository and enter the `ssl/` directory:

  ```bash
  git clone https://github.com/universalbit-dev/HArmadillium/
  cd ~/HArmadillium/ssl
  ```
* `sudo` privileges to create directories and write files under `/etc/nginx/ssl`, `/etc/apache2/ssl`, or `/etc/haproxy/certs`.

## Usage (`generate_cert.sh`)

```bash
chmod +x generate_cert.sh
./generate_cert.sh {nginx|apache2|haproxy}
```

### Environment Variables

| Variable | Purpose | Default |
| :--- | :--- | :--- |
| `CN` | Certificate Common Name (`DYNAMIC_CN`) | `$(hostname -f 2>/dev/null \|\| hostname)` |
| `SAN_ENTRIES` | OpenSSL `subjectAltName` value | `DNS:${CN},DNS:localhost,IP:127.0.0.1` |
| `DAYS` | Certificate validity period in days | `365` |

### Output Paths & Permissions

| Target | Output File(s) | Ownership & Mode |
| :--- | :--- | :--- |
| `nginx` | `/etc/nginx/ssl/host.key`, `/etc/nginx/ssl/host.cert` | `root:root` (`0600` key, `0644` cert) |
| `apache2` | `/etc/apache2/ssl/host.key`, `/etc/apache2/ssl/host.cert` | `root:root` (`0600` key, `0644` cert) |
| `haproxy` | `/etc/haproxy/certs/host.pem` (cert + key combined) | `root:haproxy` (`0640`) |

### Examples

Generate a certificate for Nginx (default target):

```bash
SAN_ENTRIES="DNS:$(hostname -f),DNS:localhost,IP:127.0.0.1" ./generate_cert.sh nginx
```

Generate a certificate for Apache2:

```bash
SAN_ENTRIES="DNS:$(hostname -f),DNS:localhost,IP:127.0.0.1" ./generate_cert.sh apache2
```

Generate a combined PEM for HAProxy TLS termination (`{{SSL_PEM}}` in `haproxy/haproxy.cfg.template`):

```bash
CN="<cluster-host>" SAN_ENTRIES="DNS:<cluster-host>,IP:<virtual-ip>" ./generate_cert.sh haproxy
```

## Web Server Configuration Examples

**Nginx:**

```nginx
server {
    listen 443 ssl;
    ssl_certificate /etc/nginx/ssl/host.cert;
    ssl_certificate_key /etc/nginx/ssl/host.key;
}
```

Restart with `sudo systemctl restart nginx`.

**Apache2:**

```apache
<VirtualHost *:<https-port>>
    SSLEngine on
    SSLCertificateFile /etc/apache2/ssl/host.cert
    SSLCertificateKeyFile /etc/apache2/ssl/host.key
</VirtualHost>
```

Restart with `sudo systemctl restart apache2`.

## Verification

Inspect the generated certificate's subject, validity dates, and SAN entries:

```bash
sudo openssl x509 -in /etc/nginx/ssl/host.cert -noout -subject -dates -ext subjectAltName
```

For HAProxy:

```bash
sudo openssl x509 -in /etc/haproxy/certs/host.pem -noout -subject -dates -ext subjectAltName
```

## Notes

* Self-signed certificates are intended for internal or lab environments and will trigger browser warnings unless clients trust the certificate or a local CA.
* To avoid `ssl verify none` in HAProxy backend checks, sign node certificates with a local CA and configure `ca-file` with `verify required`.
* Regenerate certificates before the `DAYS` window expires (default `365`).
