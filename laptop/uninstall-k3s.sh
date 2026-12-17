#!/usr/bin/env bash
# Runs ON the laptop as root. Removes k3s and all cluster data. The NVIDIA driver stays.
set -euo pipefail
export PATH="/usr/local/bin:$PATH"   # sudo secure_path omits it; k3s lives there
if [[ -x /usr/local/bin/k3s-uninstall.sh ]]; then
  /usr/local/bin/k3s-uninstall.sh
  echo "k3s removed"
else
  echo "k3s not installed"
fi
