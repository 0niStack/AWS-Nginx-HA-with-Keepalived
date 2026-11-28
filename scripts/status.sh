#!/usr/bin/env bash
source "$(dirname "$0")/common.sh"
echo "VIP: private=$VIP_PRIVATE public=${VIP_PUBLIC:-none}"
for p in "${PROXIES_PUB[@]}"; do
  role=BACKUP; holds_vip "$p" && role=MASTER
  nginx=$(ssh_to "$p" "systemctl is-active nginx" 2>/dev/null || true)
  kad=$(ssh_to "$p" "systemctl is-active keepalived" 2>/dev/null || true)
  printf '%-16s %-7s nginx=%-9s keepalived=%s\n' "$p" "$role" "${nginx:-?}" "${kad:-?}"
done
