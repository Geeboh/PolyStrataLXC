#!/usr/bin/env bash
# Run locally on the Proxmox node as root. No login to agentic or host SSH required.
set -euo pipefail
umask 077
export LC_ALL=C.UTF-8
die(){ echo "$*" >&2; exit 1; }
[[ $EUID == 0 ]] || die 'Use the Proxmox root console'
for c in pveversion pvesh pct pveam pvesm ssh-keygen ip python3 flock; do command -v "$c" >/dev/null || die "Missing $c"; done
readonly ram_gib=96 disk_gib=320 cores=16
readonly required_kib=$((disk_gib * 1024 * 1024))
mode=${1:-plan}
progress(){ printf '\n[%3ds] %s\n' "$SECONDS" "$*"; }
progress "Checking host, GPU, network and storage ($mode)"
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
if [[ $mode == resume || $mode == nesting ]]; then
  [[ $id =~ ^[1-9][0-9]{2,8}$ ]] || die "Set CTID for $mode"
else
  [[ $mode == plan || $mode == create ]] || die 'Use plan, create, nesting or resume'
  id=${id:-$(pvesh get /cluster/nextid)}
  [[ $id =~ ^[1-9][0-9]{2,8}$ ]] || die 'Invalid CTID'
  pvesh get /cluster/nextid --vmid "$id" >/dev/null || die 'ID in use'
fi
check_store(){
  pvesm status --content rootdir | awk -v s="$store" -v min="$required_kib" '$1==s && $3=="active" && $6~/^[0-9]+$/ && $6>=min{ok=1}END{exit !ok}' ||
    die "Choose active NVMe-backed rootdir storage with at least $disk_gib GiB available"
}
if [[ $mode == plan || $mode == create ]]; then
  echo "CT $id | unprivileged | nesting=1 | Ubuntu 24.04 | $cores vCPU | $ram_gib GiB RAM | $disk_gib GiB disk | DHCP $bridge | Australia/Hobart"
  echo "Select NVMe-backed storage. Check host memory headroom before confirming."
  awk '/^MemAvailable:/{printf "Current host memory available: %.1f GiB\n", $2/1048576}' /proc/meminfo
  [[ -z $store ]] || check_store
else
  echo "Checking CT $id without resizing"
fi
[[ $mode != plan ]] || exit 0
state=/var/lib/polystratalxc
mkdir -p -m 700 "$state"
exec 9>"$state/.$id.lock"
flock -n 9 || die "Another setup is using CT $id"
[[ ! -L $state/$id ]] || die 'Unexpected receipt symlink'
# Match the Ubuntu lab bootstrap while keeping the host receipt under umask 077.
guest_pct(){ (umask 022; exec 9>&-; exec pct "$@"); }
run(){ guest_pct exec "$id" -- "$@"; }
if [[ $mode == create ]]; then
  [[ -n $store ]] || read -rp 'Root disk storage name from the table above: ' store
  [[ $store =~ ^[a-zA-Z0-9_.-]+$ && $cache =~ ^[a-zA-Z0-9_.-]+$ ]] || die 'Invalid storage name'
  check_store
  if [[ -e $state/$id ]]; then
    [[ -d $state/$id ]] || die 'Unexpected receipt path'
    echo "CT $id is free. Its old setup record will be archived when you confirm."
  fi
  read -rp 'Paste the single public line from bash psx key: ' typ key rest
  [[ $typ == ssh-ed25519 && $key =~ ^[A-Za-z0-9+/]{68}$ ]] || die 'Expected one Ed25519 public key'
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  echo "$typ $key" > "$tmp/check"
  ssh-keygen -lf "$tmp/check"
  echo "restrict $typ $key omp-polystratalxc" > "$tmp/key"
  read -rp "Type $id to create the new guest on $store: " confirm
  [[ $confirm == "$id" ]] || die 'Cancelled'
  progress "Checking Ubuntu template and downloading if needed"
  pveam update
  template=$(pveam available --section system | awk '$2~/^ubuntu-24.04-standard_.*_amd64.tar./{print $2}' | sort -V | tail -1)
  [[ -n $template ]] || die 'Ubuntu 24.04 template unavailable'
  if ! pveam list "$cache" | awk '{print $1}' | grep -Fx "$cache:vztmpl/$template" >/dev/null; then
    pveam download "$cache" "$template"
  fi
  check_store  # Downloading the template may have used the same pool.
  token=$(cat /proc/sys/kernel/random/uuid)
  pvesh get /cluster/nextid --vmid "$id" >/dev/null || die "Cannot confirm CT $id is still free"
  if [[ -d $state/$id ]]; then
    archive=$(mktemp -d "$state/archive-$id-XXXXXXXX")
    mv -T "$state/$id" "$archive/receipt"
    echo "Archived previous setup record in $archive/receipt"
  fi
  # Save the new identity before pct create so interruption cannot orphan it.
  mkdir "$state/$id"
  cp "$tmp/key" "$state/$id/key"
  echo "$token" > "$state/$id/token"
  if [[ -n $proxy ]]; then printf '%s\n' "$proxy" > "$state/$id/apt-cache"; fi
  progress "Creating CT $id on $store with nesting enabled"
  guest_pct create "$id" "$cache:vztmpl/$template" --hostname "polystrata-$id" \
    --ostype ubuntu --features nesting=1 --start 1 \
    --timezone Australia/Hobart --unprivileged 1 --cores "$cores" --memory "$((ram_gib * 1024))" --swap 0 --rootfs "$store:$disk_gib" \
    --net0 "name=eth0,bridge=$bridge,ip=dhcp,type=veth" --onboot 0 \
    --description "PolyStrataLXC-$token" --dev0 "path=/dev/kfd,gid=44,mode=0660" \
    --dev1 "path=$node,gid=44,mode=0660"
fi
progress "Verifying CT $id identity and nesting"
token=$(cat "$state/$id/token")
[[ $token =~ ^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$ ]] || die "Invalid receipt for CT $id"
# Read structured fields instead of matching the human-readable pct output.
cfg=$(pvesh get "/nodes/$(hostname -s)/lxc/$id/config" --output-format json)
features=$(python3 -c '
import json,sys
cfg=json.load(sys.stdin)
ct,token=sys.argv[1:]
if str(cfg.get("description","")).strip() != "PolyStrataLXC-"+token:
    sys.exit("Guest identity mismatch for CT "+ct+". Check the Proxmox Notes against the saved receipt. No changes made by resume.")
if cfg.get("hostname") != "polystrata-"+ct:
    sys.exit("Unexpected hostname for CT "+ct)
if str(cfg.get("unprivileged")) not in ("1","True"):
    sys.exit("Expected an unprivileged guest")
parts=[p for p in (cfg.get("features") or "").split(",") if p]
if "nesting=1" not in parts:
    print(",".join([p for p in parts if not p.startswith("nesting=")]+["nesting=1"]))
' "$id" "$token" <<<"$cfg")
if [[ -n $features ]]; then
  guest_pct set "$id" --features "$features"
  echo "Configured CT $id with $features"
  if [[ $(pct status "$id") == 'status: running' ]]; then
    echo "Restart CT $id when convenient for nesting to take effect. No automatic restart."
  fi
else
  echo "CT $id already has nesting=1 configured."
fi
[[ $mode != nesting ]] || exit 0
if [[ -n $proxy ]]; then
  printf '%s\n' "$proxy" > "$state/$id/apt-cache"
elif [[ -f $state/$id/apt-cache ]]; then
  proxy=$(cat "$state/$id/apt-cache")
  validate_proxy
fi
echo "If interrupted, retry with CTID=$id RENDER=$node BRIDGE=$bridge bash $0 resume"
if [[ $(pct status "$id") == 'status: stopped' ]]; then
  progress "Starting CT $id"
  guest_pct start "$id"
fi
# This payload runs only inside the verified guest. No extra packages required.
repair_eth0=$(cat <<'GUEST_NETWORK'
set -eu
export LC_ALL=C
ip link show dev eth0 >/dev/null
ip link set dev eth0 up
ip -br link show dev eth0
if systemctl is-active --quiet NetworkManager && command -v nmcli >/dev/null &&
    nmcli -g GENERAL.STATE device show eth0 | grep -Eq '^[1-9][0-9]'; then
  echo "DHCP manager: NetworkManager"
  timeout 15 nmcli --wait 10 device connect eth0
elif command -v ifquery >/dev/null && ifquery --list | grep -Fxq eth0 &&
     ! systemctl is-active --quiet systemd-networkd; then
  echo "DHCP manager: ifupdown"
  systemctl enable networking.service
  timeout 20 ifup eth0
else
  echo "DHCP manager: systemd-networkd"
  systemctl enable systemd-networkd.service
  timeout 15 systemctl start systemd-networkd.service
  # PVE writes eth0.network on Ubuntu. Give it priority over our last-resort profile.
  if [[ ! -s /etc/systemd/network/eth0.network ]] &&
     ! networkctl --no-pager status eth0 2>/dev/null | grep -Eq 'Network File: +/'; then
    fallback=/etc/systemd/network/zz-polystratalxc-eth0.network
    if [[ ! -e $fallback && ! -L $fallback ]]; then
      echo "No matching networkd profile. Installing low-priority DHCP fallback for eth0."
      install -d -m 755 /etc/systemd/network
      printf '%s\n' '[Match]' 'Name=eth0' '[Network]' 'DHCP=ipv4' '[DHCPv4]' 'ClientIdentifier=mac' > "$fallback"
      chmod 644 "$fallback"
    fi
  fi
  timeout 10 networkctl reload
  timeout 10 networkctl reconfigure eth0
fi
GUEST_NETWORK
)
diagnose_network(){
  progress "No usable IPv4 address. CT $id network diagnostics follow"
  ip -br link show dev "$bridge" || :
  pct config "$id" | grep -E '^(net0|features):' || :
  run bash -c '
    ip -br link
    ip -4 address show dev eth0
    ip -4 route
    systemctl --no-pager --failed
    networkctl --no-pager status eth0
    journalctl --no-pager -b -u systemd-networkd -u networking -u NetworkManager -n 25
  ' || :
}
addr=''
wait_start=$SECONDS
repair_done=0
for i in {1..60}; do
  if (( (i-1) % 5 == 0 )); then
    progress "Waiting for DHCP on $bridge / eth0 ($((SECONDS-wait_start))s elapsed, attempt $i/60)"
  fi
  addr=$(run ip -4 -o addr show dev eth0 scope global 2>/dev/null |
    awk '$3=="inet" && $4 !~ /^169[.]254[.]/ && $0 !~ / tentative| dadfailed/ {split($4,a,"/");print a[1];exit}') || addr=''
  [[ -z $addr ]] || break
  if (( i == 4 || (i == 11 && repair_done == 0) )); then
    if ! python3 -c '
import json,sys
net=json.load(sys.stdin).get("net0","").split(",")
sys.exit(0 if "name=eth0" in net and "ip=dhcp" in net and "link_down=1" not in net else 1)
' <<<"$cfg"; then
      diagnose_network
      die "Proxmox net0 is not an enabled DHCP eth0. No guest network settings changed."
    fi
    progress "Raising guest eth0 and activating its DHCP client"
    if run bash -c "$repair_eth0"; then
      repair_done=1
    else
      progress "Network activation returned an error. Continuing to check for a lease."
    fi
  fi
  sleep 2
done
if [[ -z $addr ]]; then
  diagnose_network
  die "DHCP failed on CT $id. Check the diagnostics above, bridge, VLAN and DHCP server. Resume without recreating."
fi
progress "CT $id has $addr. Checking GPU devices and configuring APT"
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
progress "Updating packages and installing guest dependencies"
run bash -c 'set -e
export DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8 LC_ALL=C.UTF-8
apt-get -o Acquire::Retries=3 -o APT::Update::Error-Mode=any update
apt-get install -y locales
echo "Generating Australian and US English UTF-8 locales"
for loc in en_AU en_US; do
  grep -Eq "^[[:space:]]*${loc}[.]UTF-8[[:space:]]+UTF-8([[:space:]]|$)" /etc/locale.gen ||
    printf "\n%s.UTF-8 UTF-8\n" "$loc" >> /etc/locale.gen
done
locale-gen
for loc in en_AU en_US; do
  test "$(LC_ALL=$loc.UTF-8 locale charmap)" = UTF-8
done
update-locale LANG=en_AU.UTF-8
export LANG=en_AU.UTF-8
unset LC_ALL
apt-get install -y tzdata openssh-server python3 python3-venv git curl ca-certificates pciutils mesa-vulkan-drivers vulkan-tools
echo "Configuring Australia/Hobart, GPU permissions and SSH"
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
progress "Installing the OMP public key"
pct push "$id" "$state/$id/key" /root/.ssh/omp-polystrata.pub --perms 0600
run bash -c 'set -e
cd /root/.ssh
touch authorized_keys
chmod 600 authorized_keys
grep -Fxf omp-polystrata.pub authorized_keys >/dev/null || cat omp-polystrata.pub >> authorized_keys
echo "$1" > /etc/polystratalxc-id' _ "$token"
pub=$(run awk '{print $1,$2}' /etc/ssh/ssh_host_ed25519_key.pub)
progress "CT $id ready for SSH pairing. Run in the project directory on agentic:"
echo "bash psx pair $addr $pub"
