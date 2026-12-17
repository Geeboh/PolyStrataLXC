# Source in the OMP user's shell on agentic. Do not run under shell tracing.
export NODE_EXTRA_CA_CERTS="$HOME/.ssh/polystratalxc/lan.crt"
POLYSTRATA_API_KEY=$(cat "$HOME/.ssh/polystratalxc/token") || return 1
export POLYSTRATA_API_KEY
