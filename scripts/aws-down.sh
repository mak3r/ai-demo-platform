#!/usr/bin/env bash
# Destroy everything OpenTofu created for this cluster.
source "$(dirname "$0")/../lib/common.sh"
load_config
require_cmds tofu
[[ -f "$STATE_DIR/terraform.tfstate" ]] || { warn "no state at $STATE_DIR: nothing to destroy (try 'make nuke')"; exit 0; }
log "destroying cluster $CLUSTER_NAME in $AWS_REGION"
EXP="$(cat "$STATE_DIR/expires_at" 2>/dev/null || echo 1970-01-01T00:00:00Z)"
# Variables are required by the config but irrelevant to destroy
export TF_VAR_aws_region="$AWS_REGION" TF_VAR_aws_profile="$AWS_PROFILE" TF_VAR_cluster_name="$CLUSTER_NAME" \
  TF_VAR_admin_cidr="0.0.0.0/32" TF_VAR_ssh_public_key="x" TF_VAR_ami_id="x" TF_VAR_scc_regcode="x" \
  TF_VAR_expires_at="$EXP"
tofu_init
tofu -chdir="$TOFU_DIR" destroy -input=false -auto-approve
rm -f "$KUBECONFIG_FILE" "$STATE_DIR/expires_at" "$STATE_DIR/known_hosts"
ok "destroyed. Verify nothing is left: make status"
