# shellcheck shell=bash
# Shared helpers for ai-demo-platform and every demo repo.
# Usage: source "$PLATFORM_DIR/lib/common.sh"

set -euo pipefail

PLATFORM_DIR="${PLATFORM_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export PLATFORM_DIR

# ---------------------------------------------------------------- logging ---
if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
  C_RED=$'\033[31m'; C_GRN=$'\033[32m'; C_YLW=$'\033[33m'; C_BLU=$'\033[34m'; C_DIM=$'\033[2m'; C_RST=$'\033[0m'
else
  C_RED=; C_GRN=; C_YLW=; C_BLU=; C_DIM=; C_RST=
fi
log()  { printf '%s==>%s %s\n' "$C_BLU" "$C_RST" "$*" >&2; }
ok()   { printf '%s[ok]%s   %s\n' "$C_GRN" "$C_RST" "$*" >&2; }
warn() { printf '%s[warn]%s %s\n' "$C_YLW" "$C_RST" "$*" >&2; }
err()  { printf '%s[fail]%s %s\n' "$C_RED" "$C_RST" "$*" >&2; }
die()  { err "$*"; exit 1; }
dim()  { printf '%s%s%s\n' "$C_DIM" "$*" "$C_RST" >&2; }

# ----------------------------------------------------------------- config ---
# Load KEY=VALUE files without clobbering variables that are already set.
# Precedence: environment / make args  >  .env  >  config.env
_load_env_file() {
  local file="$1" line key val
  [[ -f "$file" ]] || return 0
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%$'\r'}"
    [[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
    [[ "$line" =~ ^[[:space:]]*(export[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*)=(.*)$ ]] || continue
    key="${BASH_REMATCH[2]}"; val="${BASH_REMATCH[3]}"
    if [[ "$val" =~ ^\"(.*)\"[[:space:]]*(#.*)?$ ]]; then val="${BASH_REMATCH[1]}"
    elif [[ "$val" =~ ^\'(.*)\'[[:space:]]*(#.*)?$ ]]; then val="${BASH_REMATCH[1]}"
    else val="${val%%[[:space:]]#*}"; val="${val%"${val##*[![:space:]]}"}"
    fi
    val="${val//\$\{HOME\}/$HOME}"; val="${val//\$HOME/$HOME}"
    if [[ -z "${!key+x}" ]]; then export "$key=$val"; fi
  done < "$file"
}

load_config() {
  # A demo repo may have its own .env / config.env; they win over the platform's.
  local d
  for d in "${DEMO_DIR:-}" "$PLATFORM_DIR"; do
    [[ -n "$d" ]] || continue
    _load_env_file "$d/.env"
  done
  for d in "${DEMO_DIR:-}" "$PLATFORM_DIR"; do
    [[ -n "$d" ]] || continue
    _load_env_file "$d/config.env"
  done
  # Empty-in-environment counts as unset for these
  : "${TARGET:=aws}" "${CLUSTER_NAME:=aidemo}" "${AIDEMO_HOME:=$HOME/.ai-demo}"
  : "${AWS_PROFILE:=default}" "${AWS_REGION:=us-east-1}"
  export TARGET CLUSTER_NAME AIDEMO_HOME AWS_PROFILE AWS_REGION
  export AWS_DEFAULT_REGION="$AWS_REGION" AWS_PAGER=""
  case "$TARGET" in aws|laptop) ;; *) die "TARGET must be aws or laptop (got '$TARGET')";; esac
  STATE_DIR="$AIDEMO_HOME/$CLUSTER_NAME-$TARGET"
  KUBECONFIG_FILE="$STATE_DIR/kubeconfig.yaml"
  SSH_KEY="$AIDEMO_HOME/ssh/id_ed25519"
  export STATE_DIR KUBECONFIG_FILE SSH_KEY
}

require_vars() {
  local v missing=()
  for v in "$@"; do [[ -n "${!v:-}" ]] || missing+=("$v"); done
  ((${#missing[@]} == 0)) || die "missing required config: ${missing[*]} (set in .env or environment)"
}

require_cmds() {
  local c
  for c in "$@"; do command -v "$c" >/dev/null 2>&1 || die "'$c' not found. Run: make prereqs"; done
}

# ------------------------------------------------------------------- misc ---
# wait_for <timeout-seconds> <description> <command...>
wait_for() {
  local timeout="$1" desc="$2"; shift 2
  local start=$SECONDS
  log "waiting for $desc (timeout ${timeout}s)"
  until "$@" >/dev/null 2>&1; do
    (( SECONDS - start >= timeout )) && die "timed out waiting for $desc"
    sleep 5
  done
  ok "$desc ($(( SECONDS - start ))s)"
}

ensure_ssh_key() {
  if [[ ! -f "$SSH_KEY" ]]; then
    mkdir -p "$(dirname "$SSH_KEY")"; chmod 700 "$(dirname "$SSH_KEY")"
    ssh-keygen -q -t ed25519 -N '' -C "ai-demo" -f "$SSH_KEY"
    ok "generated demo ssh key $SSH_KEY"
  fi
}

SSH_OPTS=(-o StrictHostKeyChecking=accept-new -o ConnectTimeout=10 -o ServerAliveInterval=30)

# Run on the target host. AWS: server node via demo key. Laptop: your own ssh config.
target_ssh() {
  if [[ "$TARGET" == aws ]]; then
    local ip; ip="$(tofu_output server_public_ip)"
    ssh "${SSH_OPTS[@]}" -o UserKnownHostsFile="$STATE_DIR/known_hosts" \
      -i "$SSH_KEY" "ec2-user@$ip" "$@"
  else
    require_vars LAPTOP_SSH_HOST
    ssh "${SSH_OPTS[@]}" -p "${LAPTOP_SSH_PORT:-22}" \
      "${LAPTOP_SSH_USER:+$LAPTOP_SSH_USER@}$LAPTOP_SSH_HOST" "$@"
  fi
}

# --------------------------------------------------------------- opentofu ---
TOFU_DIR="$PLATFORM_DIR/tofu/envs/aws"

tofu_init() {
  mkdir -p "$STATE_DIR"
  tofu -chdir="$TOFU_DIR" init -input=false -reconfigure \
    -backend-config="path=$STATE_DIR/terraform.tfstate" >/dev/null
}

tofu_output() {
  tofu -chdir="$TOFU_DIR" output -raw "$1" 2>/dev/null
}

# --------------------------------------------------------------- kubectl ---
use_kubeconfig() {
  [[ -f "$KUBECONFIG_FILE" ]] || die "no kubeconfig at $KUBECONFIG_FILE: run 'make up TARGET=$TARGET' (or 'make kubeconfig')"
  export KUBECONFIG="$KUBECONFIG_FILE"
}

# At least one node Ready? (Clusters may carry extra nodes that come and go,
# e.g. a mock/edge kubelet on the laptop, so do not require all of them.)
cluster_ready() {
  kubectl get nodes --no-headers 2>/dev/null | awk '$2=="Ready"{ok=1} END{exit !ok}'
}

# Human pause for narrated demos. DEMO_AUTO=1 skips the pauses.
pause() {
  [[ "${DEMO_AUTO:-0}" == 1 ]] && return 0
  printf '%s[press enter]%s ' "$C_DIM" "$C_RST" >&2; read -r _ || true
}

# Print then run a command (for narrated demos)
run() {
  printf '%s$ %s%s\n' "$C_GRN" "$*" "$C_RST" >&2
  "$@"
}
