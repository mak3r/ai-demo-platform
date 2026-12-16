#!/usr/bin/env bash
# Push the TTL out: make extend HOURS=4  (from now)
source "$(dirname "$0")/../lib/common.sh"
load_config
[[ "$TARGET" == aws ]] || die "extend only applies to TARGET=aws"
hours="${HOURS:-${TTL_HOURS:-8}}"
now=$(date -u +%s)
exp="$(date -u -r $(( now + hours * 3600 )) +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d "@$(( now + hours * 3600 ))" +%Y-%m-%dT%H:%M:%SZ)"
tofu_init
ids="$(tofu_output instance_ids)"
when="${exp/T/ }"; when="${when%Z} UTC"
for ip in $(tofu_output server_public_ip) $(tofu_output agent_public_ips); do
  ssh "${SSH_OPTS[@]}" -o UserKnownHostsFile="$STATE_DIR/known_hosts" -i "$SSH_KEY" "ec2-user@$ip" \
    "sudo sed -i 's/^OnCalendar=.*/OnCalendar=$when/' /etc/systemd/system/aidemo-ttl.timer && sudo systemctl daemon-reload && sudo systemctl restart aidemo-ttl.timer"
done
# shellcheck disable=SC2086
aws ec2 create-tags --resources $ids --tags Key=ExpiresAt,Value="$exp"
echo "$exp" > "$STATE_DIR/expires_at"
ok "nodes now power off at $exp"
