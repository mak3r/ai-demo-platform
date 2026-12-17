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

4. **Keep it awake on AC power.** When nobody is logged in to the desktop, the GNOME *login screen*
   applies its own power policy and suspends after ~20 min idle, even on AC. Your user's GNOME setting
   doesn't apply there. To disable that on AC only (battery and lid behavior unchanged):
   ```bash
   sudo mkdir -p /etc/dconf/profile /etc/dconf/db/gdm.d
   printf 'user-db:user\nsystem-db:gdm\nfile-db:/usr/share/gdm/greeter-dconf-defaults\n' | sudo tee /etc/dconf/profile/gdm
   printf "[org/gnome/settings-daemon/plugins/power]\nsleep-inactive-ac-type='nothing'\n" | sudo tee /etc/dconf/db/gdm.d/90-aidemo-no-ac-suspend
   sudo dconf update
   # and for your own desktop session:
   gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-ac-type 'nothing'
   ```
   Check what suspended it last time: `sudo journalctl -b | grep -E 'suspend requested|PM: suspend'`.

## What `make up TARGET=laptop` does

1. Copies `install-k3s.sh` and `uninstall-k3s.sh` to `/tmp` on the laptop.
2. Runs `install-k3s.sh` with sudo. The script checks `nvidia-smi`, backs up any existing
   `/etc/rancher/k3s/config.yaml`, writes a config with `tls-san` set to the laptop hostname, and
   installs or updates k3s. It enables SELinux support when SELinux is enforcing.
3. Fetches `/etc/rancher/k3s/k3s.yaml` to `~/.ai-demo/aidemo-laptop/kubeconfig.yaml`.

The GPU Operator then runs with `driver.enabled=false`, because the driver is on the host. The operator
installs the NVIDIA container toolkit and configures k3s's containerd itself.

## Existing k3s installs are preserved

If k3s is already installed, `make up TARGET=laptop` upgrades it **in place**:
- `config.yaml`, the service's command-line flags, its enabled/disabled-at-boot state, and any
  manifests stay as they are. The config and the datastore are backed up to `*.bak-<timestamp>` first.
- It upgrades one minor version at a time (e.g. 1.34 → 1.35 → 1.36 → 1.37), as Kubernetes requires.
- If the existing config lacks the workstation's tls-san, it is added as a drop-in
  (`config.yaml.d/50-aidemo.yaml`), never by editing `config.yaml`.
- Firewalld: trusts 10.42.0.0/16 and 10.43.0.0/16 (pods/services) and opens 6443/tcp.

`make down TARGET=laptop` only **stops** k3s and its pod containers (`k3s-killall.sh`), which frees the
GPU. `make laptop-uninstall` removes k3s entirely.

## VMs (qemu/libvirt)

Extra CPU-only k3s agents can run as VMs for multi-node scheduling demos. GPU passthrough
from a laptop dGPU is unreliable (Optimus/MUX), so this setup doesn't use it.
