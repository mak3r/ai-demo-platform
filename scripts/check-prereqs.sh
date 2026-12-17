#!/usr/bin/env bash
# Check that every prerequisite for ai-demo-platform (and the demo repos) is present.
# Failures for the selected TARGET exit non-zero; everything else is a warning.
# Secret values are never printed, only whether they are set.
source "$(dirname "$0")/../lib/common.sh"
load_config
set +e

FAILS=0; WARNS=0
pass() { ok "$*"; }
fail() { err "$*"; FAILS=$((FAILS+1)); }
soft() { warn "$*"; WARNS=$((WARNS+1)); }
# need <scope> msg : scope is "all", "aws" or "laptop"; fails only if scope applies to TARGET
need() { local scope="$1"; shift; if [[ "$scope" == all || "$scope" == "$TARGET" ]]; then fail "$*"; else soft "$*"; fi; }

# version_ge 1.2.3 1.2  -> true if $1 >= $2
version_ge() { [[ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1)" == "$2" ]]; }

hint() {
  case "$1" in
    tofu)    echo "brew install opentofu  |  https://opentofu.org/docs/intro/install/";;
    kubectl) echo "brew install kubectl   |  https://kubernetes.io/docs/tasks/tools/";;
    helm)    echo "brew install helm      |  https://helm.sh/docs/intro/install/";;
    aws)     echo "brew install awscli    |  https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html";;
    gh)      echo "brew install gh        |  https://cli.github.com/";;
    jq)      echo "brew install jq";;
    curl|git|ssh|ssh-keygen|make) echo "install via your OS package manager (Xcode CLT on macOS)";;
  esac
}

# tool  min-version  scope  version-command
check_tool() {
  local tool="$1" min="$2" scope="$3"; shift 3
  if ! command -v "$tool" >/dev/null 2>&1; then
    need "$scope" "$tool not found (need >= $min). Install: $(hint "$tool")"; return
  fi
  local v; v="$("$@" 2>&1 | grep -Eo '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -1)"
  if [[ -z "$v" ]]; then soft "$tool found but version unknown"; return; fi
  if version_ge "$v" "$min"; then pass "$tool $v (>= $min)"
  else need "$scope" "$tool $v is older than $min. Upgrade: $(hint "$tool")"; fi
}

echo; log "Tools"
check_tool bash       3.2    all    bash --version
check_tool make       3.81   all    make --version
check_tool git        2.30   all    git --version
check_tool curl       7.0    all    curl --version
check_tool ssh        8.0    all    ssh -V
check_tool ssh-keygen 0.0    all    echo 0.0
check_tool jq         1.6    all    jq --version
check_tool kubectl    1.30   all    kubectl version --client
check_tool helm       3.14   all    helm version --short
check_tool tofu       1.8    aws    tofu version
check_tool aws        2.0    aws    aws --version
check_tool gh         2.0    none   gh --version

echo; log "Configuration (TARGET=$TARGET, CLUSTER_NAME=$CLUSTER_NAME)"
if [[ -f "$PLATFORM_DIR/.env" || -f "${DEMO_DIR:-/nonexistent}/.env" ]]; then pass ".env present"
else soft ".env not found: cp .env.example .env and fill it in"; fi
dim "      AWS_PROFILE=$AWS_PROFILE AWS_REGION=$AWS_REGION GPU_INSTANCE_TYPE=${GPU_INSTANCE_TYPE:-} TTL_HOURS=${TTL_HOURS:-}"

secret() { # name scope purpose
  if [[ -n "${!1:-}" ]]; then pass "$1 is set"; else need "$2" "$1 is not set ($3)"; fi
}
secret SCC_REGCODE aws  "SUSE Customer Center code to register SLES BYOS nodes"
secret NGC_API_KEY none "needed for NIM / NVIDIA AI Enterprise demos"
secret HF_TOKEN    none "needed for gated Hugging Face models"

echo; log "AWS"
if command -v aws >/dev/null 2>&1; then
  if ident="$(aws sts get-caller-identity --output json 2>&1)"; then
    pass "AWS credentials OK for profile '$AWS_PROFILE': $(jq -r .Arn <<<"$ident")"
    # G and VT on-demand vCPU quota (g4dn/g5/g6 families)
    q="$(aws service-quotas get-service-quota --service-code ec2 --quota-code L-DB2E81BA \
          --query 'Quota.Value' --output text 2>/dev/null)"
    if [[ -n "$q" && "$q" != None ]]; then
      q="${q%.*}"
      if (( q >= 4 )); then pass "EC2 'Running On-Demand G and VT instances' quota: $q vCPUs"
      else need aws "EC2 G/VT vCPU quota is $q in $AWS_REGION (g6.xlarge needs 4). Request an increase in Service Quotas (code L-DB2E81BA)"; fi
    else soft "could not read EC2 G/VT vCPU quota (needs servicequotas:GetServiceQuota)"; fi
    # SLES BYOS AMIs are AWS Marketplace products: the account must subscribe once (free).
    # A dry-run launch says DryRunOperation if allowed, OptInRequired if not subscribed.
    if ami="$("$PLATFORM_DIR/scripts/resolve-ami.sh" 2>/dev/null)"; then
      # Accounts without a default VPC need an explicit subnet for the dry run
      subnet="$(aws ec2 describe-subnets --query 'Subnets[0].SubnetId' --output text 2>/dev/null)"
      [[ "$subnet" == None ]] && subnet=""
      dry="$(aws ec2 run-instances --dry-run --image-id "$ami" --instance-type "${GPU_INSTANCE_TYPE:-g6.xlarge}" \
             ${subnet:+--subnet-id "$subnet"} 2>&1)"
      if grep -q DryRunOperation <<<"$dry"; then pass "SLES ${SLES_VERSION:-16.0} BYOS AMI $ami launchable (Marketplace subscription OK)"
      elif grep -q OptInRequired <<<"$dry"; then
        url="$(grep -Eo 'https://aws.amazon.com/marketplace/pp\?sku=[A-Za-z0-9]+' <<<"$dry" | head -1)"
        need aws "AWS Marketplace subscription required for the SLES BYOS AMI (free). Open ${url:-the SLES BYOS Marketplace listing} > Continue to Subscribe > Accept Terms"
      elif [[ -z "$subnet" ]]; then soft "no subnet in $AWS_REGION to dry-run the AMI; Marketplace subscription unverified"
      else soft "could not verify the AMI is launchable: $(tail -1 <<<"$dry")"; fi
    else need aws "no SLES ${SLES_VERSION:-16.0} BYOS AMI found in $AWS_REGION"; fi
  else
    if grep -qiE 'sso|token' <<<"$ident"; then
      need aws "AWS credentials invalid for profile '$AWS_PROFILE': SSO session expired? Run: aws sso login --profile $AWS_PROFILE"
    else
      need aws "AWS credentials invalid for profile '$AWS_PROFILE': $(head -1 <<<"$ident")"
    fi
  fi
else need aws "aws cli missing, skipping AWS checks"; fi

echo; log "Laptop"
if [[ -n "${LAPTOP_SSH_HOST:-}" ]]; then
  if out="$(TARGET=laptop target_ssh -o BatchMode=yes 'cat /etc/os-release; nvidia-smi --query-gpu=name,driver_version --format=csv,noheader 2>/dev/null || sudo -n nvidia-smi --query-gpu=name,driver_version --format=csv,noheader' 2>&1)"; then
    pass "ssh ${LAPTOP_SSH_USER:+$LAPTOP_SSH_USER@}$LAPTOP_SSH_HOST works"
    grep -q 'opensuse-tumbleweed' <<<"$out" && pass "laptop runs openSUSE Tumbleweed" || soft "laptop is not Tumbleweed (scripts are tested on Tumbleweed)"
    if gpu="$(grep -iE 'geforce|rtx|nvidia' <<<"$out" | grep ',' | head -1)" && [[ -n "$gpu" ]]; then pass "laptop GPU: $gpu"
    else need laptop "nvidia-smi not working on laptop: install the NVIDIA driver (see laptop/README.md)"; fi
  else
    need laptop "cannot ssh to laptop non-interactively: $(tail -1 <<<"$out")"
  fi
else
  need laptop "LAPTOP_SSH_HOST not set (needed only for TARGET=laptop)"
fi

echo
if (( FAILS > 0 )); then err "$FAILS failed, $WARNS warnings (TARGET=$TARGET)"; exit 1; fi
ok "all required prerequisites present for TARGET=$TARGET ($WARNS warnings)"
