#!/usr/bin/env bash
# Install k3s on the laptop over ssh and fetch its kubeconfig. Prompts for sudo on the laptop.
source "$(dirname "$0")/../lib/common.sh"
export TARGET=laptop; load_config
require_vars LAPTOP_SSH_HOST
dest="${LAPTOP_SSH_USER:+$LAPTOP_SSH_USER@}$LAPTOP_SSH_HOST"
log "copying laptop scripts to $dest"
scp "${SSH_OPTS[@]}" -q -P "${LAPTOP_SSH_PORT:-22}" "$PLATFORM_DIR"/laptop/*.sh "$dest:/tmp/"
target_ssh -t "sudo bash /tmp/install-k3s.sh '$LAPTOP_SSH_HOST' '${K3S_CHANNEL:-stable}'"
"$PLATFORM_DIR/scripts/kubeconfig.sh"
use_kubeconfig
wait_for 300 "laptop node Ready" cluster_ready
kubectl get nodes -o wide
ok "laptop cluster up. export KUBECONFIG=$KUBECONFIG_FILE"
