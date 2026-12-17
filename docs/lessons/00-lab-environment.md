# Lesson 0: The lab environment

**Video** ~3 min · **Lab** ~15 min (AWS) / ~5 min (laptop) · `make up`

## Learning objectives
- Describe the two lab targets and when to use each
- Bring a GPU-ready Kubernetes cluster up and down with one command
- Use the cost-safety tools: TTL poweroff, status, extend, down, nuke

## Video

### Architecture
```mermaid
flowchart LR
  ws["Workstation<br/>make + bash + OpenTofu"] -- "tofu apply" --> aws
  ws -- "ssh + sudo" --> lap
  subgraph aws["AWS (TARGET=aws)"]
    vpc["VPC + SG (your IP only)"] --> n["g6.xlarge · NVIDIA L4 24GB<br/>SLES 16 BYOS + RKE2<br/>Elastic IP · TTL poweroff timer"]
  end
  subgraph lap["Laptop (TARGET=laptop)"]
    k["openSUSE Tumbleweed + k3s<br/>RTX 4060 8GB · host NVIDIA driver"]
  end
  ws -. "kubeconfig in ~/.ai-demo/" .-> n & k
```

### Talk track
1. **(0:00)** "Every demo in this series runs on one of two GPU clusters, and both build with one command."
2. **(0:20) AWS:** OpenTofu creates a network locked to your IP and one GPU node. Cloud-init registers SLES
   with SCC, installs RKE2 (SUSE's enterprise Kubernetes), and reboots into the latest kernel.
3. **(1:10) Laptop:** the same experience on hardware you own. It uses k3s (lightweight Kubernetes)
   and the Tumbleweed NVIDIA driver, and costs nothing.
4. **(1:40) Cost safety:** every resource is tagged. Nodes **power themselves off** at a deadline,
   `make status` shows the running cost, and `make down` removes everything.
5. **(2:30)** "Same commands, same demos, either target. Change one variable: `TARGET=laptop`."

## Lab
```bash
make prereqs                 # what's missing? (never prints secrets)
make up                      # or: make up TARGET=laptop
export KUBECONFIG=~/.ai-demo/aidemo-aws/kubeconfig.yaml
kubectl get nodes -o wide
make status                  # AWS: uptime, cost so far, expiry
make extend HOURS=4          # AWS: push the poweroff time out
make down                    # AWS: destroy; laptop: stop k3s (stays installed)
```

## What to observe
- `make status`: the `ExpiresAt` tag and the cost estimate
- `kubectl get nodes -o wide`: OS image `SUSE Linux Enterprise Server 16.0` with kernel `*-default`, or Tumbleweed
- The node has **no** `nvidia.com/gpu` yet. That's Lesson 1.

## Knowledge check
1. What happens to the instance at `ExpiresAt`, and what still costs money afterwards?
2. Why does the AWS server use an Elastic IP?

<details><summary>Answers</summary>

1. It powers off (EC2 *stop*). The EBS volume and the Elastic IP still bill until `make down`.
2. So the kubeconfig and the API server's TLS certificate stay valid across stop/start.
</details>
