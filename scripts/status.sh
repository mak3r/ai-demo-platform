#!/usr/bin/env bash
# Show every ai-demo instance in the region, its expiry and an on-demand cost estimate.
source "$(dirname "$0")/../lib/common.sh"
load_config
require_cmds aws jq
# Approximate us-east-1 on-demand $/hr (Linux). Edit as needed.
price() { case "$1" in
  g6.xlarge) echo 0.805;; g6.2xlarge) echo 0.978;; g6.4xlarge) echo 1.323;; g6.12xlarge) echo 4.602;;
  g6e.xlarge) echo 1.861;; g5.xlarge) echo 1.006;; g5.12xlarge) echo 5.672;; g4dn.xlarge) echo 0.526;;
  m7i.xlarge) echo 0.202;; c7i.2xlarge) echo 0.357;; *) echo 0;; esac; }
log "ai-demo instances in $AWS_REGION (profile $AWS_PROFILE)"
aws ec2 describe-instances --filters Name=tag:Project,Values=ai-demo \
  Name=instance-state-name,Values=pending,running,stopping,stopped --output json |
jq -r '.Reservations[].Instances[] | [ (.Tags//[]|from_entries|.Name), .InstanceId, .InstanceType, .State.Name,
        (.PublicIpAddress//"-"), .LaunchTime, ((.Tags//[]|from_entries|.ExpiresAt)//"-") ] | @tsv' |
while IFS=$'\t' read -r name id type state ip launch exp; do
  hrs=0
  if [[ "$state" == running ]]; then
    l=$(date -u -j -f '%Y-%m-%dT%H:%M:%S' "${launch%%[.+Z]*}" +%s 2>/dev/null || date -u -d "$launch" +%s)
    hrs=$(( ( $(date -u +%s) - l ) / 3600 ))
  fi
  cost=$(awk -v p="$(price "$type")" -v h="$hrs" 'BEGIN{printf "%.2f", p*h}')
  printf '%-22s %-20s %-12s %-8s %-15s up %3sh ~$%-7s expires %s\n' "$name" "$id" "$type" "$state" "$ip" "$hrs" "$cost" "$exp"
done
echo
dim "Cost is compute only since last start (EBS ~\$0.08/GB-month, EIP \$0.005/hr). Check AWS Cost Explorer for truth."
n=$(aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=ai-demo --query 'length(ResourceTagMappingList)' --output text)
log "$n tagged ai-demo resources remain in $AWS_REGION (VPCs, EIPs, volumes, ...)"
