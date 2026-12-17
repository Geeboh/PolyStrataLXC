# First OMP session

Work through docs/PLAN.md from the first unverified pilot milestone (M0–M5). Start with git status, bash tests/check.sh and bash psx doctor. If unpaired, print only the next operator command from README. Never read or export private key material. Do not create another LXC.

1. Check that guest identity, timezone, available CPUs, 96 GiB cgroup limit, 320 GiB nominal root disk, group permissions and AMD topology agree with the plan. Keep the diagnostic record local. Confirm the inference user can open the GPU devices. Do not confuse device visibility with HIP inference.
2. Follow prompts/01-INFERENCE.md. Run the baseline and measure it before tuning. Proceed to Cloudroom compatibility and the LAN pilot when the prerequisites are known. If HIP is blocked, finish useful Vulkan checks independently.
3. Follow prompts/02-HANDOFF.md. Leave a restartable handoff and report tested paths separately from pending work. Preserve any user changes. Do not publish private machine details or modify unrelated infrastructure.
4. The final required step is prompts/03-OMP.md. Execute it once functional. A working HTTP endpoint alone leaves the project incomplete.

Stop at pilot delivery. If M5 is already verified, report the recorded handoff. Reserve [post-M5 optimisation](04-OPTIMISE.md) for a separate optimisation run.
