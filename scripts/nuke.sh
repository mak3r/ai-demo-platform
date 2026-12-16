#!/usr/bin/env bash
# Last-resort cleanup: delete EVERY resource tagged Project=ai-demo in $AWS_REGION,
# whether or not OpenTofu state exists. Prefer 'make down'.
source "$(dirname "$0")/../lib/common.sh"
load_config
require_cmds aws jq
# shellcheck disable=SC2054  # commas are part of the AWS filter syntax
F=(--filters Name=tag:Project,Values=ai-demo)
ids=$(aws ec2 describe-instances "${F[@]}" Name=instance-state-name,Values=pending,running,stopping,stopped --query 'Reservations[].Instances[].InstanceId' --output text)
eips=$(aws ec2 describe-addresses "${F[@]}" --query 'Addresses[].AllocationId' --output text)
vpcs=$(aws ec2 describe-vpcs "${F[@]}" --query 'Vpcs[].VpcId' --output text)
keys=$(aws ec2 describe-key-pairs "${F[@]}" --query 'KeyPairs[].KeyName' --output text)
vols=$(aws ec2 describe-volumes "${F[@]}" Name=status,Values=available --query 'Volumes[].VolumeId' --output text)
buds=$(aws budgets describe-budgets --account-id "$(aws sts get-caller-identity --query Account --output text)" --query "Budgets[?ends_with(BudgetName,'-ai-demo')].BudgetName" --output text 2>/dev/null || true)
echo "Region $AWS_REGION, profile $AWS_PROFILE. Will delete:"
echo "  instances: ${ids:-none}"; echo "  eips: ${eips:-none}"; echo "  vpcs: ${vpcs:-none}"
echo "  key pairs: ${keys:-none}"; echo "  detached volumes: ${vols:-none}"; echo "  budgets: ${buds:-none}"
if [[ "${FORCE:-0}" != 1 ]]; then read -r -p "Type 'nuke' to continue: " a; [[ "$a" == nuke ]] || die "aborted"; fi
set +e
if [[ -n "$ids" ]]; then aws ec2 terminate-instances --instance-ids $ids >/dev/null; aws ec2 wait instance-terminated --instance-ids $ids; ok "instances terminated"; fi
for a in $eips; do aws ec2 release-address --allocation-id "$a" && ok "released $a"; done
for v in $vols; do aws ec2 delete-volume --volume-id "$v" && ok "deleted $v"; done
for k in $keys; do aws ec2 delete-key-pair --key-name "$k" && ok "deleted key $k"; done
for vpc in $vpcs; do
  for sg in $(aws ec2 describe-security-groups --filters Name=vpc-id,Values="$vpc" --query "SecurityGroups[?GroupName!='default'].GroupId" --output text); do
    aws ec2 delete-security-group --group-id "$sg"; done
  for igw in $(aws ec2 describe-internet-gateways --filters Name=attachment.vpc-id,Values="$vpc" --query 'InternetGateways[].InternetGatewayId' --output text); do
    aws ec2 detach-internet-gateway --internet-gateway-id "$igw" --vpc-id "$vpc"; aws ec2 delete-internet-gateway --internet-gateway-id "$igw"; done
  for sn in $(aws ec2 describe-subnets --filters Name=vpc-id,Values="$vpc" --query 'Subnets[].SubnetId' --output text); do
    aws ec2 delete-subnet --subnet-id "$sn"; done
  for rt in $(aws ec2 describe-route-tables --filters Name=vpc-id,Values="$vpc" --query 'RouteTables[?Associations[0].Main!=`true`].RouteTableId' --output text); do
    aws ec2 delete-route-table --route-table-id "$rt"; done
  aws ec2 delete-vpc --vpc-id "$vpc" && ok "deleted $vpc"
done
acct=$(aws sts get-caller-identity --query Account --output text)
for b in $buds; do aws budgets delete-budget --account-id "$acct" --budget-name "$b" && ok "deleted budget $b"; done
warn "OpenTofu state under $AIDEMO_HOME may now be stale; remove it with: rm -rf $AIDEMO_HOME/*-aws"
