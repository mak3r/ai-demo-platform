#!/usr/bin/env bash
# Baseline NVIDIA GPU Operator install used by every demo that needs GPUs.
# (ai-demo-gpu-operator explains each piece and adds time-slicing, DCGM dashboards, etc.)
#   scripts/gpu-operator.sh install|uninstall|status
source "$(dirname "$0")/../lib/common.sh"
load_config
require_cmds helm kubectl
use_kubeconfig
NS=gpu-operator
VER="${GPU_OPERATOR_VERSION:-v26.7.2}"
DIR="$PLATFORM_DIR/addons/gpu-operator"

# The laptop always uses its host (Tumbleweed) driver.
mode="${GPU_DRIVER_MODE:-operator}"; [[ "$TARGET" == laptop ]] && mode=host

# Precompiled driver images are built per kernel: <branch>-<kernel>-sles<ver>.
# Fail early if SUSE has not published one for a node's kernel yet.
check_precompiled_tags() {
  local branch="${GPU_DRIVER_VERSION:-595}" os="sles${SLES_VERSION:-16.0}" tok kernel tag code
  tok="$(curl -fsS "https://scc.suse.com/api/registry/authorize?service=SUSE%20Linux%20Docker%20Registry&scope=repository:third-party/nvidia/driver:pull" | jq -r .token)" \
    || { warn "could not query registry.suse.com; skipping precompiled tag check"; return 0; }
  for kernel in $(kubectl get nodes -l aidemo/gpu=true -o jsonpath='{.items[*].status.nodeInfo.kernelVersion}' | tr ' ' '\n' | sort -u); do
    tag="$branch-$kernel-$os"
    code="$(curl -s -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $tok" \
      -H 'Accept: application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.docker.distribution.manifest.v2+json' \
      "https://registry.suse.com/v2/third-party/nvidia/driver/manifests/$tag")"
    if [[ "$code" == 200 ]]; then ok "precompiled driver image exists: registry.suse.com/third-party/nvidia/driver:$tag"
    else die "no precompiled driver image '$tag' (HTTP $code). Use another GPU_DRIVER_VERSION, or GPU_DRIVER_MODE=host (make down && make up)"; fi
  done
}

case "${1:-install}" in
install)
  log "installing GPU Operator $VER (driver mode: $mode) on $CLUSTER_NAME-$TARGET"
  [[ "$mode" == operator ]] && check_precompiled_tags
  helm repo add nvidia https://helm.ngc.nvidia.com/nvidia --force-update >/dev/null
  # Clear a release left 'pending-*' by an interrupted install so re-runs work
  st="$(helm status gpu-operator -n "$NS" -o json 2>/dev/null | jq -r '.info.status // empty' || true)"
  if [[ "$st" == pending-* ]]; then
    warn "release gpu-operator is stuck in '$st'; uninstalling it before reinstalling"
    helm uninstall gpu-operator -n "$NS" --wait || true
  fi
  args=(-f "$DIR/values-common.yaml" -f "$DIR/values-driver-$mode.yaml")
  [[ "$mode" == operator ]] && args+=(--set "driver.version=${GPU_DRIVER_VERSION:-595}")
  [[ -n "${GPU_OPERATOR_VALUES:-}" ]] && args+=(-f "$GPU_OPERATOR_VALUES")
  helm upgrade --install gpu-operator nvidia/gpu-operator --version "$VER" \
    --namespace "$NS" --create-namespace --wait --timeout 15m "${args[@]}"
  wait_for 1200 "nvidia.com/gpu allocatable on a node" bash -c \
    "kubectl get nodes -o jsonpath='{.items[*].status.allocatable.nvidia\.com/gpu}' | grep -Eq '[1-9]'"
  kubectl get pods -n "$NS"
  ;;
uninstall)
  helm uninstall gpu-operator -n "$NS" --wait || true
  kubectl delete ns "$NS" --ignore-not-found
  ;;
status)
  kubectl get pods -n "$NS" -o wide
  kubectl get nodes -o custom-columns='NODE:.metadata.name,GPUS:.status.allocatable.nvidia\.com/gpu,PRODUCT:.metadata.labels.nvidia\.com/gpu\.product'
  ;;
*) die "usage: $0 install|uninstall|status";;
esac
