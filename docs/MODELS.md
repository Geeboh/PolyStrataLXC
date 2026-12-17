# Qwen4 model selection for the RX 5700 XT

The pilot uses a single Radeon RX 5700 XT (8 GiB, gfx1010) and EPYC 7302. The guest has 16 logical CPUs, 96 GiB RAM, zero swap and a 320 GiB NVMe-backed root disk. Keep only one active model. These limits allow room for host-resident experts and several on-disk candidates. They do not establish speed or compatibility.

## Five candidates

| Candidate | Role | First run |
|---|---|---|
| [Unsloth UD-IQ4_XS](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF) | PolyStrata HIP baseline | Start at 8K, then measure 32K |
| [Cloudroom 4-bit Q4_K](https://huggingface.co/davidondrej/Qwen4-35B-A3B-Cloudroom-GGUF) | General chat with a modified refusal profile | Check embedded per-layer embeddings and template handling |
| Turbo Brilliance IQ4_XS | Speed comparison | Compare against the standard IQ4_XS run |
| Turbo Brilliance Q4_K_M | Balanced alternative | Compare answer quality and memory with Cloudroom |
| Turbo Brilliance Q6_K | Preferred candidate for testing OMP tool calls | Try first among the optional models at 32K |

Use the working baseline to establish M2. The three Turbo Brilliance comparisons belong to M3 once local inference works. They are optional and never block M4 or M5. Record skips with reasons. Always return to the last working model before handoff. Do not change OMP defaults or automatically download all variants.

## DavidAU Turbo Brilliance V2.0 200x

[BF16 source and instructions](https://huggingface.co/DavidAU/Qwen4-35B-A3B-Turbo-Brilliance-V2.0-200x) · [NEO GGUF model card](https://huggingface.co/DavidAU/Qwen4-35B-A3B-Turbo-Brilliance-V2.0-200x-NEO-GGUF) · [Actual files](https://huggingface.co/DavidAU/Qwen4-35B-A3B-Turbo-Brilliance-V2.0-200x-NEO-GGUF/tree/main)

The author describes selectable reasoning levels, specialised prompting modes, agent features, an interactive help prompt, swappable NGRAM embeddings and multi-token prediction (MTP). Treat “200x” as a product name. No measured 200-fold gain is claimed here. Verify the loaded template, accepted tool syntax and MTP tensors for each file and runtime. A successful load alone cannot demonstrate these features.

Published split-file sizes as checked 17 December 2026, rounded decimal GB. The first shard includes core weights. The second contains the NGRAM embedding table. Neither number predicts VRAM consumption.

| Quantisation | Core GB | NGRAM GB | Total GB |
|---|---:|---:|---:|
| GSQ-RCO IQ2_S | 13.4 | 21.8 | 35.2 |
| GSQ-RCO Q2_K_XL | 14.5 | 21.8 | 36.3 |
| GSQ-RCO IQ3_XXS | 15.5 | 21.8 | 37.3 |
| GSQ-RCO IQ3_S | 16.6 | 21.8 | 38.4 |
| IQ4_XS | 19.7 | 11.5 | 31.2 |
| Q4_K_M | 22.0 | 14.1 | 36.1 |
| Q5_K_M | 25.7 | 14.1 | 39.8 |
| Q6_K | 29.5 | 14.1 | 43.6 |
| Q8_0 | 38.2 | 21.8 | 60.0 |

The three selected Turbo Brilliance pairs total about 110.9 GB (103.3 GiB) before caches. Check df before each download and allow for Ubuntu, Cloudroom, the baseline, a rollback copy and temporary files. Download only the chosen pair from one pinned revision. Keep both shards side by side with their original names and verify hashes against the file metadata. For Q6_K the pair is

```text
Qwen4-35B-A3B-TBrill-2.0-200x-Q6_K-00001-of-00002.gguf
Qwen4-35B-A3B-TBrill-2.0-200x-Q6_K-00002-of-00002.gguf
```

For IQ4_XS or Q4_K_M substitute that label in both names. The listing also contains a unified Q4_K_M. Do not mix the unified file and shards. Keep default embedding pairings during comparisons. Alternative NGRAM files change the memory and quality comparison.

### Runtime checks

1. Inspect the installed PolyStrata revision for custom Qwen4 GGUF import, split tensors, embedded chat template and tool support. The baseline installer selects Unsloth. Do not overwrite that profile. Confirm the running model ID and GPU allocations.
2. If unsupported, use the [Vulkan procedure](OPERATIONS.md#cloudroom-fallback) with a current llama-server. Substitute `-m /absolute/path/to/the-first-shard.gguf` for Cloudroom's `-hf` argument. Confirm both shards loaded, keep per-layer embeddings host-side, and check CPU expert placement. Record this as a separate runtime result. Keep tests on loopback.
3. The author recommends at least 32K context and Q6 or Q8 for tool calling. Try 32,768 context, medium or high reasoning and temperature 0.6–0.7 if supported. Suggested sampling includes top-k 64, top-p 0.95, min-p 0.05 and repetition penalty 1.0. Record actual applied settings. Try the author's standalone help prompt in a fresh, tool-free chat only. Keep custom modes off for the initial OMP comparison.
4. Separate cold-prompt measurements from repeated prompts. The author suggests disabling caching. Record cache state and drafting status. Compare like-for-like with identical prompt, context, sampling and output budget. Leave contexts above 32K for later.

## Compare useful work

Use synthetic fixtures in a disposable directory. No production tools, secrets or writes to other projects. Repeat each task three times after warm-up. Preserve failures and retries.

| Probe | Evidence |
|---|---|
| Short chat and long prompt | First-token latency, engine prefill and decode t/s, end-to-end t/s, peak RAM and VRAM |
| Structured output | Parse JSON and validate required keys, values and absence of extra prose |
| Tool selection | Expose a mock read-only lookup, check name, arguments, valid JSON, returned value and unnecessary calls |
| Instructions and retention | Place a unique synthetic fact early in a 32K-budget prompt, then ask for it under a strict output constraint |
| Code generation and edit | Request a small pure function and a boundary fix, run identical local tests and check unrelated files stay unchanged |
| Efficiency | Count reasoning tokens where reported, output tokens, retries, successful tasks and total elapsed seconds |

Report successful tasks divided by wall time including retries. Separate invalid tool calls and incorrect answers from slow correct ones. Prefer the model that reliably completes work. Q6_K is a hypothesis. Only claim OMP compatibility after the live request in [M5](../prompts/03-OMP.md). If a model is chat-only, say so.

## After the model comparison

Reuse these probes in the [post-M5 runtime comparison](OPTIMISATION.md). Keep the GGUF and template fixed across profiles. Q8 and Q4 in that comparison describe attention cache precision, independent of the weight quantisation chosen here.
