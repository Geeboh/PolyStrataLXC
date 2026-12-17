# Pilot scope • 0.1

| Milestone | Outcome | Status |
|---|---|---|
| M0 | Bootstrap scripts and local simulations | Complete |
| M1 | Provision, verify Australia/Hobart, pair OMP and inspect GPU | Next |
| M2 | Verify Linux HIP and Qwen4 UD-IQ4_XS chat | Pending |
| M3 | Test Cloudroom and optional Turbo Brilliance variants | Pending |
| M4 | Restricted LAN API, service recovery and lifecycle evidence | Pending |
| M5 | Connect OMP on agentic and verify an actual model request | Pending |

The approved guest has 16 logical CPUs, 96 GiB RAM, no swap and 320 GiB of NVMe-backed storage. Follow the [five-model comparison](MODELS.md) at M3 for short and 32K workloads. Turbo Brilliance IQ4_XS, Q4_K_M and Q6_K are optional comparisons. Keep the final live OMP request at M5.

The objective is usable local Qwen4 on the existing RX 5700 XT 8 GiB and EPYC 7302. Keep OMP on agentic. No additional hardware. The standard PolyStrata baseline isolates backend failures from Cloudroom file compatibility. Distinguish Vulkan fallback results. Windows throughput is contextual evidence only. No minimum speed is required.

Defer large-context experiments above 32K, concurrent users, dashboards, automatic routing, training, other engines and performance work beyond the pilot. Basalt's NVIDIA Blackwell dependency excludes it here. Update the status column as work progresses. The first incomplete milestone drives the PDF marker.
