#!/usr/bin/env bash
# Shared helpers: read values from the OpenTofu outputs.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOFU="${TOFU:-tofu}"

out()  { "$TOFU" -chdir="$ROOT/tofu" output -raw "$1"; }
outl() { "$TOFU" -chdir="$ROOT/tofu" output -json "$1" | tr -d '[]"' | tr ',' ' '; }

KEY="$(out ssh_private_key_path)"
VIP_PRIVATE="$(out vip_private_ip)"
VIP_PUBLIC="$(out vip_public_ip)"
PROXIES_PUB=($(outl proxy_public_ips))
BACKENDS_PUB=($(outl backend_public_ips))

SSH_OPTS=(-i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=8)
ssh_to() { local host="$1"; shift; ssh "${SSH_OPTS[@]}" "ubuntu@$host" "$@"; }

# does this proxy currently hold the VIP on its interface?
holds_vip() { ssh_to "$1" "ip -4 addr show | grep -q ' $VIP_PRIVATE/'" 2>/dev/null; }
