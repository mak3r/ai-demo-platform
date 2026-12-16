#!/usr/bin/env bash
# Start stopped instances (after a TTL poweroff) and give them a fresh TTL.
source "$(dirname "$0")/../lib/common.sh"
load_config
tofu_init
ids="$(tofu_output instance_ids)"
# shellcheck disable=SC2086
aws ec2 start-instances --instance-ids $ids >/dev/null
# shellcheck disable=SC2086
aws ec2 wait instance-running --instance-ids $ids
wait_for 600 "ssh" target_ssh -o BatchMode=yes true
"$PLATFORM_DIR/scripts/extend.sh"
use_kubeconfig
wait_for 600 "nodes Ready" cluster_ready
kubectl get nodes
