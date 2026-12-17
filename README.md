# ai-demo-platform

GPU-ready Kubernetes clusters, up and down with one command, for a series of
**AI inference demos**. The base is open source and SUSE: **SLES 16 + RKE2** on AWS, **openSUSE Tumbleweed + k3s**
on a laptop, provisioned with **OpenTofu** and driven by **make + bash**.

This repo is the foundation. Each technology has its own demo repo that pins a
tag of this one:

| # | Repo | What it teaches | Status |
|---|------|-----------------|--------|
| 0 | **ai-demo-platform** | GPU nodes, RKE2/k3s, cost-safe lifecycle | ✅ |
| 1 | [ai-demo-gpu-operator](https://github.com/mak3r/ai-demo-gpu-operator) | NVIDIA GPU Operator: driver, toolkit, device plugin, GFD, DCGM, time-slicing | ✅ |
| 2 | [ai-demo-triton](https://github.com/mak3r/ai-demo-triton) | Triton Inference Server: dynamic batching (Act 2), perf_analyzer, backends | ✅ lessons 1–3 (laptop + L4); more planned |
| 3 | ai-demo-ollama | Ollama + Open WebUI on Kubernetes | planned |
| 4 | ai-demo-vllm | vLLM OpenAI-compatible serving, continuous batching, benchmarks | planned |
| 5 | ai-demo-kserve | KServe InferenceService, canary, autoscaling | planned |
| 6 | ai-demo-nim | NVIDIA NIM / NVIDIA AI Enterprise | planned |
| 7 | ai-demo-suse-ai | SUSE AI: Rancher, Ollama, Open WebUI, Milvus, observability | planned |
| 8 | ai-demo-openvino | Intel OpenVINO Model Server on CPU | planned |
| 9 | ai-demo-rocm / ai-demo-gaudi | AMD ROCm, Intel Gaudi (non-AWS hardware) | later |

**Training material:** every demo is also split into short standalone lessons (a 2–4 min video segment plus a
one-command lab). See the [curriculum](docs/curriculum.md).

---

## Prerequisites

Run **`make prereqs`** at any time. It checks the items below, never prints
secret values, and exits non-zero if something the selected `TARGET` needs is
missing.

### Workstation tools

| Tool | Min version | Needed for | Install (macOS) |
|------|-------------|------------|-----------------|
| bash | 3.2 | everything | built in |
| make | 3.81 | everything | Xcode CLT |
| git | 2.30 | everything | Xcode CLT |
| curl, ssh, ssh-keygen | any recent | everything | built in |
| jq | 1.6 | everything | `brew install jq` |
| kubectl | 1.30 | everything | `brew install kubectl` |
| helm | 3.14 (v4 OK) | everything | `brew install helm` |
| OpenTofu (`tofu`) | 1.8 | TARGET=aws | `brew install opentofu` |
| AWS CLI | 2.x | TARGET=aws | `brew install awscli` |
| gh | 2.x | optional (publishing repos) | `brew install gh` |
| shellcheck | any | optional (`make lint`) | `brew install shellcheck` |

Linux workstations work too: install the same tools with your package manager.

### Accounts and credentials

| Item | Needed for | Where it goes |
|------|-----------|---------------|
| AWS account + CLI profile (SSO or keys) | TARGET=aws | `AWS_PROFILE` / `AWS_REGION` in `.env` (defaults `default` / `us-east-1`) |
| EC2 quota for **G and VT on-demand vCPUs** ≥ 4 (g6.xlarge), ≥ 48 for g6.12xlarge | TARGET=aws | Service Quotas, code `L-DB2E81BA` (checked by `make prereqs`) |
| **SUSE Customer Center** registration code for SLES | TARGET=aws (BYOS images) | `SCC_REGCODE` in `.env` |
| **AWS Marketplace subscription** to *SUSE Linux Enterprise Server 16 BYOS* (free, once per account) | TARGET=aws | `make prereqs` prints the subscribe link if missing |
| NVIDIA NGC API key | NIM / NVAIE demos | `NGC_API_KEY` in `.env` |
| Hugging Face token | gated models (Llama, …) | `HF_TOKEN` in `.env` |

IAM: the profile needs EC2 (instances, VPC, EIP, key pairs, security groups),
`sts:GetCallerIdentity`, and optionally `budgets:*`,
`servicequotas:GetServiceQuota`, `tag:GetResources`. For a personal lab account,
`PowerUserAccess` is the simple choice.

Credentials rotate often, so **nothing hard-codes them**. After rotating, just
run `aws sso login --profile <p>` (or update keys) and `make config` to confirm.

### Laptop (TARGET=laptop)

- openSUSE **Tumbleweed** with an NVIDIA GPU, and `nvidia-smi` working on the host
  (see [laptop/README.md](laptop/README.md))
- SSH from your workstation with key auth, and a user that can `sudo`
- `LAPTOP_SSH_HOST` (and optionally `LAPTOP_SSH_USER`, `LAPTOP_SSH_PORT`) in `.env`

---

## Quick start

```bash
git clone git@github.com:mak3r/ai-demo-platform.git && cd ai-demo-platform
cp .env.example .env        # fill in SCC_REGCODE etc.
aws sso login               # if you use SSO
make prereqs                # everything green?

make up                     # AWS: VPC + g6.xlarge SLES 16 + RKE2 (~10-15 min)
export KUBECONFIG=~/.ai-demo/aidemo-aws/kubeconfig.yaml
kubectl get nodes
make gpu-operator           # baseline NVIDIA GPU Operator
make ssh                    # shell on the node (kubectl works there too)

make status                 # what is running, how long, ~cost, expiry
make extend HOURS=24        # demo running long? push the auto-poweroff out
make down                   # destroy everything
```

Laptop:

```bash
make up TARGET=laptop       # installs, upgrades or starts k3s over ssh, fetches kubeconfig
make gpu-operator TARGET=laptop
make down TARGET=laptop     # stops k3s and its pods (stays installed, data kept)
make laptop-uninstall       # removes k3s and all cluster data (driver untouched)
```

`make help` lists every target.

## Configuration

Precedence: **environment / `make VAR=value`** > **`.env`** (yours, gitignored) > **`config.env`** (defaults, committed).

| Variable | Default | Meaning |
|----------|---------|---------|
| `TARGET` | `aws` | `aws` or `laptop` |
| `CLUSTER_NAME` | `aidemo` | Lets demo repos share one cluster, or use separate ones |
| `AIDEMO_HOME` | `~/.ai-demo` | Kubeconfigs, demo SSH key, OpenTofu state |
| `AWS_PROFILE` / `AWS_REGION` | `default` / `us-east-1` | |
| `GPU_INSTANCE_TYPE` | `g6.xlarge` | 1× L4 24 GB (~$0.80/h). `g6.12xlarge` = 4× L4 |
| `GPU_AGENT_COUNT` | `0` | 0 = single node; N = extra GPU agent nodes |
| `SERVER_INSTANCE_TYPE` | (same as GPU) | e.g. `m7i.xlarge` for a CPU-only control plane |
| `SLES_VERSION` | `16.0` | AMI resolved from SUSE's public image API (PINT) |
| `AMI_ID` | (resolved) | Pin a specific AMI |
| `TTL_HOURS` | `8` | Nodes **power off** after this (stop, not terminate) |
| `GPU_DRIVER_MODE` | `operator` | `operator`: SUSE precompiled driver container; `host`: zypper driver on the node |
| `GPU_OPERATOR_VERSION` | `v26.7.2` | Helm chart version |
| `GPU_DRIVER_VERSION` | `595` | Driver branch for precompiled images (must exist for the node kernel) |
| `BUDGET_USD` / `BUDGET_EMAIL` | `100` / empty | Monthly AWS Budget alert (created only if email set) |

## Architecture

```
 workstation (make + bash)                         AWS us-east-1
 ┌────────────────────────┐   tofu apply   ┌──────────────────────────────────────┐
 │ make up / down / status├───────────────►│ VPC 10.100.0.0/16, 1 public subnet   │
 │ ~/.ai-demo/            │                │ SG: 22, 6443, 30000-32767 ← your /32 │
 │   aidemo-aws/          │   ssh/6443     │ ┌──────────────────────────────────┐ │
 │     terraform.tfstate  ├───────────────►│ │ g6.xlarge  SLES 16 BYOS (EIP)    │ │
 │     kubeconfig.yaml    │                │ │  cloud-init: SCC register, update,│ │
 │   ssh/id_ed25519       │                │ │  RKE2 server, TTL timer, reboot  │ │
 └──────────┬─────────────┘                │ └──────────────────────────────────┘ │
            │ ssh + sudo                   │  (+ N GPU agents if GPU_AGENT_COUNT) │
            ▼                              └──────────────────────────────────────┘
 laptop: Tumbleweed + RTX 4060 + host driver + k3s
```

More detail: [docs/architecture.md](docs/architecture.md).

## Cost safety

- Every AWS resource is tagged `Project=ai-demo`, `Cluster=…`, `Demo=…` and `ExpiresAt=…`.
- A systemd timer on each node **powers it off** at `ExpiresAt`, so the instance stops and
  only EBS plus the EIP keep billing (~$0.60/day). Run `make start` to resume, and
  `make extend HOURS=n` to push the poweroff time out.
- `make status` shows uptime and estimated spend for every ai-demo instance in the region.
- `make down` destroys the cluster. `make nuke` is a last resort that deletes **everything**
  tagged `Project=ai-demo` in the region, even without OpenTofu state.
- Set `BUDGET_EMAIL` to get an AWS Budget alert.

## Using this from a demo repo

Demo repos fetch a pinned tag into `.platform/` and call into it:

```make
PLATFORM_REF  ?= v0.1.0
PLATFORM_DIR  := .platform
$(PLATFORM_DIR):
	git clone -q --depth 1 --branch $(PLATFORM_REF) https://github.com/mak3r/ai-demo-platform.git $@
platform-up: $(PLATFORM_DIR)
	$(MAKE) -C $(PLATFORM_DIR) up
```

Scripts `source .platform/lib/common.sh` for `load_config`, `use_kubeconfig`,
`wait_for`, `run` (prints the command, then runs it) and `pause` (narrated demos; `DEMO_AUTO=1` skips pauses).

## Security notes

- The SSH, API and NodePort ranges are only reachable from your public IP, which is detected at `make up`.
  If your IP changes, re-run `make up`, which updates the security group in place.
- User-data contains the SCC code and the RKE2 join token. IMDS hop limit 1 keeps pods from reading it.
  Anyone with `ec2:DescribeInstanceAttribute` in the account can still read it.
- Demo clusters are for learning. They are not hardened for production.

## License

Apache-2.0
