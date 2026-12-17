#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
for f in psx scripts/*.sh tests/*.sh; do bash -n "$f"; done
sed -n "/^asuser bash -s .*INNER'/,/^INNER$/p" scripts/guest.sh | sed '1d;$d' | bash -n
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
export HOME=$temp
mkdir "$temp/bin"
export PATH="$temp/bin:$PATH"
cat > "$temp/bin/ssh" <<'MOCK'
#!/bin/bash
[[ "$*" == *StrictHostKeyChecking=yes* && "$*" == *IdentitiesOnly=yes* && "$*" == *root@192.0.2.* ]] || exit 2
[[ "$*" != *192.0.2.2* ]] || exit 255
MOCK
chmod +x "$temp/bin/ssh"
a=$(bash psx key)
[[ $(bash psx key) == "$a" && $a == ssh-ed25519* ]]
[[ $(stat -c %a "$HOME/.ssh/polystratalxc/omp") == 600 ]]
ssh-keygen -q -N '' -t ed25519 -f "$temp/server"
read -r type pub _ < "$temp/server.pub"
reject(){ if "$@" >/dev/null 2>&1; then echo "Expected rejection of $1"; exit 1; fi; }
reject bash psx ssh true
reject bash psx pair 999.1.1.1 "$type" "$pub"
reject bash psx pair 192.0.2.2 "$type" "$pub"
[[ ! -f $HOME/.ssh/polystratalxc/peer ]]
bash psx pair 192.0.2.1 "$type" "$pub"
reject bash psx pair 192.0.2.1 "$type" "$(awk '{print $2}' <<<"$a")"
bash psx ssh true
sed -n "/^bash psx ssh .*GUEST'/,/^GUEST$/p" scripts/lan.sh | sed '1d;$d' | bash -n
python3 tests/bench_test.py
python3 tests/host_test.py
python3 tests/omp_test.py
[[ $(TZ=Australia/Hobart date -d 2026-01-15 +%z) == +1100 && $(TZ=Australia/Hobart date -d 2026-07-15 +%z) == +1000 ]]
echo 'Passed local checks. No live PVE or Radeon tested.'
