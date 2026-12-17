#!/usr/bin/env bash
# Run on agentic. Give only the verified model ID and tested context.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
model=${1:?Pass the verified model ID}
ctx=${2:-8192}
d=$HOME/.ssh/polystratalxc
read -r client _ addr _ <<<"$(bash psx ssh 'echo "$SSH_CONNECTION"')"
[[ $client =~ ^[0-9.]+$ && $addr =~ ^[0-9.]+$ && $addr == "$(awk '{print $4}' "$d/peer")" ]] || exit 1
bash psx ssh "bash -s -- $client $addr" <<'GUEST'
set -euo pipefail
umask 077
test -s /etc/polystratalxc-id
test "$(ss -H -ltn 'sport = :8080' | awk '{print $4}')" = 127.0.0.1:8080 || { echo 'Require only 127.0.0.1:8080'; exit 1; }
dir=/etc/polystratalxc
if [[ ! -d $dir ]]; then
  ! command -v nginx >/dev/null || { echo 'Existing nginx. Review manually.'; exit 1; }
  mkdir -m 700 "$dir"
fi
cd "$dir"
if [[ ! -s token ]]; then openssl rand -hex 32 > token; fi
if [[ ! -s lan.crt ]]; then
  openssl req -x509 -newkey rsa:3072 -nodes -days 365 -subj /CN=polystratalxc \
    -addext "subjectAltName=IP:$2" -out lan.crt -keyout lan.key 2>/dev/null
fi
openssl x509 -in lan.crt -noout -checkip "$2" | grep -F 'does match'
if ! command -v nginx >/dev/null; then
  export DEBIAN_FRONTEND=noninteractive
  # Prevent package post-install from starting a default listener.
  systemctl mask nginx.service
  apt-get install -y nginx
  systemctl unmask nginx.service
fi
if [[ -L /etc/nginx/sites-enabled/default && $(readlink -f /etc/nginx/sites-enabled/default) == /etc/nginx/sites-available/default ]]; then
  unlink /etc/nginx/sites-enabled/default
fi
cat > /etc/nginx/conf.d/polystratalxc.conf <<CONF
server {
    listen $2:8443 ssl;
    ssl_certificate $dir/lan.crt;
    ssl_certificate_key $dir/lan.key;
    allow $1;
    deny all;
    access_log /var/log/nginx/polystrata.log combined;
    client_max_body_size 8m;
    location /v1/ {
        if (\$http_authorization != "Bearer $(cat token)") { return 401; }
        proxy_set_header Authorization "";
        proxy_http_version 1.1;
        proxy_buffering off;
        proxy_read_timeout 600s;
        proxy_pass http://127.0.0.1:8080;
    }
    location / { return 404; }
}
CONF
chmod 600 /etc/nginx/conf.d/polystratalxc.conf
nginx -t
systemctl enable nginx
systemctl restart nginx
GUEST
bash psx ssh 'cat /etc/polystratalxc/lan.crt' > "$d/lan.crt"
bash psx ssh 'cat /etc/polystratalxc/token' > "$d/token"
source scripts/omp-env.sh
SSL_CERT_FILE="$d/lan.crt" python3 scripts/connect-omp.py connect --model "$model" --context "$ctx" --url "https://$addr:8443/v1"
