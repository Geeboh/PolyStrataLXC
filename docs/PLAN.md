# Pilot scope • 0.1

The table below records the last committed pilot ledger. The operator reports M5 passed and M4 remains open. Reconcile the local evidence and PDF before updating the milestone rows.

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

## Post-M5 optimisation • Planned

A verified live M5 handoff enables this phase even if M4 has an outstanding lifecycle test. Track M4 independently and keep release readiness open until the required evidence exists. These experiments add no pilot gates.

Use the [complete operator prompt](../prompts/05-CODING-AGENT.md), [coding agent research plan](CODING_AGENT.md) and [runtime guide](OPTIMISATION.md). The four runtime passes are part of this sequence. Record sanitised results in the [ledger](EVIDENCE.md#post-m5-optimisation).

| Stage | Work | Decision |
|---|---|---|
| 1 • First patch | Isolate the coding identity, trace all routes and stream an OMP read, edit and test cycle on the retry fixture. | Can the model complete a verified patch and report failures accurately? |
| 2 • OMP efficiency | Diagnose tool grammar, stream assembly, answer limits, edit anchors, targeted retrieval, compaction and helper calls. Trial WEAVE, RATCHET and SPECTRE where available. | Which changes reduce fresh tokens, retries and recovery time per correct patch? |
| 3 • Runtime | Compare gfx1010 tuning, CPU placement, expert residency, plain, staged and always-on KV, BasinKV, prefix reuse, short turns, MTP and DFlash2. | Which configuration reduces time to the first useful action and total task time? |
| 4 • Models | Screen existing assets. Queue matched ISTA and Swift GSQ, higher precision Qwen4 and conditional specialist or small models for separate acquisition. | Which model and effort wins for each task family? |
| 5 • Context and capacity | Test genuine 64K, 128K and 256K inputs progressively, exhaustive retrieval, isolation and short-turn recovery. Consider NVMe only under measured pressure. | Report daily context, largest verified context and sustainable workload share. |
| 6 • Evaluation | Compare independent checks on six synthetic project families, recovery cases, held-out variants and equivalent Luna evidence. | Rank accepted tasks/hour including failures, retries and review. Report human time and unreviewed results separately. |
| 7 • Daily operation | Design limited API routes, pinned startup and rollback, cancellation, queue priority and cache privacy. Trial supervised adoption by task class. | Recommend a profile per class and restore the M5 service. Changes to defaults and deployment require a separate decision. |

Keep automatic routing, new infrastructure, training and hardware purchases deferred. The [runtime-only prompt](../prompts/04-OPTIMISE.md) remains available for a narrower comparison.
