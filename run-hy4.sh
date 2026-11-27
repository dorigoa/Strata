#!/bin/bash
# Launch Tencent Hy4-Flash (SQ-128) with `strata launch`, same style as run-unsloth.sh.
#
# strata launch builds the same chain the desktop app uses:
#   strata_control.runtime (host) -> serve.server --config <profile.json> -> strata-hy4 --serve ...
# The profile lands in ~/.local/state/strata/launch/<preset>.json.
set -euo pipefail

usage() {
    cat <<EOF
Usage: $0 [--gpu <ids>] [--context <size>] [--vision on|off] [--plan]

  --gpu       GPU ids (default: 0,1)
  --context   context size: 32k, 64k, 128k (default: 128k)
  --vision    on|off (default: on)
  --plan      show what strata would do, start nothing
EOF
    exit "${1:-0}"
}

GPU="0,1"
CONTEXT="128k"
VISION="on"
PLAN=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        --gpu)     GPU="$2";     shift 2 ;;
        --context) CONTEXT="$2"; shift 2 ;;
        --vision)  VISION="$2";  shift 2 ;;
        --plan)    PLAN=(--plan); shift ;;
        -h|--help) usage ;;
        *) echo "Unknown option: $1" >&2; usage 1 ;;
    esac
done

# The GPUs can hold one model at a time: refuse if an engine is already serving
# (for example one started by the desktop app, which `stop.sh` cannot stop).
if [[ ${#PLAN[@]} -eq 0 ]] && pgrep -af '/strata(-[a-z0-9]+)? --serve' >/dev/null; then
    echo "Error: a Strata engine is already running:" >&2
    pgrep -af '/strata(-[a-z0-9]+)? --serve' | cut -c1-200 >&2
    echo "Stop it first (./stop.sh, or close the model in the desktop app)." >&2
    exit 1
fi

exec /home/alvise/.local/bin/strata launch \
    --family hy4-flash \
    --model sq-128 \
    --save-preset hy4-sq128 \
    --context "$CONTEXT" \
    --vision "$VISION" \
    --gpu "$GPU" \
    --backend intel \
    --access address \
    --listen 192.168.1.200 \
    --port 8000 \
    --no-api-key \
    --no-tui \
    --set ram-experts-gb=61.00 \
    --set HY4S_WARM_GB=24 \
    --set HY4S_VRAM_EXPERTS_GB=15 \
    --set HY4S_GRAPH=0 \
    --set UR_L0_USM_RESIDENT=1 \
    "${PLAN[@]}"
