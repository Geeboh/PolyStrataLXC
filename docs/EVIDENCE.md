# Evidence ledger

17 Dec 2026 • Local only. Mocked OMP provider registration, rollback on timeout and removal passed with a temporary home. Shell parsing, ephemeral Ed25519 generation and reuse, mocked SSH trust failures, fake API timing parser and simulated PVE plan, occupied ID, interrupted setup and resume. Hobart winter +1000 and summer +1100 checked against local tzdata. No live CT or inference result yet.

## Local run record

Keep raw output under evidence/local/ on agentic, outside commits. For each run note Hobart date with numeric offset, upstream commit, model filename and SHA-256, HIP or Vulkan build, GPU memory, cgroup RAM, threads, prompt length, context limit, KV format, draft settings, first-token latency if measured, prompt t/s, decode t/s, end-to-end t/s, peak memory and correctness. Record one warm-up and median of three matching requests. The included benchmark repeats a short prompt and may benefit from caching. It measures wall time including prompt processing. Do not label it decode throughput. Check the answer separately.

## References

- [PolyStrata AMD notes](https://github.com/simplexai-labs/PolyStrata/blob/main/docs/AMD_HIP.md) identify Linux gfx1010 as untried in the relevant entry.
- [Upstream releases](https://github.com/simplexai-labs/PolyStrata/releases) list Linux RDNA1 assets. Availability varies by release.
- [Qwen4 settings and measurements](https://github.com/simplexai-labs/PolyStrata/blob/main/docs/models/qwen4.md) report 41.6 generated tokens/s at 6K and 40.1 at 30K on Windows with drafting. Single runs, different host.
- [Cloudroom](https://huggingface.co/davidondrej/Qwen4-35B-A3B-Cloudroom-GGUF) and [llama.cpp](https://github.com/ggml-org/llama.cpp/blob/master/docs/build.md) document the alternative.
- [Proxmox pct](https://pve.proxmox.com/pve-docs/pct.1.html) and [template management](https://pve.proxmox.com/pve-docs/pveam.1.html) cover the host commands.

Local sizing regression • The simulated Proxmox CLI received 16 cores, 98,304 MiB, zero swap and a 320 GiB root disk. The mock rejected 335,544,319 KiB free and accepted 335,544,320 KiB. Resume after allocation succeeded without creating another guest. No real storage or GPU was used.

For [the five-model comparison](MODELS.md), record one row per actual run. Leave unsupported metrics blank and explain skipped candidates. Use a separate row for each runtime.

| Model and digest | Runtime | Context | Prefill / decode t/s | Valid tool calls | Tasks passed / tried | Retries | Reasoning tokens | Total seconds | Tasks/s |
|---|---|---:|---|---|---|---|---|---|---|

## Post-M5 optimisation

Planned. No local results recorded. Keep raw trials in evidence/local/ and link sanitised summaries by run ID to the local run record above. Separate cold, warm and alternating conversations. Record actual input length separately from configured capacity.

| Run / profile | Input / limit | First token ms | Prefill / decode t/s | Peak VRAM / RAM GiB | GPU / host experts | Cache hits or reused tokens |
|---|---|---:|---|---|---|---|

| Run | Valid calls / attempts | Facts recalled / tested | Tasks passed / planned | Retries | Wall seconds | Tasks/min | Decision or skip reason |
|---|---|---|---|---:|---:|---:|---|

Include effective flags, kernel selection, draft acceptance if exposed, memory pressure, disk reads and any failures. Mark unavailable counters as unknown. Record the restored M5 model and successful OMP probe separately from the recommendation.
