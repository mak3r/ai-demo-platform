#!/usr/bin/env bash
# Runs ON the laptop as root. Stops k3s and every pod container (frees GPU/CPU/RAM)
# without uninstalling: config, cluster data and images stay. 'make up TARGET=laptop'
# starts it again. Note 'systemctl stop k3s' alone leaves pod containers running,
# so we use k3s-killall.sh, which only stops processes and cleans up network state.
set -euo pipefail
export PATH="/usr/local/bin:$PATH"
if ! command -v k3s >/dev/null; then echo "k3s not installed"; exit 0; fi
systemctl stop k3s 2>/dev/null || true
if [[ -x /usr/local/bin/k3s-killall.sh ]]; then /usr/local/bin/k3s-killall.sh >/dev/null 2>&1 || true; fi
echo "k3s stopped (enabled at boot: $(systemctl is-enabled k3s 2>/dev/null || echo unknown))"
