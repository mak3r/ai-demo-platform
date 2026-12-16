# Laptop target: openSUSE Tumbleweed + NVIDIA GPU + k3s

The laptop is a free, always-available, single-node GPU cluster. An RTX 4060 laptop
GPU has **8 GB VRAM**, so use small or quantized models (≤ 7B at 4-bit) in the demos.

## One-time host setup (on the laptop)

1. **NVIDIA driver** (open kernel modules, signed for Secure Boot):
   ```bash
   sudo zypper install openSUSE-repos-Tumbleweed-NVIDIA
   sudo zypper install nvidia-open-driver-G06-signed-kmp-default nvidia-compute-utils-G06
   sudo reboot              # enroll the MOK key if Secure Boot prompts
   nvidia-smi               # must list the GPU
   ```
   On hybrid-graphics (Optimus) laptops, the dGPU can be in power-saving mode, but CUDA still works.
2. **SSH**: `sudo systemctl enable --now sshd`, then add your workstation key to
   `~/.ssh/authorized_keys` and open the firewall: `sudo firewall-cmd --permanent --add-service=ssh && sudo firewall-cmd --reload`
3. **Kubernetes API from the workstation**: `sudo firewall-cmd --permanent --add-port=6443/tcp && sudo firewall-cmd --reload`
   (Otherwise, use an SSH tunnel: `ssh -L 6443:localhost:6443 laptop`, and point the kubeconfig at 127.0.0.1.)

## What `make up TARGET=laptop` does

1. Copies `install-k3s.sh` and `uninstall-k3s.sh` to `/tmp` on the laptop.
2. Runs `install-k3s.sh` with sudo. The script checks `nvidia-smi`, backs up any existing
   `/etc/rancher/k3s/config.yaml`, writes a config with `tls-san` set to the laptop hostname, and
   installs or updates k3s. It enables SELinux support when SELinux is enforcing.
3. Fetches `/etc/rancher/k3s/k3s.yaml` to `~/.ai-demo/aidemo-laptop/kubeconfig.yaml`.

The GPU Operator then runs with `driver.enabled=false`, because the driver is on the host. The operator
installs the NVIDIA container toolkit and configures k3s's containerd itself.

## VMs (qemu/libvirt)

Extra CPU-only k3s agents can run as VMs for multi-node scheduling demos. GPU passthrough
from a laptop dGPU is unreliable (Optimus/MUX), so this setup doesn't use it.
