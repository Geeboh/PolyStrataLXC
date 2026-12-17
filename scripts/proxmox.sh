#!/usr/bin/env bash
# Run locally on the Proxmox node as root. No login to agentic or host SSH required.
set -euo pipefail
umask 077
die(){ echo "$*" >&2; exit 1; }
[[ $EUID == 0 ]] || die 'Use the Proxmox root console'
for c in pveversion pvesh pct pveam pvesm ssh-keygen ip python3; do command -v "$c" >/dev/null || die "Missing $c"; done
readonly ram_gib=96 disk_gib=320 cores=16
readonly required_kib=$((disk_gib * 1024 * 1024))
mode=${1:-plan}
id=${CTID:-}
bridge=${BRIDGE:-vmbr0}
store=${STORAGE:-}
cache=${CACHE:-local}
node=${RENDER:-}
proxy=${APT_CACHER_NG:-}
validate_proxy(){
  [[ -z $proxy || $proxy == off ]] && return 0
  python3 - "$proxy" <<'PY'
import ipaddress,sys
host,sep,port=sys.argv[1].partition(":")
try:
    ipaddress.IPv4Address(host)
    if sep and not (port.isascii() and port.isdecimal() and 1 <= int(port) <= 65535):
        raise ValueError
except ValueError:
    sys.exit("APT_CACHER_NG expects IPv4, IPv4:port or off")
PY
}
validate_proxy
pveversion
pvesm status --content rootdir
ip -br link show type bridge
if [[ -z $node ]]; then
  matches=()
  for p in /sys/class/drm/renderD*/device; do
    [[ -r $p/vendor && $(cat "$p/vendor") == 0x1002 ]] || continue
    matches+=("/dev/dri/$(basename "$(dirname "$p")")")
  done
  (( ${#matches[@]} == 1 )) || die 'Select the Radeon explicitly with RENDER=/dev/dri/renderD...'
  node=${matches[0]}
fi
[[ $node =~ ^/dev/dri/renderD[0-9]+$ && -c $node && -c /dev/kfd ]] || die 'Missing AMD render node or /dev/kfd'
sys=/sys/class/drm/${node##*/}/device
[[ $(cat "$sys/vendor") == 0x1002 && $(basename "$(readlink -f "$sys/driver")") == amdgpu ]] || die 'Expected AMD amdgpu'
echo "GPU $node $(readlink -f "$sys")"
cat "$sys/mem_info_vram_total" || true
[[ $bridge =~ ^[a-zA-Z0-9_.-]+$ && -d /sys/class/net/$bridge/bridge ]] || die 'Set BRIDGE to a Linux bridge'
if [[ $mode == resume ]]; then
  [[ $id =~ ^[1-9][0-9]{2,8}$ ]] || die 'Set CTID for resume'
else
  [[ $mode == plan || $mode == create ]] || die 'Use plan, create or resume'
  id=${id:-$(pvesh get /cluster/nextid)}
  [[ $id =~ ^[1-9][0-9]{2,8}$ ]] || die 'Invalid CTID'
  pvesh get /cluster/nextid --vmid "$id" >/dev/null || die 'ID in use'
fi
check_store(){
  pvesm status --content rootdir | awk -v s="$store" -v min="$required_kib" '$1==s && $3=="active" && $6~/^[0-9]+$/ && $6>=min{ok=1}END{exit !ok}' ||
    die "Choose active NVMe-backed rootdir storage with at least $disk_gib GiB available"
}
if [[ $mode != resume ]]; then
  echo "CT $id | unprivileged | Ubuntu 24.04 | $cores vCPU | $ram_gib GiB RAM | $disk_gib GiB disk | DHCP $bridge | Australia/Hobart"
  echo "Select NVMe-backed storage. Check host memory headroom before confirming."
  awk '/^MemAvailable:/{printf "Current host memory available: %.1f GiB\n", $2/1048576}' /proc/meminfo
  [[ -z $store ]] || check_store
else
  echo "Resuming CT $id without resizing"
fi
[[ $mode != plan ]] || exit 0
state=/var/lib/polystratalxc
mkdir -p -m 700 "$state"
run(){ pct exec "$id" -- "$@"; }
if [[ $mode == create ]]; then
  [[ -n $store ]] || read -rp 'Root disk storage name from the table above: ' store
  [[ $store =~ ^[a-zA-Z0-9_.-]+$ && $cache =~ ^[a-zA-Z0-9_.-]+$ ]] || die 'Invalid storage name'
  check_store
  [[ ! -e $state/$id ]] || die 'Receipt already exists. Select a fresh ID.'
  read -rp 'Paste the single public line from bash psx key: ' typ key rest
  [[ $typ == ssh-ed25519 && $key =~ ^[A-Za-z0-9+/]{68}$ ]] || die 'Expected one Ed25519 public key'
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  echo "$typ $key" > "$tmp/check"
  ssh-keygen -lf "$tmp/check"
  echo "restrict $typ $key omp-polystratalxc" > "$tmp/key"
  read -rp "Type $id to create the new guest on $store: " confirm
  [[ $confirm == "$id" ]] || die 'Cancelled'
  pveam update
  template=$(pveam available --section system | awk '$2~/^ubuntu-24.04-standard_.*_amd64.tar./{print $2}' | sort -V | tail -1)
  [[ -n $template ]] || die 'Ubuntu 24.04 template unavailable'
  if ! pveam list "$cache" | awk '{print $1}' | grep -Fx "$cache:vztmpl/$template" >/dev/null; then
    pveam download "$cache" "$template"
  fi
  check_store  # Downloading the template may have used the same pool.
  token=$(cat /proc/sys/kernel/random/uuid)
  pct create "$id" "$cache:vztmpl/$template" --hostname "polystrata-$id" \
    --timezone Australia/Hobart --unprivileged 1 --cores "$cores" --memory "$((ram_gib * 1024))" --swap 0 --rootfs "$store:$disk_gib" \
    --net0 "name=eth0,bridge=$bridge,ip=dhcp,type=veth" --onboot 0 \
    --description "PolyStrataLXC-$token" --dev0 "path=/dev/kfd,gid=44,mode=0660" \
    --dev1 "path=$node,gid=44,mode=0660"
  mkdir "$state/$id"
  cp "$tmp/key" "$state/$id/key"
  echo "$token" > "$state/$id/token"
fi
token=$(cat "$state/$id/token")
[[ $token =~ ^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$ ]] || die "Invalid receipt for CT $id"
# Read structured fields instead of matching the human-readable pct output.
cfg=$(pvesh get "/nodes/$(hostname -s)/lxc/$id/config" --output-format json)
python3 -c '
import json,sys
cfg=json.load(sys.stdin)
ct,token=sys.argv[1:]
if str(cfg.get("description","")).strip() != "PolyStrataLXC-"+token:
    sys.exit("Guest identity mismatch for CT "+ct+". Check the Proxmox Notes against the saved receipt. No changes made by resume.")
if cfg.get("hostname") != "polystrata-"+ct:
    sys.exit("Unexpected hostname for CT "+ct)
if str(cfg.get("unprivileged")) not in ("1","True"):
    sys.exit("Expected an unprivileged guest")
' "$id" "$token" <<<"$cfg"
if [[ -n $proxy ]]; then
  printf '%s\n' "$proxy" > "$state/$id/apt-cache"
elif [[ -f $state/$id/apt-cache ]]; then
  proxy=$(cat "$state/$id/apt-cache")
  validate_proxy
fi
echo "If interrupted, retry with CTID=$id RENDER=$node BRIDGE=$bridge bash $0 resume"
if [[ $(pct status "$id") == 'status: stopped' ]]; then pct start "$id"; fi
addr=''
for i in {1..60}; do
  addr=$(run ip -4 -o addr show dev eth0 scope global 2>/dev/null | awk 'NR==1{split($4,a,"/");print a[1]}') || :
  [[ -z $addr ]] || break
  sleep 2
done
[[ -n $addr ]] || die 'Check DHCP and bridge, then resume'
run test -c "$node"
run test -c /dev/kfd
run install -d -m 700 /root/.ssh
run test ! -e /etc/polystratalxc-revoked || die 'Key revoked'
if [[ $proxy == off ]]; then
  run rm -f /etc/apt/apt.conf.d/90polystratalxc-cache
elif [[ -n $proxy ]]; then
  [[ $proxy == *:* ]] || proxy="$proxy:3142"
  echo "Guest APT HTTP cache: $proxy (HTTPS direct)"
  run bash -ec '
    conf=/etc/apt/apt.conf.d/90polystratalxc-cache
    printf "Acquire::http::Proxy \"%s\";\nAcquire::https::Proxy \"DIRECT\";\n" "$1" > "$conf"
    chmod 644 "$conf"
    apt-config shell HTTP Acquire::http::Proxy HTTPS Acquire::https::Proxy
  ' _ "http://$proxy/"
fi
run bash -c 'set -e
export DEBIAN_FRONTEND=noninteractive
apt-get -o Acquire::Retries=3 -o APT::Update::Error-Mode=any update
apt-get install -y tzdata openssh-server python3 python3-venv git curl ca-certificates pciutils mesa-vulkan-drivers vulkan-tools
ln -snf /usr/share/zoneinfo/Australia/Hobart /etc/localtime
echo Australia/Hobart > /etc/timezone
unset TZ
test "$(date -d 2026-01-15 +%z)" = +1100
test "$(date -d 2026-07-15 +%z)" = +1000
date "+%F %T %Z %z"
getent group 44 | grep -q "^video:"
id -u inference >/dev/null 2>&1 || useradd -m -s /bin/bash inference
usermod -aG video inference
install -d /etc/ssh/sshd_config.d
printf "%s\n" "PermitRootLogin prohibit-password" "PasswordAuthentication no" "KbdInteractiveAuthentication no" "PubkeyAuthentication yes" > /etc/ssh/sshd_config.d/00-polystrata.conf
ssh-keygen -A
install -d /run/sshd
sshd_path=/usr/sbin/sshd
"$sshd_path" -t
"$sshd_path" -T | grep -x "passwordauthentication no"
systemctl enable --now ssh
systemctl restart ssh'
pct push "$id" "$state/$id/key" /root/.ssh/omp-polystrata.pub --perms 0600
run bash -c 'set -e
cd /root/.ssh
touch authorized_keys
chmod 600 authorized_keys
grep -Fxf omp-polystrata.pub authorized_keys >/dev/null || cat omp-polystrata.pub >> authorized_keys
echo "$1" > /etc/polystratalxc-id' _ "$token"
pub=$(run awk '{print $1,$2}' /etc/ssh/ssh_host_ed25519_key.pub)
echo "Run in the project directory on agentic:"
echo "bash psx pair $addr $pub"
