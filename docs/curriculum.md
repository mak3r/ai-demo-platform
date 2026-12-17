# Curriculum: AI inference on SUSE + NVIDIA

Short, standalone trainings. Each one is a **2–4 minute video** (architecture diagram plus talk track)
and a **one-command lab**. Lessons live in the repo that contains their lab.

| Module | Lesson | Repo | Status |
|--------|--------|------|--------|
| Foundations | 0 · [The lab environment](lessons/00-lab-environment.md) | ai-demo-platform | ✅ |
| GPU Operator | 1 · The GPU software stack and the operator | [ai-demo-gpu-operator](https://github.com/mak3r/ai-demo-gpu-operator/tree/main/docs/lessons) | ✅ |
| | 2 · Hardware discovery: NFD and GFD | ai-demo-gpu-operator | ✅ |
| | 3 · Drivers and CDI | ai-demo-gpu-operator | ✅ |
| | 4 · GPU telemetry | ai-demo-gpu-operator | ✅ |
| | 5 · Sharing a GPU: time-slicing, MPS, MIG | ai-demo-gpu-operator | ✅ |
| | 6 · **Act 1**: four clients, one GPU | ai-demo-gpu-operator | ✅ (verified on the laptop and the L4) |
| Triton | 1 · Triton in three minutes | [ai-demo-triton](https://github.com/mak3r/ai-demo-triton/tree/main/docs/lessons) | ✅ |
| | 2 · **Act 2**: four clients, one Triton server (spec below) | ai-demo-triton | ✅ (verified on the laptop and the L4) |
| | 3 · Finding the knee: a concurrency sweep | ai-demo-triton | ✅ |
| | … TensorRT plans, instance groups, ensembles, an LLM backend | ai-demo-triton | planned |
| Ollama, vLLM, KServe, NIM, SUSE AI, OpenVINO | see the roadmap in the [README](../README.md) | | planned |

---

## Act 2 spec: four clients, one Triton server (dynamic batching)

> This was the design. The built and measured version is
> [ai-demo-triton lesson 2](https://github.com/mak3r/ai-demo-triton/blob/main/docs/lessons/02-act2-dynamic-batching.md).
> It differs in three ways: the backend is ONNX Runtime with **TensorRT** (the CUDA provider re-tunes on
> every batch-size change); "batching off" is `max_batch_size: 1` (auto-complete adds a batcher otherwise);
> and with 4 synchronous clients the average batch is about 2, so the big gains appear in the sweep (lesson 3).

### What changes from Act 1
| | Act 1 | Act 2 |
|---|---|---|
| Servers | 4 Triton pods, one per client | **1** Triton pod |
| Model copies in GPU memory | 4 | **1** |
| GPU sharing | time-slicing ×4 | none needed (1 pod, 1 GPU) |
| Batching | off | **dynamic batching** (`max_queue_delay_microseconds`, `preferred_batch_size`) |
| Clients and model (ResNet-50) | same | **same** |
| Measurements | req/s, p50/p95 latency, GPU util, FB used | **same**, plus Triton queue/compute time and batch-size histogram |

### Architecture (video)
```mermaid
flowchart LR
  subgraph clients["Same 4 clients as Act 1"]
    c1["client 1"]; c2["client 2"]; c3["client 3"]; c4["client 4"]
  end
  c1 & c2 & c3 & c4 --> q["Triton request queue"]
  subgraph triton["1 Triton server, 1 GPU (no time-slicing)"]
    q -- "dynamic batcher<br/>waits ≤ max_queue_delay<br/>to form a batch" --> m["ResNet-50<br/>ONE copy"]
  end
  triton --> g["Grafana: GPU util + memory (DCGM)<br/>+ Triton queue time, batch size"]
```

### Lab phases
1. **Batching off:** 1 server, 4 clients. Throughput ≈ Act 1, but with ¼ of the memory. *Lesson: consolidation alone saves memory.*
2. **Batching on (good settings):** throughput rises by several times, and latency stays acceptable. *Lesson: batching fills the GPU.*
3. **Batches too small** (`preferred_batch_size: [1,2]`, tiny delay): throughput falls back, with per-batch overhead dominating.
4. **Waiting too long** (large `max_queue_delay`): batches get bigger and p95 latency gets worse, most visibly at low load (1 client).
5. **Sweep:** `perf_analyzer --concurrency-range 1:16` draws the throughput–latency curve. Find the "knee" and pick settings.
6. **Before/after table:** read `results/act1-<target>.csv`, print Act 1 vs Act 2 side by side.

### Talk track outline (~3 min)
- (0:00) Recap Act 1's problem in one sentence: 4 copies, 1 GPU's worth of work.
- (0:20) Show the diagram changes: one server, one model copy, a queue, the dynamic batcher.
- (1:00) "A GPU is much faster doing 8 images at once than 8 images one at a time": the batching intuition.
- (1:40) The tuning tension: a bigger batch means more throughput, and waiting longer to form it means more latency.
- (2:30) The headline number from the table, then a tease: "LLMs batch differently, with *continuous* batching." → vLLM.
