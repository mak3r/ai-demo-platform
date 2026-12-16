#!/usr/bin/env bash
# Uninstall k3s from the laptop (driver untouched).
source "$(dirname "$0")/../lib/common.sh"
export TARGET=laptop; load_config
require_vars LAPTOP_SSH_HOST
dest="${LAPTOP_SSH_USER:+$LAPTOP_SSH_USER@}$LAPTOP_SSH_HOST"
scp "${SSH_OPTS[@]}" -q -P "${LAPTOP_SSH_PORT:-22}" "$PLATFORM_DIR/laptop/uninstall-k3s.sh" "$dest:/tmp/"
target_ssh -t "sudo bash /tmp/uninstall-k3s.sh"
rm -f "$KUBECONFIG_FILE"
ok "laptop cluster removed"
