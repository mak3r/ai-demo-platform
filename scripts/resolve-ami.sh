#!/usr/bin/env bash
# Print the newest active SLES BYOS x86_64 AMI for $SLES_VERSION in $AWS_REGION,
# using SUSE's Public Cloud Information Tracker (PINT) API. AMI_ID overrides.
source "$(dirname "$0")/../lib/common.sh"
load_config
if [[ -n "${AMI_ID:-}" ]]; then echo "$AMI_ID"; exit 0; fi
ver="${SLES_VERSION:-16.0}"; ver="${ver//./-}"
url="https://susepubliccloudinfo.suse.com/v1/amazon/$AWS_REGION/images/active.json"
ami="$(curl -fsSL "$url" | jq -r --arg re "^suse-sles-$ver-byos-v[0-9]+-hvm-ssd-x86_64$" \
  '[.images[] | select(.name|test($re))] | sort_by(.publishedon) | last | .id // empty')"
[[ -n "$ami" ]] || die "no active SLES $SLES_VERSION BYOS AMI in $AWS_REGION (check $url, or set AMI_ID)"
echo "$ami"
