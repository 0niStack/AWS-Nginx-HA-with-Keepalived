#!/usr/bin/env bash
# Sends requests to the VIP and shows which proxy and which backend answered.
source "$(dirname "$0")/common.sh"
N="${1:-6}"
fetch='curl -si --max-time 4 http://TARGET/ | grep -iE "^(x-proxy|x-backend):" | tr -d "\r" | paste -sd" "'
if [[ -n "$VIP_PUBLIC" ]]; then
  echo "Testing http://$VIP_PUBLIC/ from this machine"
  for _ in $(seq "$N"); do eval "${fetch/TARGET/$VIP_PUBLIC}" || echo "no answer"; sleep 1; done
else
  echo "Testing http://$VIP_PRIVATE/ from backend1 (private VIP, inside the VPC)"
  for _ in $(seq "$N"); do ssh_to "${BACKENDS_PUB[0]}" "${fetch/TARGET/$VIP_PRIVATE}" || echo "no answer"; sleep 1; done
fi
