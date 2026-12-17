# Operations and recovery

## Host

Use the native Proxmox console. The bootstrap assumes Bash, recent pct with dev0/dev1, group 44 (video) in Ubuntu, a Linux bridge with DHCP, and an active template cache. Check pct help create and pvesm status. The default disk consumes 320 GiB of logical capacity and the script checks available rootdir space in KiB. Use STORAGE=poolname with plan to check a specific pool. Confirm the backing devices are NVMe in Proxmox. The script checks capacity and prints available host memory. It cannot determine competing reservations or guarantee the storage medium. Leave memory for ZFS and other guests. A renderD number can change on reboot. Match the printed PCI path to the intended Radeon. KFD is shared, so use a trusted guest only. Do not assign the same GPU exclusively to a VM. Check other GPU jobs before loading a model.

After creation, use the printed CTID and original environment overrides with `CTID=123 bash /root/psx-proxmox.sh resume` (replace 123). A guest description token must match the local receipt in /var/lib/polystratalxc/CTID. Resume repeats package setup, reauthorises the saved public key and restarts guest SSH. New runs save the receipt immediately before pct create. If creation fails, check whether the ID exists before choosing resume or create. After guest deletion, a confirmed create rechecks the ID with Proxmox and archives any stale directory under /var/lib/polystratalxc/archive-CTID-*/receipt. The replacement receives a fresh token, public key entry and independent cache setting. If you previously paired the deleted guest on agentic, verify the new host key on the trusted console before retiring the old SSH pin. Never delete or recreate an uncertain CT. Once validated, enable host autostart with pct set CTID --onboot 1 if appropriate. Keep a stable DHCP reservation for TLS.

New containers use nesting=1 from creation. For a previously created guest, run `CTID=123 bash /root/psx-proxmox.sh nesting` on the host after the active setup finishes. This checks the receipt, preserves other features and sets nesting without provisioning or restarting. Apply the change to a running guest with a planned stop and start. Resume also configures nesting before starting a stopped guest. Nesting exposes additional host procfs and sysfs information to the unprivileged container. Use only with trusted guests.

No shell on Proxmox is granted to agentic. SSH access is root inside the new unprivileged LXC with forwarding, PTY and user RC disabled for this key. Use bash psx ssh 'command' for noninteractive work. Re-pair a changed IP with a fresh public host key line from resume. A changed key must be verified from the trusted console before archiving the old pin. To revoke access use pct enter CTID on Proxmox, touch /etc/polystratalxc-revoked and remove only the omp-polystratalxc line from /root/.ssh/authorized_keys. Terminate existing sessions if necessary. Never put the SSH private key in the guest.

## Model and service

Run bash psx doctor. A Vulkan device named llvmpipe is software rendering. Look for gfx1010 (100100) and actual Radeon use. If installation fails, inspect the first dependency error and the current release's setup instructions. Retry install to resume an incomplete release. The version path is /home/inference/releases/COMMIT. Setup runs with the privileges of inference. Check systemctl status polystratalxc and journalctl -u polystratalxc using bash psx ssh. A successful installer exit alone proves no throughput.

For a maintenance window, stop, update, start and test. If needed, stop, rollback, start and retest. Use bash psx before each verb. The previous link preserves one revision. Shared user caches may outlive revisions. Uninstall stops the managed unit and removes its proxy configuration. It retains downloaded data, credentials and guest packages. Independently remove the provider first with python3 scripts/connect-omp.py remove. Retire local token files after removing access. Destruction of the guest and model data is never automatic.

## LAN

scripts/lan.sh is for this fresh guest only. It expects the backend listening solely on IPv4 loopback. It creates a one-year self-signed certificate pinned through SSH, a 256-bit random API token and a dedicated nginx configuration. Keep the certificate and token private to the OMP user. The server accepts agentic's observed IPv4 address. Check ss -ltn and test denial from a second machine. If interrupted during package installation check systemctl is-enabled nginx and the default site before enabling any listener. To isolate immediately use bash psx ssh 'systemctl stop nginx'. Inspect the log with bash psx ssh 'tail -5 /var/log/nginx/polystrata.log'. Never log request bodies or authorisation headers.

For renewal, remove the managed provider, stop nginx, move the old lan.crt and lan.key from /etc/polystratalxc into a root-only backup, and rerun the connection step. Rotate token similarly when needed. The environment helper sets NODE_EXTRA_CA_CERTS for that shell. Preserve any existing custom CA bundle. Clear the environment or exit the shell after use. No global shell profile is edited.

## Cloudroom fallback

In the guest as inference, use an up-to-date llama.cpp Vulkan build with Qwen4 support. Verify llama-server --list-devices and --help first. If building from source, use current [Vulkan build instructions](https://github.com/ggml-org/llama.cpp/blob/master/docs/build.md) with -DGGML_VULKAN=ON. Stop the other backend to release the GPU and port. Check at least 35 GiB free before the 4-bit download.

```bash
llama-server -hf davidondrej/Qwen4-35B-A3B-Cloudroom-GGUF:4bit \
  --load-mode mmap --lazy-mode on -ot per_layer_token_embd=CPU \
  --cpu-moe -ngl 999 -c 8192 -np 1 --host 127.0.0.1 --port 8080
```

Verify expert placement and the file hash. Lower GPU layers on VRAM errors. Confirm an answer before tuning. If selecting this fallback for ongoing service, adapt the systemd unit to this tested command and label the provider accurately before M5. Never report this as PolyStrata HIP success.

## Post-M5 experiments

Keep the [test configuration](OPTIMISATION.md) separate from the deployed profile. Use a quiet maintenance window, one model at a time and a loopback-only test listener outside the LAN proxy target. Stop the test process before restarting the original service. For a settings-only test restore the saved configuration, leaving release links intact. Verify the original model, context and authenticated OMP response after restoration. A failed recovery takes priority over further benchmarks.
