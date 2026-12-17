#!/usr/bin/env bash
set -euo pipefail
[[ -s /etc/polystratalxc-id && $(systemd-detect-virt --container) == lxc ]] || { echo 'Unexpected target'; exit 1; }
asuser(){ runuser -u inference -- env HOME=/home/inference "$@"; }
cd /home/inference
if [[ $1 == doctor ]]; then
  unset TZ
  test "$(readlink -f /etc/localtime)" = /usr/share/zoneinfo/Australia/Hobart
  date "+Australia/Hobart %F %T %Z %z"
  test "$(date -d 2026-01-15 +%z)" = +1100
  test "$(date -d 2026-07-15 +%z)" = +1000
  uname -r
  cat /etc/os-release
  nproc
  cat /sys/fs/cgroup/{cpu.max,memory.max,memory.current} || true
  df -h .
  id inference
  ls -l /dev/kfd /dev/dri/renderD*
  for p in /sys/class/kfd/kfd/topology/nodes/*/properties; do
    grep -HE 'gfx_target_version|local_mem_size' "$p" || true
  done
  asuser bash -c 'for p in /dev/kfd /dev/dri/renderD*; do test -r "$p" && test -w "$p" || exit 1; done'
  if command -v rocminfo >/dev/null; then asuser rocminfo | grep -E 'Name:.*gfx|Marketing Name' || echo 'HIP probe failed'; else echo 'rocminfo absent. HIP remains unverified.'; fi
  asuser vulkaninfo --summary || echo 'Vulkan probe failed'
  ss -ltn
  exit
fi
unit=polystratalxc.service
path=/etc/systemd/system/$unit
case "$1" in
  start)
    test -x current/setup.sh
    cat > "$path" <<'UNIT'
[Unit]
Description=PolyStrata Qwen4 baseline
After=network-online.target
Wants=network-online.target
[Service]
Type=simple
User=inference
Group=inference
SupplementaryGroups=video
WorkingDirectory=/home/inference/current
ExecStart=/home/inference/current/setup.sh --family qwen4 --model UD-IQ4_XS --yes
NoNewPrivileges=yes
UMask=0077
KillMode=control-group
TimeoutStopSec=90
[Install]
WantedBy=multi-user.target
UNIT
    systemctl daemon-reload
    systemctl enable --now "$unit"
    exit ;;
  stop) systemctl stop "$unit"; exit ;;
  uninstall)
    if [[ -f /etc/nginx/conf.d/polystratalxc.conf && -f /etc/polystratalxc/token ]]; then
      rm /etc/nginx/conf.d/polystratalxc.conf
      nginx -t
      systemctl reload nginx
    fi
    if [[ -f $path ]]; then
      systemctl disable --now "$unit"
      rm "$path"
      systemctl daemon-reload
    fi ;;
  update|rollback|baseline)
    if systemctl is-active --quiet "$unit"; then echo 'Stop the active service first with bash psx stop'; exit 1; fi ;;
esac
asuser bash -s -- "$1" <<'INNER'
set -euo pipefail
cd "$HOME"
mkdir -p releases
exec 9> .psx-lock
flock -n 9 || { echo 'Another operation is active'; exit 1; }
case "$1" in
  uninstall)
    if [[ -L current ]]; then
      mv -Tf current previous
    fi
    echo 'Launcher detached. Versions and model files retained.'
    exit ;;
  rollback)
    test -x previous/setup.sh
    ln -s "$(readlink previous)" ".old-$$"
    if [[ -L current ]]; then mv -Tf current previous; fi
    mv -Tf ".old-$$" current
    exit ;;
  baseline)
    cd current
    exec ./setup.sh --family qwen4 --model UD-IQ4_XS --yes ;;
  install|update) ;;
  *) exit 2 ;;
esac
if [[ $1 == install && -L current ]]; then
  cd current
  git rev-parse HEAD
  exit
fi
[[ -r /dev/kfd && -w /dev/kfd ]] || exit 1
grep -Eq '^gfx_target_version[[:space:]]+100100$' /sys/class/kfd/kfd/topology/nodes/*/properties ||
  { echo 'No gfx1010 topology. Check sysfs and the host GPU before setup.'; exit 1; }
url=https://github.com/simplexai-labs/PolyStrata.git
tag=$(curl -fsSL https://api.github.com/repos/simplexai-labs/PolyStrata/releases/latest | python3 -c 'import json,sys;print(json.load(sys.stdin)["tag_name"])')
[[ $tag =~ ^v[0-9][a-zA-Z0-9._-]*$ ]] || exit 1
rev=$(git ls-remote "$url" "refs/tags/$tag" "refs/tags/$tag^{}" | tail -1 | cut -f1)
[[ $rev =~ ^[a-f0-9]{40}$ ]] || exit 1
dest="releases/$rev"
echo "Upstream $tag $rev"
if [[ $(readlink current || :) == "$dest" ]]; then exit; fi
if [[ ! -d $dest ]]; then
  (( $(df --output=avail -k . | tail -1) >= 45*1024*1024 )) || { echo 'Allow 45 GiB for a fresh release'; exit 1; }
  git clone --depth 1 --branch "$tag" "$url" "$dest"
fi
(
  cd "$dest"
  [[ $(git rev-parse HEAD) == "$rev" ]] || exit 1
  ./setup.sh --family qwen4 --model UD-IQ4_XS --yes --no-start
)
if [[ -L current ]]; then ln -sfn "$(readlink current)" previous; fi
ln -s "$dest" ".new-$$"
mv -Tf ".new-$$" current
echo 'Setup returned success. Use bash psx baseline to test inference.'
INNER
