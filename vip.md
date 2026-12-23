# Single VIP vs. Multi-Node Upstream in High Availability Clusters

Configuring an upstream block in Nginx or Apache with multiple nodes instead of a single Virtual IP (VIP) can work in active-active load-balancing scenarios, but it is not ideal for an active-passive High Availability (HA) cluster.

## Why Using a Single VIP Is Preferred

1. **Simplified Routing & Failover**:
   - A VIP represents the active node or service. The clustering software (e.g., Pacemaker) moves the VIP to the healthy active node automatically.
   - Clients and upstream proxies only need to communicate with the VIP rather than tracking individual node addresses.

2. **Cluster Node Awareness**:
   - If you configure an upstream block with all node IPs instead of a VIP, Nginx or Apache treats every node as equally available without knowing its cluster role or quorum state.
   - Without explicit active health checks, requests may still be routed to degraded or standby nodes.

3. **Coordinated Failover Management**:
   - A single VIP delegates failover to dedicated clustering software (Corosync + Pacemaker), avoiding split behavior between web-server health checks and cluster resource state.

## Architecture Comparison

| Aspect | Single VIP (Active-Passive HA) | Multi-Node Upstream (Load Balancing) |
| :--- | :--- | :--- |
| **Failover owner** | Pacemaker / Corosync (`IPaddr2`) | Web server / proxy health checks |
| **Node state requirement** | Only active node serves traffic | All backend nodes must be active & synchronized |
| **Configuration complexity** | Low (single target address) | Higher (per-node entries & health checks) |
| **Best fit** | Single-service HA failover | Horizontal scaling across active peers |

## Potential Issues with Multi-Node Upstreams in HA

1. **Uncoordinated Traffic**: Requests may hit standby or unsynchronized nodes, causing inconsistent responses or errors.
2. **Higher Complexity**: Adding, removing, or maintaining nodes requires updating proxy configurations across the fleet.
3. **Wasted / Uneven Routing**: If a service is only meant to run on one node at a time, listing all peers in an upstream block adds unnecessary failure paths.

## Recommended Solution

- Use a **single Virtual IP (`<VIRTUAL_IP>`)** managed by Pacemaker for Nginx or Apache HA setups.
- Use multi-node upstream/balancer blocks only when all nodes are intentionally active and synchronized for load balancing.

---

## Example Configuration Using a Single VIP

### Nginx Example

```nginx
server {
    listen 80;
    server_name <NODE_HOSTNAME>;

    location / {
        proxy_pass https://<VIRTUAL_IP>; # Cluster-managed VIP (HTTPS)
        proxy_set_header Host $host;
        proxy_ssl_server_name on;
    }
}

```

See the [HArmadillium Nginx Configuration](https://github.com/universalbit-dev/HArmadillium/tree/main/nginx) directory for template-based setups.

### Apache Example

```apache
<VirtualHost *:<HTTP_PORT>>
    ServerName <NODE_HOSTNAME>
    ProxyPass / https://<VIRTUAL_IP>/
    ProxyPassReverse / https://<VIRTUAL_IP>/
    SSLProxyEngine on
</VirtualHost>
```

---

## If Load Balancing Across Nodes Is Required

If you intentionally run active-active load balancing across multiple synchronized nodes, configure explicit health checks alongside the upstream pool:

### Nginx Upstream Example

```nginx
upstream backend {
    server <NODE_1_IP>;
    server <NODE_2_IP>;
    server <NODE_3_IP>;
    server <NODE_4_IP>;
}

server {
    listen 80;
    server_name <NODE_HOSTNAME>;

    location / {
        proxy_pass https://backend;
        proxy_set_header Host $host;
        proxy_ssl_server_name on;
    }
}
```

### Apache Load Balancing Example

```apache
<Proxy "balancer://cluster">
    BalancerMember https://<NODE_1_IP>
    BalancerMember https://<NODE_2_IP>
    BalancerMember https://<NODE_3_IP>
    BalancerMember https://<NODE_4_IP>
</Proxy>

<VirtualHost *:<HTTP_PORT>>
    ServerName <NODE_HOSTNAME>
    ProxyPass / balancer://cluster/
    ProxyPassReverse / balancer://cluster/
    SSLProxyEngine on
</VirtualHost>
```

> **Note:** Ensure all backend nodes are active, synchronized, and backed by proper TLS verification before distributing traffic across them.

---

## Conclusion

For an active-passive High Availability cluster, a **single Pacemaker-managed VIP (`<VIRTUAL_IP>`)** is the cleanest and most reliable pattern. Reserve multi-node upstreams for synchronized active-active load-balancing architectures.

