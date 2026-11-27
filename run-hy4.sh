#!/bin/bash
# Launch Tencent Hy4-Flash (SQ-128) with `strata launch`, same style as run-unsloth.sh.
#
# strata launch builds the same chain the desktop app uses:
#   strata_control.runtime (host) -> serve.server --config <profile.json> -> strata-hy4 --serve ...
#
# Why this script writes the installed config itself:
#   strata launch reuses the installed config (INSTALLED) only when its context and picture choice
#   match the request. Otherwise it reruns Strata's installer, which writes a config that does not
#   work on this PC (2x Arc Pro B70): `--layer-split auto` (strata-hy4 0.1.67 refuses it),
#   `--vram-experts-gb` (fills the VRAM until decode runs out of memory) and no
#   UR_L0_USM_RESIDENT=1 (a ~68 GB copy of the VRAM in system RAM: the machine froze).
#   So the script derives the config from the tuned base (hy4/base-128k-vision.json, the
#   2026-11-26 tuning) and puts it in place first: strata then finds it "already installed
#   with these choices" and starts it as is. The desktop app reads the same file.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE="$HERE/hy4/base-128k-vision.json"
INSTALLED=~/.local/share/strata/install/strata-hy4-flash-sq-128.json

usage() {
    cat <<EOF
Usage: $0 [--context 128k|256k] [--vision on|off] [--gpu <ids>] [--plan]

  --context   128k or 256k (default: 256k)
  --vision    on|off (default: off at 256k, on at 128k)
  --gpu       GPU ids (default: 0,1)
  --plan      show the config and what strata would do, change and start nothing

Memory settings per context (main card = the one with the trunk, buffers and KV):
  128k  HY4S_VRAM_EXPERTS_GB=15  --ram-experts-gb 61                          (tested 2026-11-26/27)
  256k  HY4S_VRAM_EXPERTS_GB=14  --ram-experts-gb 64  --kv-host-above 262144
        Above 131072 tokens the engine puts the sparse-attention KV (~3.6 GB at 256k) in host
        RAM by default (sy_main.cpp: kv_host_above); --kv-host-above keeps it in VRAM.
EOF
    exit "${1:-0}"
}

CONTEXT="256k"
VISION=""
GPU="0,1"
PLAN=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --context) CONTEXT="$2"; shift 2 ;;
        --vision)  VISION="$2";  shift 2 ;;
        --gpu)     GPU="$2";     shift 2 ;;
        --plan)    PLAN=1;       shift ;;
        -h|--help) usage ;;
        *) echo "Unknown option: $1" >&2; usage 1 ;;
    esac
done

case "$CONTEXT" in
    128k) TOKENS=131072; VRAM_EXPERTS=15; RAM_EXPERTS=61.00; KV_HOST_ABOVE="";     : "${VISION:=on}"  ;;
    256k) TOKENS=262144; VRAM_EXPERTS=14; RAM_EXPERTS=64.00; KV_HOST_ABOVE=262144; : "${VISION:=off}" ;;
    *) echo "Error: --context must be 128k or 256k" >&2; usage 1 ;;
esac
case "$VISION" in
    on|off) ;;
    *) echo "Error: --vision must be on or off" >&2; usage 1 ;;
esac

if [[ ! -f "$BASE" ]]; then
    echo "Error: tuned base config $BASE not found." >&2
    exit 1
fi

# The GPUs can hold one model at a time: refuse if an engine is already serving
# (for example one started by the desktop app, which `stop.sh` cannot stop).
if [[ $PLAN -eq 0 ]] && pgrep -af '/strata(-[a-z0-9]+)? --serve' >/dev/null; then
    echo "Error: a Strata engine is already running:" >&2
    pgrep -af '/strata(-[a-z0-9]+)? --serve' | cut -c1-200 >&2
    echo "Stop it first (./stop.sh, or close the model in the desktop app)." >&2
    exit 1
fi

# Derive the config from the base and (unless --plan) install it, backing up a config this
# script did not write (for example one the installer or the desktop app rewrote).
python3 - "$BASE" "$INSTALLED" "$TOKENS" "$VISION" "$RAM_EXPERTS" "$VRAM_EXPERTS" "$PLAN" "$KV_HOST_ABOVE" <<'PY'
import json, os, sys, time
base, installed, tokens, vision, ram, vram, plan, kv_host_above = sys.argv[1:9]
cfg = json.load(open(base))
args = list(cfg["args"])

def drop(flag):
    global args
    if flag in args:
        i = args.index(flag)
        del args[i:i + 2]

def put(flag, value):
    if flag in args:
        args[args.index(flag) + 1] = value
    else:
        args.extend([flag, value])

vision_path = None
if "--vision" in args:
    vision_path = args[args.index("--vision") + 1]
for bad in ("--layer-split", "--vram-experts-gb"):   # never: see the script header
    drop(bad)
cfg.pop("layer_split", None)
put("--max-context", tokens)
drop("--vision")
if vision == "on":
    if not vision_path:
        sys.exit("Error: the base config has no --vision file to turn pictures on with.")
    i = args.index("--ram-experts-gb") if "--ram-experts-gb" in args else len(args)
    args[i:i] = ["--vision", vision_path]
put("--ram-experts-gb", ram)
user_args = ["--ram-experts-gb", ram]
drop("--kv-host-above")
if kv_host_above:
    put("--kv-host-above", kv_host_above)
    user_args += ["--kv-host-above", kv_host_above]
cfg["args"] = args
cfg["args_written"] = list(args)
cfg["user_args"] = user_args
cfg["env"] = dict(cfg.get("env") or {}, HY4S_VRAM_EXPERTS_GB=vram)
cfg["ui_vision_enabled"] = vision == "on"
cfg["aliases"] = ["hy4", "local"]     # other model names the server answers to (like llama-server --alias)
cfg["written_by"] = "run-hy4.sh"

if plan == "1":
    print("config that would be installed in", installed)
    print("  args:", " ".join(a if not a.startswith("/") else os.path.basename(a) for a in args))
    print("  env: ", cfg["env"])
    sys.exit(0)

if os.path.exists(installed):
    try:
        old = json.load(open(installed))
    except ValueError:
        old = {}
    if old.get("written_by") != "run-hy4.sh":
        backup = f"{installed}.before-run-hy4-{time.strftime('%Y%m%d-%H%M%S')}"
        os.replace(installed, backup)
        print("previous installed config saved as", backup)
tmp = installed + ".tmp"
with open(tmp, "w") as f:
    json.dump(cfg, f, indent=1)
os.replace(tmp, installed)
print(f"installed config: context {tokens}, pictures {vision}, VRAM experts {vram} GiB, RAM experts {ram} GB")
PY

PLAN_ARG=()
[[ $PLAN -eq 1 ]] && PLAN_ARG=(--plan)
EXTRA_SET=()
[[ -n "$KV_HOST_ABOVE" ]] && EXTRA_SET=(--set kv-host-above="$KV_HOST_ABOVE")

exec /home/alvise/.local/bin/strata launch \
    --family hy4-flash \
    --model sq-128 \
    --save-preset hy4-sq128 \
    --context "$TOKENS" \
    --vision "$VISION" \
    --gpu "$GPU" \
    --backend intel \
    --access address \
    --listen 192.168.1.200 \
    --port 8000 \
    --no-api-key \
    --no-tui \
    --set ram-experts-gb="$RAM_EXPERTS" \
    --set HY4S_WARM_GB=24 \
    --set HY4S_VRAM_EXPERTS_GB="$VRAM_EXPERTS" \
    --set HY4S_GRAPH=0 \
    --set UR_L0_USM_RESIDENT=1 \
    "${EXTRA_SET[@]}" \
    "${PLAN_ARG[@]}"
