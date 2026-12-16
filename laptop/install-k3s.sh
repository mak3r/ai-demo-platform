#!/usr/bin/env bash
# Runs ON the laptop (openSUSE Tumbleweed + NVIDIA GPU) as root.
# Installs/updates k3s as a single-node cluster ready for the NVIDIA GPU Operator.
# The NVIDIA driver stays on the host (Tumbleweed packages); the GPU Operator
# then runs with driver.enabled=false and manages the container toolkit.
set -euo pipefail
TLS_SAN="${1:?usage: install-k3s.sh <tls-san> [channel]}"
CHANNEL="${2:-stable}"
say() { echo "=== [aidemo-laptop] $*"; }

[[ $EUID -eq 0 ]] || { echo "run as root"; exit 1; }
grep -q 'opensuse-tumbleweed' /etc/os-release || say "WARNING: not Tumbleweed; continuing anyway"

say "checking NVIDIA driver"
if ! nvidia-smi --query-gpu=name,driver_version --format=csv,noheader; then
  cat <<'EOT'
NVIDIA driver not working. On Tumbleweed:
  sudo zypper install openSUSE-repos-Tumbleweed-NVIDIA   # adds the NVIDIA repo
  sudo zypper install-new-recommends --repo repo-non-free # or: nvidia-open-driver-G06-signed-kmp-default nvidia-compute-utils-G06
  sudo reboot
(Secure Boot: enroll the MOK key when prompted on reboot.)
EOT
  exit 1
fi

if [[ -x /usr/local/bin/k3s ]] && systemctl is-active --quiet k3s; then
  say "k3s already running: $(k3s --version | head -1)"
  if ! grep -q "$TLS_SAN" /etc/rancher/k3s/config.yaml 2>/dev/null; then
    say "adding tls-san $TLS_SAN"
  else
    exit 0
  fi
fi

say "writing /etc/rancher/k3s/config.yaml"
mkdir -p /etc/rancher/k3s
if [[ -f /etc/rancher/k3s/config.yaml ]]; then
  cp /etc/rancher/k3s/config.yaml "/etc/rancher/k3s/config.yaml.bak.$(date +%s)"
  say "backed up existing config.yaml"
fi
cat > /etc/rancher/k3s/config.yaml <<EOT
write-kubeconfig-mode: "0644"
tls-san:
  - $TLS_SAN
node-label:
  - aidemo/cluster=laptop
  - aidemo/gpu=true
EOT
if [[ "$(getenforce 2>/dev/null || echo Disabled)" == Enforcing ]]; then
  echo 'selinux: true' >> /etc/rancher/k3s/config.yaml
fi

say "installing k3s ($CHANNEL)"
curl -sfL https://get.k3s.io | INSTALL_K3S_CHANNEL="$CHANNEL" sh -

say "waiting for node Ready"
for _ in $(seq 60); do
  grep -q ' Ready' <<<"$(k3s kubectl get nodes --no-headers 2>/dev/null)" && break; sleep 5
done
k3s kubectl get nodes -o wide
