# Research and evidence • 31 December 2026, Hobart

- [PolyStrataLXC e26eb8a](https://github.com/Geeboh/PolyStrataLXC/commit/e26eb8a07ad137784fc3b7b6e6064ab9f0032fd2): inspected README, AGENTS, PLAN, MODELS, EVIDENCE, OPTIMISATION and OMP procedure. Reused baseline UD-IQ4_XS, one sequence, staged validation, matched correctness checks, preserving defaults, local loopback and distinct evidence. Committed ledger does not establish a measured optimal Windows configuration.
- [PolyStrata Qwen4](https://github.com/simplexai-labs/PolyStrata/blob/7a3b3359bffec1ca9d581884f90df4ef172050d5/docs/models/qwen4.md), [AMD](https://github.com/simplexai-labs/PolyStrata/blob/7a3b3359bffec1ca9d581884f90df4ef172050d5/docs/AMD_HIP.md), [setup](https://github.com/simplexai-labs/PolyStrata/blob/7a3b3359bffec1ca9d581884f90df4ef172050d5/terminal/setup.py): native Qwen4 HIP on Windows/Linux, gfx1030 documented, physical AMD benchmark pending. Docs differ on ready-made Windows HIP vs source build; upstream setup must decide. No Vulkan strata-poly choice.
- [llama.cpp b13842 server options](https://github.com/ggml-org/llama.cpp/blob/b13842/tools/server/README.md), [Scoop Vulkan manifest](https://github.com/ScoopInstaller/Versions/blob/master/bucket/llama.cpp-vulkan.json) blob 237b93f7fecb4693c83cddfba76039701c3ece9d: pinned archive URL/digest and inspected options.
- [OMP provider schema](https://github.com/can1357/oh-my-pi/blob/ec0a1a5227c62756f6826a15efecdb433c691478/docs/providers.md), [installer](https://github.com/can1357/oh-my-pi/blob/ec0a1a5227c62756f6826a15efecdb433c691478/scripts/install.ps1): implicit LM Studio-compatible completions provider and signed manifest verification.
- [Unsloth baseline](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/tree/main/UD-IQ4_XS): two files totaling 32 GB decimal, including 11.5 GB embedding shard.
- [HauhauCS Aggressive](https://huggingface.co/HauhauCS/Qwen4-35B-A3B-Uncensored-HauhauCS-Aggressive/tree/main): IQ3_XS 37 GB, IQ4_XS 41.3 GB. Lower-footprint candidate first; custom attribution license. Native MTP and quantizer claims untested.
- [dmognie OBLITERATED](https://huggingface.co/dmognie/Qwen4-35B-A3B-OBLITERATED-GGUF): Q4_K_M 35.5 GB, Q6_K 50.6 GB. Qwen4 llama.cpp support and CPU placement of PLE required/recommended.
- [Noisemaker11 PolyStrata OBLITERATED](https://huggingface.co/Noisemaker11/Qwen4-35B-A3B-OBLITERATED-PolyStrata-GGUF): fork-specific engine, author's host has considerably more RAM. Not defaulted.
- REA / Anything: no uniquely identified matching Qwen4 GGUF. No assumed combination or invented merge.

Independent static review identified lifecycle, process identity, OMP routing,
resource and environment risks. Candidate corrected several; actual route
proof via backend logs, tool-use qualification, Windows parser/self-test and
real hardware rollout remain open. No current Radeon benchmark, live OMP
request, Windows installation, rollback or long-context result claimed.
