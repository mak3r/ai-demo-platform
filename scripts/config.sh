#!/usr/bin/env bash
# Show the effective configuration (secrets masked) and verify AWS identity.
source "$(dirname "$0")/../lib/common.sh"
load_config
mask() { [[ -n "${!1:-}" ]] && echo "<set>" || echo "<unset>"; }
cat <<EOT
TARGET              $TARGET
CLUSTER_NAME        $CLUSTER_NAME
AIDEMO_HOME         $AIDEMO_HOME
STATE_DIR           $STATE_DIR
AWS_PROFILE         $AWS_PROFILE
AWS_REGION          $AWS_REGION
GPU_INSTANCE_TYPE   ${GPU_INSTANCE_TYPE:-}
GPU_AGENT_COUNT     ${GPU_AGENT_COUNT:-0}
SLES_VERSION        ${SLES_VERSION:-}
TTL_HOURS           ${TTL_HOURS:-}
GPU_DRIVER_MODE     ${GPU_DRIVER_MODE:-}
GPU_OPERATOR_VER    ${GPU_OPERATOR_VERSION:-}
LAPTOP_SSH          ${LAPTOP_SSH_USER:+$LAPTOP_SSH_USER@}${LAPTOP_SSH_HOST:-<unset>}
SCC_REGCODE         $(mask SCC_REGCODE)
NGC_API_KEY         $(mask NGC_API_KEY)
HF_TOKEN            $(mask HF_TOKEN)
EOT
if [[ "$TARGET" == aws ]]; then
  echo
  if id=$(aws sts get-caller-identity --query Arn --output text 2>&1); then ok "AWS identity: $id"
  else err "AWS credentials not valid for profile $AWS_PROFILE. Try: aws sso login --profile $AWS_PROFILE"; exit 1; fi
fi
