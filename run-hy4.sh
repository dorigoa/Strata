#!/bin/bash
# Launch Tencent Hy4-Flash (SQ-128) with `strata launch`, same style as run-unsloth.sh.
#
# strata launch builds the same chain the desktop app uses:
#   strata_control.runtime (host) -> serve.server --config <profile.json> -> strata-hy4 --serve ...
# The profile lands in ~/.local/state/strata/launch/<preset>.json.
#
# Context and pictures are NOT options here on purpose. They are read from the installed,
# hand-tuned config (INSTALLED below). If strata launch is asked for a different context or
# picture choice, it reruns Strata's installer, which overwrites that config and, on two Intel
# cards, adds `--layer-split auto`: the strata-hy4 0.1.67 engine refuses it ("unknown arg
# --layer-split") and the start fails. To change context or pictures, tune the installed
# config by hand first (keep a backup), then run this script.
set -euo pipefail

INSTALLED=~/.local/share/strata/install/strata-hy4-flash-sq-128.json

usage() {
    cat <<EOF
Usage: $0 [--gpu <ids>] [--plan]

  --gpu       GPU ids (default: 0,1)
  --plan      show what strata would do, start nothing

Context and pictures come from $INSTALLED.
EOF
    exit "${1:-0}"
}

GPU="0,1"
PLAN=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        --gpu)     GPU="$2";     shift 2 ;;
        --plan)    PLAN=(--plan); shift ;;
        --context|--vision)
            echo "Error: $1 is no longer an option: a different value makes strata reinstall Hy4 and break its config." >&2
            echo "Context and pictures are read from $INSTALLED." >&2
            exit 1 ;;
        -h|--help) usage ;;
        *) echo "Unknown option: $1" >&2; usage 1 ;;
    esac
done

if [[ ! -f "$INSTALLED" ]]; then
    echo "Error: $INSTALLED not found: install Hy4-Flash SQ-128 first (desktop app or strata launch)." >&2
    exit 1
fi

# Read context (tokens) and picture choice from the installed config; refuse a config the engine cannot run.
read -r CONTEXT VISION LAYER_SPLIT < <(python3 - "$INSTALLED" <<'PY'
import json, sys
cfg = json.load(open(sys.argv[1]))
args = cfg.get("args") or []
ctx = args[args.index("--max-context") + 1] if "--max-context" in args else ""
vision = "on" if "--vision" in args else "off"
split = "yes" if ("--layer-split" in args or cfg.get("layer_split")) else "no"
print(ctx, vision, split)
PY
)

if [[ -z "$CONTEXT" ]]; then
    echo "Error: no --max-context in $INSTALLED." >&2
    exit 1
fi
if [[ "$LAYER_SPLIT" == "yes" ]]; then
    echo "Error: $INSTALLED asks for --layer-split, which the strata-hy4 engine refuses." >&2
    echo "Strata's installer probably rewrote it; the previous version is in ${INSTALLED}.bak." >&2
    echo "Restore it (or remove --layer-split and \"layer_split\" by hand), then run this again." >&2
    exit 1
fi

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
