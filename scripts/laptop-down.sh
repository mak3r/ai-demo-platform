#!/usr/bin/env bash
# Stop k3s on the laptop (does NOT uninstall). LAPTOP_UNINSTALL=1 removes k3s and all cluster data.
source "$(dirname "$0")/../lib/common.sh"
export TARGET=laptop; load_config
require_vars LAPTOP_SSH_HOST
dest="${LAPTOP_SSH_USER:+$LAPTOP_SSH_USER@}$LAPTOP_SSH_HOST"
scp "${SSH_OPTS[@]}" -q -P "${LAPTOP_SSH_PORT:-22}" "$PLATFORM_DIR"/laptop/*.sh "$dest:/tmp/"
if [[ "${LAPTOP_UNINSTALL:-0}" == 1 ]]; then
  warn "uninstalling k3s from $LAPTOP_SSH_HOST: all cluster data will be deleted"
  target_ssh -t "sudo bash /tmp/uninstall-k3s.sh"
  rm -f "$KUBECONFIG_FILE"
  ok "k3s uninstalled (NVIDIA driver untouched)"
else
  target_ssh -t "sudo bash /tmp/stop-k3s.sh"
  ok "laptop k3s stopped; config and data kept. 'make up TARGET=laptop' starts it again"
fi
