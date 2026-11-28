# Nginx Keepalived AWS VIP

Two nginx reverse proxies behind a floating VIP on AWS, with keepalived for failover.
Provisioned with OpenTofu, configured with Ansible.

```
                    VIP (secondary private IP + optional Elastic IP)
                                   |
              +--------------------+--------------------+
              |                                         |
        proxy1 (MASTER, prio 150)  <-- VRRP unicast -->  proxy2 (BACKUP, prio 100)
              |                                         |
              +--------------------+--------------------+
                                   |
                        backend1        backend2   (nginx, round robin)
```

## Why this is different from on-prem

AWS has no multicast, no gratuitous-ARP takeover and no L2 floating IP. So:

- VRRP runs in **unicast** between the two proxies.
- keepalived adds/removes the VIP on the OS interface, and a `notify_master` script calls the
  **AWS API** to move the VIP to the new master's network interface:
  1. `assign-private-ip-addresses --allow-reassignment` moves the secondary private IP.
  2. `associate-address --allow-reassociation` points the Elastic IP at that private IP (if `expose_public = true`).
- Each proxy also has its **own permanent Elastic IP** (mgmt EIP). Without it, the node that loses the
  VIP EIP could lose its public IP, and then it could not reach the AWS API when it must take over.

## Layout

```
.
├── Makefile
├── scripts/            status, test, failover helpers
├── tofu/               VPC, subnet, SGs, IAM role, key pair, 2 proxies, 2 backends, EIPs
│   └── terraform.tfvars.example
└── ansible/
    ├── site.yml
    └── roles/
        ├── backend/    nginx web server (shows its hostname)
        ├── proxy/      nginx reverse proxy + /healthz
        └── keepalived/ keepalived, AWS CLI v2, failover script
```

## Requirements

- OpenTofu (or Terraform: `TOFU=terraform make up`), Ansible, `ssh`, `curl`
- AWS credentials in your shell (`aws configure` or env vars)
- An SSH key pair on your machine (default `~/.ssh/id_ed25519[.pub]`)

## Quick start

```bash
cp tofu/terraform.tfvars.example tofu/terraform.tfvars
# edit: admin_cidr (your IP/32), key paths, expose_public

make up        # init + apply + Ansible + status
make test      # requests to the VIP, shows X-Proxy and X-Backend
make failover  # stops nginx on the MASTER and measures takeover
make destroy
```

Step by step: `make init`, `make apply`, `make ansible`, `make status`.

## VIP modes

| `expose_public` | VIP                                          | Reachable from       |
|-----------------|----------------------------------------------|----------------------|
| `true` (default)| secondary private IP **+ Elastic IP**        | Internet (80/443)    |
| `false`         | secondary private IP only (`.100` of subnet) | Inside the VPC only  |

The private VIP defaults to `10.0.1.100`. Change it with `vip_private_ip`. It must be unused and inside the subnet.

## Expected results

`make test` with the public VIP:

```
x-proxy: ip-10-0-1-11 x-backend: ip-10-0-1-21
x-proxy: ip-10-0-1-11 x-backend: ip-10-0-1-22
```

`make failover`: the other proxy holds the VIP after roughly **4-12 seconds** (VRRP timeout plus AWS API calls).
The `X-Proxy` header changes to the other node. Afterwards nginx is restarted and proxy1 (higher priority) takes the VIP back.

## Files worth knowing

| File | What it does |
|------|--------------|
| `ansible/roles/keepalived/templates/keepalived.conf.j2` | unicast VRRP, `chk_nginx` health check, VIP address |
| `ansible/roles/keepalived/templates/aws-master.sh.j2` | AWS API calls that move the VIP |
| `ansible/roles/proxy/templates/proxy.conf.j2` | upstream pool and proxy headers |
| `/var/log/keepalived-aws.log` (on the proxies) | log of every takeover |

## Troubleshooting

- **Both nodes claim MASTER**: VRRP (IP protocol 112) is blocked. The proxy SG allows all traffic from itself; check you did not change it.
- **VIP does not move**: `sudo tail /var/log/keepalived-aws.log` on the new master. Usually an IAM or AWS CLI problem.
- **Check the role**: `ip -4 addr show` should list the VIP only on the MASTER.
- **Interface name**: Ubuntu 24.04 on Nitro instances uses `ens5`, not `eth0`. Ansible detects it automatically.
- **Preemption**: proxy1 takes the VIP back when it recovers. For no failback, set both nodes to `state BACKUP` and add `nopreempt`.

## Production notes

- Everything is in **one AZ and one subnet**, which is what makes the secondary private IP work. For AZ-level resilience use an NLB in front of the proxies instead.
- Terminate TLS on both proxies with the same certificate (sync it, or pull it from Secrets Manager).
- Tighten `admin_cidr`, and narrow the IAM policy `Resource` to your ENIs and EIP allocation.
- Cost while running: 4 x t3.small, 3 Elastic IPs (public IPv4 addresses are billed hourly).
