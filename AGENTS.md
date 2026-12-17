# Canonical project entry point

Work from /code/PolyStrataLXC on agentic. Read README, docs/PLAN.md and docs/EVIDENCE.md before changing anything. Keep one checkout. No alternate worktrees, adjacent project copies, background agents or unrelated OMP configuration changes. M5 authorises adding only the dedicated provider under the OMP account. Run bash tests/check.sh after edits. Keep routine output brief.

Use bash psx ssh for guest administration. Never request the private key or assume Proxmox access. Keep host work to the supplied console script and separately approved fixes. No host driver, kernel, storage, firewall, other CT or global agent changes. No privileged CT, device chmod 666, disabling AppArmor or spoofing GPU architecture. The guest shares the host kernel and GPU. Stop a load test if the GPU resets or another workload is affected.

Diagnose first. Make minimal reversible changes. Preserve install, update and data-preserving uninstall. Freeze the pilot scope in docs/PLAN.md. Backlog optional improvements unless an essential function, correctness, security or data-loss defect needs a fix. No extra release gates. Never commit machine details, credentials, raw logs or weights. Summarise evidence with Hobart timestamps. Keep the overview and current marker in sync at milestone changes.

M5 closes the pilot. Keep post-M5 optimisation separate from normal kickoff and delivery. When asked to optimise after M5, follow prompts/04-OPTIMISE.md and docs/OPTIMISATION.md. Preserve the verified provider and service configuration.
