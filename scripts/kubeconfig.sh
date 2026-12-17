#!/usr/bin/env bash
# Fetch the cluster kubeconfig to $AIDEMO_HOME/<cluster>-<target>/kubeconfig.yaml
source "$(dirname "$0")/../lib/common.sh"
load_config
mkdir -p "$STATE_DIR"
if [[ "$TARGET" == aws ]]; then
  tofu_init
  host="$(tofu_output server_public_ip)"; src=/etc/rancher/rke2/rke2.yaml
else
  require_vars LAPTOP_SSH_HOST
  host="$LAPTOP_SSH_HOST"; src=/etc/rancher/k3s/k3s.yaml
fi
target_ssh "sudo cat $src" \
  | sed -E -e "s#server: https://[^:/]+:6443#server: https://$host:6443#" -e "s#: default\$#: $CLUSTER_NAME-$TARGET#" \
  > "$KUBECONFIG_FILE.tmp"
mv "$KUBECONFIG_FILE.tmp" "$KUBECONFIG_FILE"; chmod 600 "$KUBECONFIG_FILE"
ok "kubeconfig: $KUBECONFIG_FILE"
echo "export KUBECONFIG=$KUBECONFIG_FILE"
