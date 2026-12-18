# PolyStrataLXC

Run Qwen4-35B-A3B on an RX 5700 XT and EPYC 7302. OMP operates the guest from agentic. The Proxmox console owns provisioning and recovery.

**Pilot 0.1** • Use the latest operator ledger for deployment evidence. The reported M5 handoff enables coding trials while M4 upgrade and rollback evidence remains open. [Project overview](PolyStrataLXC_Overview.pdf) · [Plan](docs/PLAN.md) · [Operations](docs/OPERATIONS.md) · [Evidence](docs/EVIDENCE.md)

## Approved guest and models

16 logical CPUs · 96 GiB RAM · 320 GiB NVMe · RX 5700 XT 8 GiB · Australia/Hobart. [Model matrix and testing procedure](docs/MODELS.md) covers standard Qwen4, Cloudroom and three optional Turbo Brilliance variants. Q6_K is the first optional tool-calling candidate. Final delivery requires a live request through OMP on agentic.

## 1. On agentic, as the account running OMP

```bash
git clone https://github.com/Geeboh/PolyStrataLXC.git /code/PolyStrataLXC
cd /code/PolyStrataLXC
bash psx key
```

If already cloned, use the existing checkout and run `git pull --ff-only` on main before `bash psx key`. Copy the single public line beginning with `ssh-ed25519`. The unattended key stays under this account's ~/.ssh/polystratalxc with mode 0600. Anyone who can read the private key can administer the new guest. Never paste it into OMP, a chat or GitHub.

## 2. On the actual Proxmox node with the Radeon, as root

Use a trusted management network with DHCP and reachability from agentic. This requires current PVE with native devN support, Ubuntu 24.04 templates, /dev/kfd, amdgpu and a Linux bridge. Check free memory and select NVMe-backed storage. The default cache is local. Download the updated script even if you previously saved a copy. Verify the plan shows 96 GiB RAM and 320 GiB disk before creation. Existing guests are never resized by this script.

```bash
curl -fSL https://raw.githubusercontent.com/Geeboh/PolyStrataLXC/main/scripts/proxmox.sh -o /root/psx-proxmox.sh
less /root/psx-proxmox.sh
bash /root/psx-proxmox.sh plan
bash /root/psx-proxmox.sh create
```

Choose a storage name, paste the public line, confirm the CT number. Defaults are a fresh cluster ID, vmbr0, 16 logical CPUs, 96 GiB RAM, no swap, 320 GiB NVMe disk, Australia/Hobart and manual boot. Override with environment variables if needed, e.g. `BRIDGE=vmbr1 CACHE=local STORAGE=fast RENDER=/dev/dri/renderD129 bash /root/psx-proxmox.sh create`. Never reuse an occupied CT. The script shares the render node and KFD, leaves the host driver alone and starts only the new guest.

Guest setup starts with C.UTF-8 and generates en_AU.UTF-8 and en_US.UTF-8 before SSH setup. Australian English is the default for new guest logins. Both locales are available for forwarded SSH settings. The host locale remains unchanged.

### Optional apt-cacher-ng

Set `APT_CACHER_NG` to the cache IPv4 address or IPv4:port on the Proxmox console for create or resume. Port 3142 is the default. For example, replace the documentation address and guest number below with your own.

```bash
APT_CACHER_NG=192.0.2.20 CTID=123 bash /root/psx-proxmox.sh resume
```

The host saves the selection with the local CT receipt. Before package installation, the guest writes /etc/apt/apt.conf.d/90polystratalxc-cache. HTTP repositories use the cache and HTTPS goes direct. Proxmox host APT, template and model downloads are unchanged. Check with `pct exec 123 -- apt-config shell HTTP Acquire::http::Proxy HTTPS Acquire::https::Proxy`. If the proxy is unavailable, retry resume with `APT_CACHER_NG=off` to remove the managed file.

### Progress, recovery and reused IDs

The host prints elapsed time at each stage, including DHCP updates about every ten seconds while waiting. The final pairing command marks completion of guest setup. If interrupted after creation, use `CTID=123 bash /root/psx-proxmox.sh resume` with your ID. Never run create again for a live guest.

Creation uses the Ubuntu 24.04 lab sequence with nesting and immediate startup. If eth0 has no usable IPv4 after the initial boot window, the installer raises the link and activates the guest DHCP client. It retains existing network profiles. When networkd has no matching configuration, it installs a low-priority eth0 DHCP profile. If no lease arrives, the installer prints network diagnostics and stops before package installation. The host bridge and DHCP server are untouched.

New guests have nesting enabled before first boot. For an existing managed guest, use `CTID=123 bash /root/psx-proxmox.sh nesting` after provisioning finishes. This preserves other features. Restart a running guest at a convenient time to activate a change. See [operations](docs/OPERATIONS.md).

When an ID is free again, confirmed creation archives the old host record automatically and uses fresh settings. Occupied IDs and failed availability checks stop creation.

## 3. Back on agentic

Run the complete `bash psx pair ...` command printed by your trusted Proxmox console from /code/PolyStrataLXC. This pins the guest's public host key before the first connection. Reserve the DHCP address. Then run

```bash
# For the kit tests and final connector, ensure python3-yaml is installed on agentic.
bash psx doctor
omp
```

Give OMP this first prompt.

> Read AGENTS.md and prompts/00-KICKOFF.md. Execute the staged bring-up in this checkout and the paired guest. Continue through the available validation steps. Report what actually ran, measured results, blockers and the next exact action.

## Guest lifecycle from agentic

| Command | Effect |
|---|---|
| `bash psx install` | Stage latest stable upstream and Qwen4 UD-IQ4_XS as inference. Allows large downloads. |
| `bash psx update` | Stage a new stable revision while stopped. Retain the previous revision. |
| `bash psx uninstall` | Disable and remove the managed unit and detach the launcher. Preserve the guest, versions, models, access and evidence. |

Use `bash psx start` to enable and start the service after checking bind settings. Use `bash psx stop` before changing versions. Run `bash psx benchmark` when the loopback API is ready. See [recovery and access removal](docs/OPERATIONS.md). No public installer or validated runtime release is claimed.

## Final pilot step • OMP on agentic

After working local inference, OMP follows [the connection procedure](prompts/03-OMP.md). The kit sets up an authenticated LAN endpoint and registers a selectable provider. Future OMP shells need `source /code/PolyStrataLXC/scripts/omp-env.sh` before launching OMP. No change to the default model. The connection test needs Python 3 with PyYAML on agentic.

## After M5 • Optimising local inference

The [roadmap](docs/PLAN.md#post-m5-optimisation--planned) keeps tuning separate from delivery. The first comparison asks whether holding attention history in RAM frees enough VRAM for more experts to improve OMP coding tasks. See the [profiles and measurement procedure](docs/OPTIMISATION.md).

For the full [daily coding agent programme](docs/CODING_AGENT.md), use the following prompt after recording the live M5 request. The runtime comparison is included.

> Read AGENTS.md and prompts/05-CODING-AGENT.md. Execute the post-M5 roadmap from the recorded handoff. Restore the working service and report verified results, open lifecycle evidence and recommendations by task class.
