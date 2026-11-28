#!/usr/bin/env bash
# Stops nginx on the current MASTER, waits for the other proxy to take the VIP, then restores nginx.
source "$(dirname "$0")/common.sh"
master=""; other=""
for p in "${PROXIES_PUB[@]}"; do
  if holds_vip "$p"; then master="$p"; else other="$p"; fi
done
[[ -n "$master" && -n "$other" ]] || { echo "Could not find exactly one MASTER. Run: make status"; exit 1; }

echo "MASTER is $master. Stopping nginx there..."
ssh_to "$master" "sudo systemctl stop nginx"
start=$(date +%s)
until holds_vip "$other"; do
  (( $(date +%s) - start > 60 )) && { echo "Timeout: $other never took the VIP"; break; }
  sleep 1
done
echo "$other holds the VIP after $(( $(date +%s) - start ))s"
sleep 3
"$(dirname "$0")/test.sh" 4 || true

echo "Starting nginx again on $master (it will take the VIP back: higher priority)..."
ssh_to "$master" "sudo systemctl start nginx"
sleep 8
"$(dirname "$0")/status.sh"
