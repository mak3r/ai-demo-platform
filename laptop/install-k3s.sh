#!/usr/bin/env bash
# Runs ON the laptop (openSUSE Tumbleweed + NVIDIA GPU) as root.
# Installs k3s, or upgrades an existing install IN PLACE while preserving its
# configuration (config.yaml, service flags, enabled/disabled state, manifests).
# The NVIDIA driver stays on the host; the GPU Operator runs with driver.enabled=false.
#
#   install-k3s.sh <tls-san> [channel]      channel: stable (default) | latest | v1.36 ...
set -euo pipefail
export PATH="/usr/local/bin:$PATH"   # sudo secure_path omits it; k3s lives there
TLS_SAN="${1:?usage: install-k3s.sh <tls-san> [channel]}"
CHANNEL="${2:-stable}"
CFG=/etc/rancher/k3s/config.yaml
UNIT=/etc/systemd/system/k3s.service
say() { echo "=== [aidemo-laptop] $*"; }

[[ $EUID -eq 0 ]] || { echo "run as root"; exit 1; }
grep -q 'opensuse-tumbleweed' /etc/os-release || say "WARNING: not Tumbleweed; continuing anyway"

say "checking NVIDIA driver"
if ! nvidia-smi --query-gpu=name,driver_version --format=csv,noheader; then
  cat <<'EOT'
NVIDIA driver not working. On Tumbleweed:
  sudo zypper install openSUSE-repos-Tumbleweed-NVIDIA
  sudo zypper install nvidia-open-driver-G06-signed-kmp-default nvidia-compute-utils-G06
  sudo reboot     # enroll the MOK key if Secure Boot prompts
EOT
  exit 1
fi

# Version of the newest release in a channel, e.g. v1.37.3+k3s1
channel_version() {
  curl -fsS -o /dev/null -w '%{redirect_url}' "https://update.k3s.io/v1-release/channels/$1" | sed 's#.*/tag/##'
}
minor() { sed -E 's/^v1\.([0-9]+)\..*/\1/' <<<"$1"; }

wait_ready() {
  say "waiting for node Ready"
  for _ in $(seq 90); do
    grep -q ' Ready' <<<"$(k3s kubectl get nodes --no-headers 2>/dev/null)" && { k3s kubectl get nodes -o wide; return 0; }
    sleep 5
  done
  echo "node not Ready after 7.5 min; check: journalctl -u k3s"; return 1
}

# Firewalld: k3s pods/services must be trusted, API reachable from the workstation.
if systemctl is-active --quiet firewalld; then
  say "firewalld: trusting k3s pod/service CIDRs, opening 6443/tcp"
  firewall-cmd -q --permanent --zone=trusted --add-source=10.42.0.0/16 || true
  firewall-cmd -q --permanent --zone=trusted --add-source=10.43.0.0/16 || true
  firewall-cmd -q --permanent --add-port=6443/tcp || true
  firewall-cmd -q --reload
fi

target="$(channel_version "$CHANNEL")"
[[ "$target" == v1.* ]] || { echo "cannot resolve k3s channel '$CHANNEL'"; exit 1; }

if [[ -x /usr/local/bin/k3s && -f "$UNIT" ]]; then
  # ------------------------------------------------------------ upgrade ---
  current="$(k3s --version | awk 'NR==1{print $3}')"
  say "existing k3s $current, target $target ($CHANNEL)"

  # Preserve the service's current command line exactly (e.g. 'server --write-kubeconfig-mode=644')
  EXEC="$(awk '/^ExecStart=\/usr\/local\/bin\/k3s/{f=1; next} f{ if ($0 !~ /\\$/) {f=0}; gsub(/\\$/,""); gsub(/'"'"'/,""); gsub(/^[ \t]+|[ \t]+$/,""); if (length) printf "%s ", $0 }' "$UNIT")"
  EXEC="${EXEC% }"; [[ -n "$EXEC" ]] || EXEC=server
  was_enabled=false; systemctl is-enabled --quiet k3s && was_enabled=true
  say "preserving service args: '$EXEC' (enabled at boot: $was_enabled)"

  # tls-san for the workstation: add via drop-in only if the existing config lacks it
  if ! grep -rqs -- "$TLS_SAN" "$CFG" /etc/rancher/k3s/config.yaml.d/; then
    mkdir -p /etc/rancher/k3s/config.yaml.d
    printf 'tls-san+:\n  - %s\n' "$TLS_SAN" > /etc/rancher/k3s/config.yaml.d/50-aidemo.yaml
    say "added tls-san $TLS_SAN in config.yaml.d/50-aidemo.yaml (config.yaml untouched)"
  fi

  if [[ "$current" == "$target" ]]; then
    say "already at $target"
  else
    ts="$(date +%Y%m%d-%H%M%S)"
    say "backing up config and datastore to *.bak-$ts"
    systemctl stop k3s || true
    [[ -f "$CFG" ]] && cp -a "$CFG" "$CFG.bak-$ts"
    cp -a "$UNIT" "/root/k3s.service.bak-$ts"
    [[ -d /var/lib/rancher/k3s/server/db ]] && cp -a /var/lib/rancher/k3s/server/db "/var/lib/rancher/k3s/server/db.bak-$ts"

    # Kubernetes supports upgrading one minor version at a time.
    cur_minor="$(minor "$current")"; tgt_minor="$(minor "$target")"
    steps=()
    for ((m = cur_minor + 1; m < tgt_minor; m++)); do steps+=("v1.$m"); done
    steps+=("$CHANNEL")
    for ch in "${steps[@]}"; do
      say "installing k3s from channel $ch ($(channel_version "$ch"))"
      curl -sfL https://get.k3s.io | INSTALL_K3S_CHANNEL="$ch" INSTALL_K3S_EXEC="$EXEC" \
        INSTALL_K3S_SKIP_ENABLE=true sh -
      systemctl restart k3s
      wait_ready
    done
  fi
  $was_enabled && systemctl enable --quiet k3s
  systemctl is-active --quiet k3s || { systemctl start k3s; wait_ready; }
else
  # ------------------------------------------------------- fresh install ---
  say "fresh install of k3s $target"
  mkdir -p /etc/rancher/k3s
  if [[ ! -f "$CFG" ]]; then
    cat > "$CFG" <<EOT
write-kubeconfig-mode: "0644"
tls-san:
  - $TLS_SAN
EOT
  fi
  curl -sfL https://get.k3s.io | INSTALL_K3S_CHANNEL="$CHANNEL" sh -
  wait_ready
fi

say "k3s $(k3s --version | awk 'NR==1{print $3}') running"
