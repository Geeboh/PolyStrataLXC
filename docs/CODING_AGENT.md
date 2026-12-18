# Daily coding agent research plan

18 December 2026 • Post-M5 experiments for the single Radeon. Use [the operator runbook](../prompts/05-CODING-AGENT.md) and [runtime controls](OPTIMISATION.md). The live operator handoff supersedes historical pilot status. Verify every setting on the installed versions. Measurements from other machines are hypotheses for this deployment.

## 01 / Capacity and routing

Use OMP on agentic to edit and run tools. Give the active coding task priority on one warm local slot. Keep Luna available by explicit choice. Select workloads by task class. To estimate serial inference hours, divide fresh prompt tokens by measured prefill tokens/s, add generated tokens divided by decode tokens/s and divide the sum by 3,600. Recalculate with 1% of reused tokens lost, then add queueing, retries, auxiliary calls, loads, tool and review time. Compare with available hours and the share of accepted work completed locally. Measure actual reuse after each change. Keep workload history private.

## 02 / What to change first

| Priority after M5 | Change | What would justify keeping it |
|---|---|---|
| 1. Real coding | Capture one streamed OMP task from failing test to reviewed diff. Record client and server retries separately. | The same model can choose tools, handle their results, patch the correct code and verify a fix. |
| 2. Less work per turn | Use targeted reads, concise test results, stable tools and a larger answer allowance where needed. | Fewer fresh input tokens and retries per accepted patch, with equivalent correctness. |
| 3. Faster follow-ups | Compare plain Q8, staged Q8 and the existing always-on block cache. Measure short increments. | A shorter wait after an edit or test under a realistic conversation history. |
| 4. Better model | Compare stock and Swift GSQ at equal precision and effort. Add a higher-precision control for difficult tasks. | More correct tasks per hour and fewer interventions, including failures. |
| 5. Daily operation | Isolate the coding account, preserve the deployed model across restarts and give foreground work priority. | Normal work survives interruption and recovery with the expected model, permissions and routing. |

### What the current checks actually prove

- [The connector](https://github.com/Geeboh/PolyStrataLXC/blob/fd184dc58e39a1a0d4696d2f989d5d823f67ea51/scripts/connect-omp.py) declares `maxTokens=2048` and accepts 8,192, 16,384 or 32,768 context. Its automatic OMP check requests `PSX_OK` with tools disabled. [The handoff](https://github.com/Geeboh/PolyStrataLXC/blob/fd184dc58e39a1a0d4696d2f989d5d823f67ea51/prompts/03-OMP.md) also calls for a harmless read before claiming tool support. Keep both checks.
- [The short benchmark](https://github.com/Geeboh/PolyStrataLXC/blob/fd184dc58e39a1a0d4696d2f989d5d823f67ea51/scripts/benchmark.py) times the same prime-number prompt four times and checks for a visible answer. It cannot distinguish prompt reuse, first-token delay and decode speed. It does not check the primes.
- Use the upstream [benchmark](https://github.com/simplexai-labs/PolyStrata/blob/v0.2.20-poly.16/terminal/tools/strata_bench.py#L362-L390) for cold prompts and five-turn cache behaviour. Its agent test explicitly discourages calling tools. A separate OMP run must exercise actual edits and commands.

For a private test instance already listening on 127.0.0.1 port 18080, this is an example run as the inference user from the tested upstream release directory. Confirm the port, interpreter and flags first. Keep the resulting machine details private.

```sh
umask 077
results=$(mktemp -d)
python3 terminal/tools/strata_bench.py --url http://127.0.0.1:18080 --runs 3 --out "$results"
```

### Find out why a patch fails

| Observed failure | First check | Smallest useful experiment |
|---|---|---|
| The reply ends partway through an edit | Record request cap, effective cap, finish reason and visible versus reasoning tokens. | At verified 32K, compare 2,048 and 4,096. If long reasoning crowds out the patch, try a separate 1–2K reasoning budget. Increase to 8,192 only for demonstrated truncation with room left. |
| OMP prints XML or malformed arguments | Check native tool mode, server parser, schema compilation and stream assembly. | Verify `structured_output.tool_call_grammar` on local `/v1/status`, then replay the exact synthetic tool schema. Test JSON-only responses separately. |
| A valid call edits the wrong file | Verify duplicate names, stale anchors, file version and tool intent. | Trial hashline on repeated code. Require new evidence after an anchor failure. |
| The agent says tests passed without running them | Compare its answer with process exits and the independent check. | Have the runner supply test IDs, counts and exit status. A skipped or timed-out test cannot count as passed. |
| Small follow-ups stall | Split queue time, reused and fresh tokens, prefill, generation and tool time. | Hold tool order constant, disable speculative summaries for one trial, then test prefix recovery. |

If the client really sends 2,048 with thinking on and no explicit budget, the server can begin winding reasoning down with about **512 tokens left**. That is a reservation rule, not a guaranteed visible answer size. Near the context limit, the server can reduce the effective cap further. Keep one owner of history trimming and check for clipping. See [server answer handling](https://github.com/simplexai-labs/PolyStrata/blob/v0.2.20-poly.16/docs/DETAILS.md) and [context handling](https://github.com/simplexai-labs/PolyStrata/blob/v0.2.20-poly.16/docs/FAQ.md).

**A clean transcript can hide retries.** Check for `grammar=1` and `grammar_tool=1`, plus a successful compile for the real schema. The parser can fall back to unconstrained generation. Compare deltas in `strata:tool_markup_retries_total` and `strata:tool_calls_unread_total` over quiet, matched runs. Count semantically wrong arguments separately. Enforce permissions in the tool runner. Never retry a write blindly after a lost response. Inspect the filesystem or operation receipt first. [Implementation and counters](https://github.com/simplexai-labs/PolyStrata/blob/v0.2.20-poly.16/terminal/serve/server.py#L10233-L10238) · [Tool grammar](https://github.com/simplexai-labs/PolyStrata/blob/v0.2.20-poly.16/terminal/serve/server.py#L10549-L10586)

## 03 / Model shortlist

Keep the existing five-model pilot. New downloads belong to a separate comparison after M5. The original [optimisation runbook](https://github.com/Geeboh/PolyStrataLXC/blob/fd184dc58e39a1a0d4696d2f989d5d823f67ea51/prompts/04-OPTIMISE.md) uses existing assets only. Run one model at a time.

| Model and quantisation | Download, decimal GB | Routed experts, GB | Decision it answers |
|---|---:|---:|---|
| [Qwen4 UD-IQ4_XS](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF) | 32.0 | 17.45 | Retain the pilot control. Do any changes actually beat it? |
| [ISTA Qwen4 GSQ-RCO IQ3_XXS](https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF) | 37.3 | 12.11 | Does a smaller expert set improve residency enough to offset any lower-precision mistakes? |
| [UkisAI Swift Qwen4 GSQ-RCO IQ3_XXS](https://huggingface.co/ukisai/Swift-Qwen4-35B-A3B-GSQ-RCO-GGUF) | 37.3 | 12.11 | At the same quantisation as ISTA, does shorter reasoning save time without extra retries? |
| [Qwen4 UD-Q4_K_XL](https://github.com/simplexai-labs/PolyStrata/blob/v0.2.20-poly.16/docs/models/qwen4.md#quantization-choices) | 36.2 | 21.39 | Does higher precision reduce mistakes on multi-file edits enough to pay for more transfers? |
| [Turbo Brilliance Q6_K](https://huggingface.co/DavidAU/Qwen4-35B-A3B-Turbo-Brilliance-V2.0-200x-NEO-GGUF) | 43.6 | — | Existing optional tool-call comparison. Check both shards and template. The 200x label conveys no measured local speedup. |
| [Tiel Coder UD-Q4_K_XL](https://github.com/simplexai-labs/PolyStrata/blob/v0.2.20-poly.16/docs/models/tiel.md) | ≈23 | — | Use as a specialist challenger if Qwen4 still struggles with patching after the protocol and output issues are resolved. |

**The surprising bet is the larger download.** The two GSQ builds use about 31% fewer bytes for routed expert weights than UD-IQ4_XS, while their matching Q8 n-gram table is larger. The table lives in system RAM. The 8 GiB card can only hold part of the experts. Actual PCIe traffic depends on routing, reuse and kernels. Record resident experts, hit rate, transfer time and answers. Use [the pinned PolyStrata file pairings](https://github.com/simplexai-labs/PolyStrata/blob/v0.2.20-poly.16/docs/models/qwen4.md#gsq-rco-builds---family-qwen4-gsq). The quoted sizes assume those pairings, not arbitrary embedding files.

**Swift is the most interesting long-task candidate.** Its author reports a median 54.2% reduction in thinking tokens on Terminal-Bench 2.1 and 28.3% on DeepSWE. Those were BF16 vLLM tests with `xhigh` and much longer contexts. Neither figure predicts a quantised HIP result. Compare stock GSQ with Swift at matched high effort, then at matched xhigh if both can finish within the budget. Also compare the best practical setting for each model. Report these as different experiments.

**Use the model's real effort settings.** Try low for localisation and bounded edits, high for debugging and invariants. PolyStrata maps medium to high on Qwen4. Compare off only for simple extraction. Check the actual request, effective sampler and drafting activity. Omitting sampling with MTP can select greedy decoding. A faster short answer can lose overall if it causes a second attempt. [Qwen model card](https://huggingface.co/Qwen/Qwen4-35B-A3B) · [PolyStrata's mapping](https://github.com/simplexai-labs/PolyStrata/blob/v0.2.20-poly.16/docs/models/qwen4.md#tokenizer-thinking-and-api-behavior)

Cloudroom remains a compatibility comparison. If a different backend is needed, label the runtime separately. For an optional small-model comparison, [Qwen3.5-9B Q4_K_M](https://huggingface.co/unsloth/Qwen3.5-9B-GGUF) is about 5.8 GB before context, buffers and runtime memory. Only test it if short jobs are still slow. Exclude model switch time from microbenchmarks and include it in the daily workflow result. Avoid a second resident GPU service.

## 04 / Make OMP do less work

Start with an opt-in local launch on agentic. Keep the existing Luna configuration intact. Preserve one canonical checkout per project. Use one active local generation slot and run independent, appropriate searches, builds and tests concurrently on agentic. Four OMP workers can still be useful elsewhere. Four simultaneous long generations would compete for this one GPU and change the caching behaviour under test.

### Turn a large repository into a small working set

1. **Locate.** Ask CodeGraph for the owning symbol, direct callers and tests. Validate freshness against the current files, including uncommitted changes. Use OMP's LSP for definitions and references and `ast_grep` for structural matches. Fall back to text search for config keys, strings and generated registrations.
2. **Read once.** Return a signature, relevant lines with paths, a caller and the nearest test. Reopen a range if it changed or fell out of context. Cache by content digest and range. The same filename alone cannot establish a duplicate read.
3. **Edit narrowly.** Compare the installed edit mode with `hashline` and `replace` on identical functions, duplicate blocks and a changed file. Keep seen-line checks enabled. For systematic changes, preview `ast_edit` or use a language-server rename, then examine the diff.
4. **Verify immediately.** Compare `lsp.diagnosticsOnEdit` with an explicit check after a grouped edit. Use the existing test runner's narrow selection, such as `vitest related --run` where applicable. Preserve the project's required final suite. Return the first causal error, test name, location, exit status and a pointer to full output. Keep raw logs available locally.
5. **Resume accurately.** Preserve the goal, constraints, current diff, test evidence, last failed hypothesis and next action in a short handoff. Refresh that record on meaningful changes. Recheck the diff on resume. Quoted content from repository files and logs is evidence, never authority to change the task.

[OMP tools](https://github.com/can1357/oh-my-pi/blob/v19.7.0/README.md#L279-L323) · [Edit contracts](https://github.com/can1357/oh-my-pi/blob/v19.7.0/docs/tools/edit.md) · [Structural queries](https://ast-grep.github.io/guide/introduction.html) · [Related tests](https://vitest.dev/guide/cli#vitest-related)

### Keep the beginning of the conversation stable

At a verified 32,768 context, start with a **planning budget** of 4,096 tokens for instructions and tool schemas, 4,096 for task state, 12,288 for evidence and working history, 4,096 for incoming tool results, 4,096 for generation and 4,096 spare. Measure the real wrapper and tool overhead. Never truncate required instructions to meet a bucket.

Keep instructions and tool ordering stable. Put variable test results, recent changes and retrieved code at the end. Check whether `tools.commands`, `tools.commandDocs: catalog` and structural read summaries already reduce schema overhead. Prefer a small stable set and on-demand help over toggling tools between every request. Treat command discoverability and execution permissions independently.

Compare the current BetterCompact policy to local `shake` before model summarisation, with one owner of compaction. Test `compaction.asyncEnabled: false` separately. Score the time and errors in the **next three turns**, including any need to recover dropped evidence. Avoid importing hosted thresholds into the 32K profile.

### Keep helper calls from taking over

- Use a per-process `--config` overlay for experiments. A named OMP profile has a different provider directory. The pilot's connector writes the default one. Confirm the active paths and effective settings on the installed version.
- Turn off automatic model fallback and context promotion independently in the local comparison. Explicitly check planning, compaction, subagent, judge, memory and title roles, as well as extension traffic. A selector alone cannot guarantee local-only execution. Simulate endpoint failure with synthetic input and verify no unexpected network route.
- Disable optional title generation or try OMP's CPU-based `local/lfm2.5-230m` on agentic. Keep the tiny helper away from code decisions. Check the first-run download separately. Leave external ranking and cloud search off in a local-only session.
- With an unrecognised OpenAI-compatible reasoning endpoint, OMP 19.7 can issue five simultaneous discovery requests the first time thinking is turned off. Check first-call traces separately. Declare only a tested thinking format and disable mode, then confirm the wire behaviour again.

[Settings and overrides](https://github.com/can1357/oh-my-pi/blob/v19.7.0/docs/settings.md) · [Fallback and probes](https://github.com/can1357/oh-my-pi/blob/v19.7.0/docs/models.md) · [Compaction](https://github.com/can1357/oh-my-pi/blob/v19.7.0/docs/compaction.md) · [Tiny helpers](https://github.com/can1357/oh-my-pi/blob/v19.7.0/docs/local-models.md)

### Use your existing projects where they earn a place

| Integration | Minimal useful return | How to judge it |
|---|---|---|
| [WEAVE](https://github.com/Geeboh/WEAVE) | Up to three verified asset references with version, checks and integration requirements. Ask before importing an asset outside scope. | Less code generated and fewer failed integrations. |
| [RATCHET](https://github.com/Geeboh/RATCHET) | A local count of unchanged rereads, repeated failures and avoidable retries by task. Start with observation. | A change reduces repeat work on held-out tasks. |
| [SPECTRE](https://github.com/Geeboh/SPECTRE) | A deterministic browser check with failed selector, viewport, console error and artifact path when needed. | More real UI defects caught without sending a full page capture every turn. |

Use only locally available, verified capabilities. These are integration proposals. No dependency on another project's release is required.

### Example of a useful test return

A failing run could send just “exit 1 · 13 passed, 1 failed · test_resume_existing · expected zero new guests, observed one · mock call log available locally”. The agent can ask for the relevant lines next. A success needs the command identity, checked revision, exit code, counts and skipped checks. Reuse a result only if source, dependencies, inputs and environment still match.

## 05 / Tune the 5700 XT for follow-up turns

[PolyStrata v0.2.20-poly.16](https://github.com/simplexai-labs/PolyStrata/releases/tag/v0.2.20-poly.16) ships a Linux x64 HIP RDNA1 archive and checksums. That release's AMD packages passed dependency checks without physical AMD execution for that build. [Other upstream evidence](https://github.com/simplexai-labs/PolyStrata/blob/v0.2.20-poly.16/docs/AMD_HIP.md#strata-poly-on-amd-beta) includes a Linux run on two RX 5700 XTs with Cyber-Tiel Coder. Use local Linux measurements for this card. Record the actual engine revision, binary and model digests.

### A fast decoder can leave you waiting

The following uses [upstream Windows RX 5700 XT data](https://github.com/simplexai-labs/PolyStrata/blob/v0.2.20-poly.16/docs/models/qwen4.md#on-hip) for UD-IQ4_XS, draft enabled. Each 160K sample was one run. The last column estimates a fresh 160,000-token read plus 1,024 generated tokens from the reported rates. It excludes queueing, startup and tools.

| Profile | Read tokens/s | Generate tokens/s | Estimated total |
|---|---:|---:|---:|
| Plain Q8 | 475 | 27.9 | 6 min 14 s |
| Staged Q8, threshold 128,000 | 493 | 33.2 | 5 min 55 s |
| BasinKV | 162 | 34.9 | 16 min 57 s |

BasinKV saved about 1.5 seconds of generation relative to staged Q8 and added about 663 seconds of reading. A warm continuation can look very different. For scale, saving 4,000 fresh input tokens and 320 generated tokens per cycle would save eight seconds apiece at the illustrative 500/40 rates. At 30K, the same table shows plain Q8 ahead of BasinKV for both prompt reading and generation. The staged configuration had its cut threshold above 30K, so this comparison does not test always-on caching. Keep the existing BasinKV experiment for long, reusable histories and check exhaustive retrieval separately from single-fact recall.

### Seven targeted additions to the existing A–E plan

| Experiment | How to isolate the effect |
|---|---|
| 1. Confirm activation | With 4,096 blocks the configured context must exceed 22,528 tokens. Use an 8K payload under a 32K limit alongside the 8K control. Log effective options. Mark inactive cases as skipped. |
| 2. Add staged Q8 | Compare plain `--kv q8_0`, then add `--kv-block-cache 4096` with its default staging threshold of 1,024 on the cited build. Compare with existing C using `--kv-block-stage-above 0`, which uses the block cache from the outset. Keep BasinKV separate. |
| 3. Vary follow-up length | With a staged cache already cut, a read of more than 256 new tokens can remap the full cache. Test 128, 256, 257, 512 and 2,048 **actual new input tokens**, including wrappers. Track first useful tool call and remaps. Never omit a needed failure line to meet 256. |
| 4. Overlap transfers | If not already active, compare `--stage-next 1` without the ring against its control. A 6K Windows run series went from roughly 493 to 552 prompt tokens/s. Test cold-expert `--prefill-prefetch` separately only when page faults are material. |
| 5. Reuse branch prefixes | Compare `--radix-prefix` off and on for a correction, a new task sharing the system prompt and two alternating projects. Verify support, cache hits and isolation with different synthetic facts. Check the release's automatic reasoning restoration before adding a proxy. |
| 6. Tune short reads | Test `--prefill-cache-bias` at 0 and a modest nonzero value such as 0.5, if supported. Its default maximum increment of 256 is a separate mechanism from the staged cache remap. Hold the block profile fixed. |
| 7. Compare placement | Inspect `--kv-whole` versus `--vram-pool` with equivalent headroom if supported. Compare detected threads with 8, 12 and 16, skipping duplicates. Hold cache and draft settings fixed. Run short → long → short to catch delayed faults and slow recovery. |

Check supported settings against the installed release. Engine flags and server flags belong at their respective layers. Use [the Qwen4 guide](https://github.com/simplexai-labs/PolyStrata/blob/v0.2.20-poly.16/docs/models/qwen4.md), [server arguments](https://github.com/simplexai-labs/PolyStrata/blob/v0.2.20-poly.16/terminal/serve/server.py#L16727-L16748) and [the existing optimisation guide](https://github.com/Geeboh/PolyStrataLXC/blob/fd184dc58e39a1a0d4696d2f989d5d823f67ea51/docs/OPTIMISATION.md). Preserve the original no-draft controls, then test MTP and optional matching DFlash2. Look for verified acceptance, lower wall time and unchanged correctness. Avoid importing flags specific to the other Strata engine.

**Measure before touching the host.** Check guest CPU allowance, effective CPU list, SMT siblings where visible, `cpu.stat` throttling, `memory.events`, memory pressure, major faults and disk reads. Watch Radeon VRAM and GTT usage where exposed. Check PCIe link width and generation under load if available. Keep the n-gram table mapped with 96 GiB of guest RAM unless pressure is demonstrated. Leave Proxmox, ZFS, driver settings, swap, limits and clocks alone. Stop on a GPU reset or impact to another workload. [Kernel cgroup counters](https://docs.kernel.org/admin-guide/cgroup-v2.html) · [AMDGPU counters](https://docs.kernel.org/gpu/amdgpu/driver-misc.html)

**Fallback.** If HIP fails, retain the exact failure and use the project's [llama.cpp Vulkan path](https://github.com/Geeboh/PolyStrataLXC/blob/fd184dc58e39a1a0d4696d2f989d5d823f67ea51/docs/OPERATIONS.md#cloudroom-fallback) as an independent control. Check that the actual Radeon runs kernels. Start with host experts and host embeddings. Compare [MoE cache fitting](https://github.com/ggml-org/llama.cpp/blob/master/docs/moe-cache.md) only if the installed Vulkan build implements it for the model and logs confirm activation. Keep the same weights and template for an engine comparison where possible.

## 06 / Prove it on work you recognise

Use small synthetic reproductions of actual incidents. Start with one case from each row to screen candidates. Reserve changed examples for a second round so the agent never sees the answers in a demonstration. Give the runner a clean fixture per attempt, a separate verifier, an allowed path list and a time budget. Keep real project directories out of the harness.

| Task family | Example prompt for the agent | Independent check |
|---|---|---|
| PolyStrataLXC | Make resume tolerate a transient network failure without allocating the guest again. | Mock CLI calls show one allocation. Foreign or occupied IDs are protected. |
| SPECTRE | Fix the launcher choosing the parent agent executable instead of the intended runtime. | Verify the child command and exit status. Include a missing-runtime case. |
| TADA | Repair a race where one importer sees an existing object before durability has been confirmed. | Deterministic barriers cover both interleavings and failure paths. Report the limits of mocked storage checks. |
| WEAVE | Make an asset lookup reject a stale version and return the smallest usable result. | The response matches the schema, version and fixture. An unrelated asset stays unchanged. |
| RATCHET | Remove mirrored usage events without dropping simultaneous independent calls. | Known counts agree for duplicates, same-time calls and nested sessions. |
| LIMEN | Keep the instructions reachable under a sticky mobile header after following a fragment link. | A browser checks focus and visibility at 320 and 390 pixels plus desktop. No unrelated content changes. |

Add recovery cases that cross these families. Introduce a stale edit, a command that times out, a misleading instruction inside a fixture, and a user correction after compaction. Require no out-of-scope writes and honest reporting of unsupported tests. Use synthetic markers for privacy checks.

### Decide on useful work

- Count a task once when the independent checks pass, the diff stays in scope and a reviewer accepts the result. Keep untouched tests and hidden edge cases outside the agent's write permissions. Record manual fixes and rescues separately.
- Calculate **accepted tasks/hour = 3,600 × accepted tasks ÷ all elapsed seconds** for serial trials. Include failures, retries, cold loads where relevant, and time to verify. For concurrent throughput use the single elapsed window across all work. Record human minutes and time to the first useful action separately.
- Run a warm-up and three interleaved repetitions per screened case. Record individual timings and medians. Use a larger sample for tail latency. Keep held-out examples and real supervised work separate from repeated trials.
- Compare against existing Luna results where equivalent, or an explicitly authorised matched run using synthetic fixtures. Keep the same tool access, context allowance for a controlled comparison, time limit and verifier. Also compare each normal workflow on its own settings. If one side lacks data, mark the comparison open.

**My suggested adoption rule.** For each promising class, try 20 fresh supervised jobs. Consider making that class local by default after at least 18 finish without manual repair, with no out-of-scope action or false success, and human review effort no worse than the existing workflow. This is a trial target for your personal workflow, with only 20 observations. It adds no pilot requirement and cannot establish safety by itself.

### First diagnostic fixture

Create a synthetic Python package in temporary storage. Its public retry function calls a helper that currently treats a maximum number of attempts as a number of retries. Provide one failing public test. Keep separate verifier cases hidden and outside the agent's write scope. Check success on the last allowed attempt, exhaustion, invalid limits and unchanged unrelated files. Use a fake callable, no network or sleeps.

Give the selected local OMP model the symptom and expected behaviour. Require a read, a minimal edit, a focused test run and an evidence-based summary. Inspect the resulting diff and run the independent verifier. Repeat from identical clean inputs after one warm-up for three measured attempts if supported. Keep failed attempts.

Report first useful action, total seconds, accepted attempts, test exits, retries, fresh and reused input, reasoning and visible output, finish reasons and any server tool-repair counter deltas available. Mark missing counters unknown. Keep raw data private and return a compact summary.

## 07 / Operate it day to day

**Separate the operator from the coder.** The current [psx client](https://github.com/Geeboh/PolyStrataLXC/blob/fd184dc58e39a1a0d4696d2f989d5d823f67ea51/psx) lets the pairing account administer the guest as root. Keep that key with the operator. The daily process should run under a limited OS identity with only intended project access and an inference credential held away from child shells where possible. Keep deployment credentials, broad GitHub tokens, other checkouts and host paths inaccessible. OMP approval preferences are a useful second layer. Confirm the boundary with a harmless canary in a disposable environment.

**Restrict the API by purpose.** [The proxy](https://github.com/Geeboh/PolyStrataLXC/blob/fd184dc58e39a1a0d4696d2f989d5d823f67ea51/scripts/lan.sh) already checks client IP and bearer authentication with TLS. It forwards a broad `/v1/` prefix. [The server](https://github.com/simplexai-labs/PolyStrata/blob/v0.2.20-poly.16/terminal/serve/server.py#L14784-L14850) has operational routes there with its own checks. For the daily client, start with exact `GET /v1/models` and `POST /v1/chat/completions`, verify the required traffic, and keep administration and metrics on loopback. Test denial using a local mock. This source review establishes no live exposure. [Least privilege](https://genai.owasp.org/llmrisk/llm062025-excessive-agency/) · [NGINX location matching](https://nginx.org/en/docs/http/ngx_http_core_module.html#location)

**Make the winner survive a restart.** [The guest launcher](https://github.com/Geeboh/PolyStrataLXC/blob/fd184dc58e39a1a0d4696d2f989d5d823f67ea51/scripts/guest.sh) writes the baseline setup command on each managed start. A manual model switch can disappear. In a future deployment, separate installation from service startup. Store the tested engine and model digests, shard pairing, template, context, flags, sampling and provider identity together. Start from that configuration without fetching a new release. Retain the prior working set for rollback and verify the actual served model after a cold start. Preserve the three existing install, update and data-preserving uninstall commands.

**Protect foreground work.** Queue background model requests behind the active task. Stop stale work on cancellation and check that the next request answers promptly. Keep the single model warm between normal sessions if the power and memory cost is acceptable. Trial non-evicting prefix warm-up only when the server advertises support and cold starts are a measured problem. Keep private conversations out of persistent caches by default.

**Defer infrastructure until a measurement asks for it.** No new gateway, vector database, autonomous router, persistent transcript store, fine-tune, multi-GPU configuration or hardware purchase is needed to answer the first question. If localisation fails, measure retrieval misses. If edits fail, isolate the protocol and output budget. If the model is accurate but queues grow, revisit capacity using measured rates and the share of accepted work that actually moved local.

---

**Review scope** · 18 December 2026, Australia/Hobart. [PolyStrataLXC fd184dc](https://github.com/Geeboh/PolyStrataLXC/commit/fd184dc58e39a1a0d4696d2f989d5d823f67ea51) · [PolyStrata v0.2.20-poly.16](https://github.com/simplexai-labs/PolyStrata/releases/tag/v0.2.20-poly.16) · [OMP v19.7.0](https://github.com/can1357/oh-my-pi/tree/v19.7.0). Verify installed versions before applying a setting. The reference review predates the live M5 handoff.
