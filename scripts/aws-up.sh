#!/usr/bin/env bash
# Create (or update) the AWS cluster with OpenTofu, wait for RKE2, fetch kubeconfig.
source "$(dirname "$0")/../lib/common.sh"
load_config
require_cmds tofu aws jq curl ssh
require_vars SCC_REGCODE

ensure_ssh_key
mkdir -p "$STATE_DIR"

# Keep an existing future expiry, otherwise now + TTL_HOURS
expires_file="$STATE_DIR/expires_at"
now=$(date -u +%s)
if [[ -f "$expires_file" ]] && exp_epoch=$(date -u -j -f '%Y-%m-%dT%H:%M:%SZ' "$(cat "$expires_file")" +%s 2>/dev/null || date -u -d "$(cat "$expires_file")" +%s 2>/dev/null) && (( exp_epoch > now )); then
  EXPIRES_AT="$(cat "$expires_file")"
else
  EXPIRES_AT="$(date -u -r $(( now + ${TTL_HOURS:-8} * 3600 )) +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d "@$(( now + ${TTL_HOURS:-8} * 3600 ))" +%Y-%m-%dT%H:%M:%SZ)"
  echo "$EXPIRES_AT" > "$expires_file"
fi

SSH_PUB="$(cat "$SSH_KEY.pub")"
MY_IP="$(curl -fsS https://checkip.amazonaws.com | tr -d '[:space:]')"
AMI="$("$PLATFORM_DIR/scripts/resolve-ami.sh")"
log "cluster=$CLUSTER_NAME region=$AWS_REGION profile=$AWS_PROFILE type=${GPU_INSTANCE_TYPE} agents=${GPU_AGENT_COUNT:-0}"
log "ami=$AMI admin_ip=$MY_IP expires=$EXPIRES_AT driver_mode=${GPU_DRIVER_MODE:-operator}"

export TF_VAR_aws_region="$AWS_REGION" TF_VAR_aws_profile="$AWS_PROFILE" \
  TF_VAR_cluster_name="$CLUSTER_NAME" TF_VAR_demo="${DEMO_NAME:-platform}" \
  TF_VAR_admin_cidr="$MY_IP/32" TF_VAR_ssh_public_key="$SSH_PUB" \
  TF_VAR_ami_id="$AMI" TF_VAR_gpu_instance_type="${GPU_INSTANCE_TYPE:-g6.xlarge}" \
  TF_VAR_server_instance_type="${SERVER_INSTANCE_TYPE:-}" TF_VAR_gpu_agent_count="${GPU_AGENT_COUNT:-0}" \
  TF_VAR_root_volume_gb="${ROOT_VOLUME_GB:-200}" TF_VAR_scc_regcode="$SCC_REGCODE" \
  TF_VAR_scc_email="${SCC_EMAIL:-}" TF_VAR_rke2_channel="${RKE2_CHANNEL:-stable}" \
  TF_VAR_gpu_driver_mode="${GPU_DRIVER_MODE:-operator}" TF_VAR_expires_at="$EXPIRES_AT" \
  TF_VAR_budget_usd="${BUDGET_USD:-100}" TF_VAR_budget_email="${BUDGET_EMAIL:-}"

tofu_init

# GPU capacity varies by AZ. Try the configured AZ (or the one already in state),
# then every other AZ that offers the instance type, on InsufficientInstanceCapacity.
current_az="$(tofu -chdir="$TOFU_DIR" state show module.network.aws_subnet.public 2>/dev/null | awk -F'"' '/availability_zone *=/{print $2; exit}' || true)"
offered="$(aws ec2 describe-instance-type-offerings --location-type availability-zone \
  --filters Name=instance-type,Values="${GPU_INSTANCE_TYPE:-g6.xlarge}" \
  --query 'InstanceTypeOfferings[].Location' --output text | tr '\t' '\n' | sort)"
[[ -n "$offered" ]] || die "${GPU_INSTANCE_TYPE:-g6.xlarge} is not offered in any AZ of $AWS_REGION"
if [[ -n "${AVAILABILITY_ZONE:-}" ]]; then azs="$AVAILABILITY_ZONE"
else azs="$(printf '%s\n' "$current_az" $offered | awk 'NF && !seen[$0]++')"; fi

applied=0
for az in $azs; do
  log "apply in $az"
  if tofu -chdir="$TOFU_DIR" apply -input=false -auto-approve -var "availability_zone=$az" 2>&1 | tee "$STATE_DIR/last-apply.log"; then
    grep -q 'Apply complete' "$STATE_DIR/last-apply.log" && { applied=1; break; }
  fi
  if grep -q InsufficientInstanceCapacity "$STATE_DIR/last-apply.log"; then
    warn "no ${GPU_INSTANCE_TYPE:-g6.xlarge} capacity in $az, trying the next AZ"; continue
  fi
  die "tofu apply failed (see $STATE_DIR/last-apply.log)"
done
(( applied )) || die "no AZ in $AWS_REGION had capacity for ${GPU_INSTANCE_TYPE:-g6.xlarge}; try later or another GPU_INSTANCE_TYPE"

IP="$(tofu_output server_public_ip)"
ok "server at $IP"

wait_for 600 "ssh on $IP" target_ssh -o BatchMode=yes true
wait_for 1800 "bootstrap + reboot + RKE2 server" target_ssh -o BatchMode=yes \
  'test -f /var/lib/aidemo/bootstrap-done && systemctl is-active --quiet rke2-server && test -r /etc/rancher/rke2/rke2.yaml'

"$PLATFORM_DIR/scripts/kubeconfig.sh"
use_kubeconfig
want=$(( 1 + ${GPU_AGENT_COUNT:-0} ))
wait_for 900 "$want node(s) Ready" bash -c "[[ \$(kubectl get nodes --no-headers 2>/dev/null | awk '\$2==\"Ready\"' | wc -l) -ge $want ]]"
kubectl get nodes -o wide
ok "cluster up. export KUBECONFIG=$KUBECONFIG_FILE"
