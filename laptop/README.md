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
   (`gsd-power` running as `gdm-greeter`) suspends the machine after ~20 min idle, even on AC. Its dconf
   settings are read only when it starts, so changing them doesn't help until a reboot. The reliable fix
   is at the OS level: a block-mode **logind sleep inhibitor** that is held only while the AC adapter is online.
   ```bash
   sudo tee /etc/systemd/system/aidemo-ac-inhibit.service <<'EOF'
   [Unit]
   Description=ai-demo: block idle suspend while on AC power
   ConditionACPower=true
   [Service]
   ExecStart=/usr/bin/systemd-inhibit --what=sleep:idle --mode=block --who=ai-demo --why="GPU demo node on AC power" /usr/bin/sleep infinity
   [Install]
   WantedBy=multi-user.target
   EOF
   sudo tee /etc/udev/rules.d/99-aidemo-ac-inhibit.rules <<'EOF'
   SUBSYSTEM=="power_supply", ATTR{type}=="Mains", ATTR{online}=="1", RUN+="/usr/bin/systemctl --no-block start aidemo-ac-inhibit.service"
   SUBSYSTEM=="power_supply", ATTR{type}=="Mains", ATTR{online}=="0", RUN+="/usr/bin/systemctl --no-block stop aidemo-ac-inhibit.service"
   EOF
   sudo udevadm control --reload && sudo systemctl daemon-reload
   sudo systemctl enable --now aidemo-ac-inhibit.service
   systemd-inhibit --list | grep ai-demo     # expect: sleep:idle ... block
   ```
   On battery the inhibitor is released, so normal power saving applies. To undo:
   `sudo systemctl disable --now aidemo-ac-inhibit` and delete the two files.
   Find what suspended it last time: `sudo journalctl -b | grep -E 'suspend requested|PM: suspend'`.

   Optionally, also set the login screen's own policy (it takes effect after the next reboot or GDM restart):
   ```bash
   sudo mkdir -p /etc/dconf/profile /etc/dconf/db/gdm.d
   printf 'user-db:user\nsystem-db:gdm\nfile-db:/usr/share/gdm/greeter-dconf-defaults\n' | sudo tee /etc/dconf/profile/gdm
   printf "[org/gnome/settings-daemon/plugins/power]\nsleep-inactive-ac-type='nothing'\n" | sudo tee /etc/dconf/db/gdm.d/90-aidemo-no-ac-suspend
   sudo dconf update
   ```

## Remote access via Tailscale (optional)

On the home LAN the workstation reaches the laptop directly. To work with it from anywhere, put both
machines on the same [Tailscale](https://tailscale.com) tailnet (the free personal plan is enough).
Tailscale connects out from each machine, so there is no router port forwarding.

1. **On the laptop**: install it, start it at boot, and join the tailnet:
   ```bash
   sudo zypper install tailscale
   sudo systemctl enable --now tailscaled
   sudo tailscale up          # prints a login URL: open it in any browser and sign in
   tailscale status           # the laptop is listed with a 100.x.y.z address
   ```
2. **On the workstation**: install the Tailscale app and sign in with the **same** account
   (with an SSO login such as Google, sign in through that provider in the browser; Tailscale has no password of its own).
   On macOS, `brew install --cask tailscale` runs an installer that needs your **Mac** admin password,
   so run it in a normal terminal. Then open the app, approve the network extension, and choose *Log in*.
3. **In the tailnet admin console**: open *Machines*, then the laptop's menu, then **Disable key expiry**.
   Otherwise the laptop has to be logged in again (in person) after about 180 days.
4. **Point the platform at the laptop's tailnet name.** In `.env` (gitignored, so the tailnet name stays out of git):
   ```bash
   LAPTOP_SSH_HOST=<laptop-hostname>.<tailnet>.ts.net     # MagicDNS name, from `tailscale status` or the admin console
   ```
5. **Add that name to the k3s certificate**, so `kubectl` doesn't fail certificate verification.
   `make up TARGET=laptop` adds `LAPTOP_SSH_HOST` as a tls-san when it is missing, but it also
   upgrades k3s. To change only the certificate, add a drop-in on the laptop and restart k3s
   (running pods are not affected):
   ```bash
   printf 'tls-san+:\n  - <laptop-hostname>.<tailnet>.ts.net\n  - <tailscale-ip>\n' \
     | sudo tee /etc/rancher/k3s/config.yaml.d/60-tailscale.yaml
   sudo systemctl restart k3s
   ```
   Then, on the workstation: `make kubeconfig TARGET=laptop`. The kubeconfig's `server:` now uses the tailnet name.
6. **Check it**:
   ```bash
   export KUBECONFIG=~/.ai-demo/aidemo-laptop/kubeconfig.yaml
   kubectl get nodes
   echo | openssl s_client -connect <laptop-hostname>.<tailnet>.ts.net:6443 2>/dev/null \
     | openssl x509 -noout -ext subjectAltName          # lists the tailnet name and IP
   ```

**Firewall:** `tailscale0` isn't assigned a firewalld zone, so it uses the default zone (`public`), where
steps 2 and 3 of the host setup already opened SSH and 6443. Any other port you serve, such as Ollama's
11434, must be opened there too.

**Power:** the sleep inhibitor (step 4 of the host setup) only works on AC power. A laptop on battery can
suspend and drop off the tailnet, so keep it plugged in when you work remotely.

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
