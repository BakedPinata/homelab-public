#!/usr/bin/env bash
# Log where the network breaks, to diagnose outages (2026-12-01 and 12-03: the UX7 hung until power-cycled).
# Checks the switch the UX7 plugs into (up with the UX7 down: the link between them), the UX7 (ping, its web UI, and the MAC answering for its address: another MAC there means an
# IP conflict, none means the UX7 is silent), the NAS (the LAN without the router) and the internet by
# IP (no DNS needed). Writes one line to the journal only when something changes.
# Run every minute by homelab-netprobe.timer (bootstrap-host.sh). Read: journalctl -t netprobe
set -uo pipefail
GW=${GW:-192.168.10.1} NAS=${NAS:-192.168.10.7} SW=${SW:-192.168.10.206}   # SW: the US-8-60W the UX7 plugs into
state=${RUNTIME_DIRECTORY:-/run/homelab-netprobe}/last   # the last state logged

up() { if "$@" >/dev/null 2>&1; then echo up; else echo DOWN; fi; }
internet() { ping -c1 -W3 1.1.1.1 || ping -c1 -W3 8.8.8.8; }

now="ux7-ping=$(up ping -c1 -W2 "$GW") ux7-ui=$(up curl -sk -m5 -o /dev/null "https://$GW")"
now+=" switch=$(up ping -c1 -W2 "$SW") nas=$(up ping -c1 -W2 "$NAS") internet=$(up internet)"
mac=$(ip neigh show "$GW" | grep -o 'lladdr [^ ]*' | cut -d" " -f2)
now+=" ux7-mac=${mac:-none}"
if [[ $now != "$(cat "$state" 2>/dev/null)" ]]; then
  logger -t netprobe "$now"
  echo "$now" > "$state"
fi
