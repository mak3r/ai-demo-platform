# Architecture and design decisions

## Repos
- `ai-demo-platform` (this repo) holds infrastructure, cluster bootstrap and shared bash helpers.
- `demo-*` repos hold one technology each. They pin `PLATFORM_REF` (a git tag) and clone it into `.platform/`.
  Upgrading the platform under a demo is a one-line, reviewable change.

## State and files (`$AIDEMO_HOME`, default `~/.ai-demo`)
```
~/.ai-demo/
  ssh/id_ed25519(.pub)            demo-only SSH key (AWS key pair)
  aidemo-aws/terraform.tfstate     OpenTofu state, local backend, per CLUSTER_NAME
  aidemo-aws/kubeconfig.yaml
  aidemo-aws/expires_at
  aidemo-laptop/kubeconfig.yaml
```
State lives outside the repos. Every demo repo (each with its own `.platform/` clone) therefore manages
the **same** cluster when `CLUSTER_NAME` matches. Set a different `CLUSTER_NAME` to run demos side by side.

## AWS node bootstrap (`bootstrap/sles-node.sh.tftpl`)
1. TTL systemd timer (`aidemo-ttl.timer`) that powers off at `ExpiresAt`
2. `suseconnect -r $SCC_REGCODE`
3. `zypper update` (new kernel)
4. Host-mode only: NVIDIA open driver `nvidia-open-driver-G06-signed-kmp-default` and
   `nvidia-compute-utils-G06` (repo `https://download.nvidia.com/suse/sle16/`)
5. RKE2 via `get.rke2.io` (uses RPMs on SLES 16 and pulls in `rke2-selinux`). Config sets `tls-san`
   to the Elastic IP, node labels `aidemo/gpu=true`, and `selinux: true` when SELinux is enforcing
6. Reboot. RKE2 starts on boot with the new kernel.

## GPU driver strategy
| Mode | Where the driver comes from | Operator values |
|------|-----------------------------|-----------------|
| `operator` (AWS default) | `registry.suse.com/third-party/nvidia/driver:<branch>-<kernel>-sles16.0`, precompiled and signed by SUSE | `driver.repository`, `usePrecompiled: true`, `version: 595` |
| `host` (laptop, AWS fallback) | zypper packages on the host | `driver.enabled: false` |

Precompiled images exist per kernel. `scripts/gpu-operator.sh` checks that the image for every GPU
node's kernel exists before installing. After a kernel update with no matching image yet, choose
another `GPU_DRIVER_VERSION` or use `GPU_DRIVER_MODE=host`.

Branch availability (Dec 2026): SLES 16.0 kernels have 595, 610, 615 and 620. SLES 16.1 kernels have 615 and 620.
The L4 (Ada) works with all of them.

## Networking
One public subnet. Nodes get public IPs, and the server gets an Elastic IP so the kubeconfig and TLS SAN survive
a stop/start. The security group allows all traffic between nodes. It allows 22, 6443 and 30000-32767 only from the admin /32.
Demos expose UIs as NodePorts or with `kubectl port-forward`.

## References
- RKE2 GPU Operator add-on: https://docs.rke2.io/add-ons/gpu_operators
- NVIDIA partner-validated RKE2: https://docs.nvidia.com/datacenter/cloud-native/partner-validated/latest/suse-rke2.html
- SUSE AI GPU Operator install: https://documentation.suse.com/suse-ai/1.0/html/NVIDIA-Operator-installation/index.html
- SUSE PINT image API: https://susepubliccloudinfo.suse.com/v1/amazon/us-east-1/images/active.json
