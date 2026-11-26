#!/bin/bash
set -euo pipefail

MODELS_DIR=~/Strata/Strata-data/models

usage() {
    cat <<EOF
Usage: $0 --model <model> [--gpu <ids>]

Available models:
  iq4_xs-v31   (unsloth-UD-IQ4_XS-v31, drafting: auto)
  q4_k_xl      (unsloth-UD-Q4_K_XL,    drafting: mtp)
  q5_k_xl      (unsloth-UD-Q5_K_XL,    drafting: mtp)
  q6_k_xl      (unsloth-UD-Q6_K_XL,    drafting: mtp)
  q8_k_xl      (unsloth-UD-Q8_K_XL,    drafting: mtp)
EOF
    exit "${1:-0}"
}

MODEL=""
GPU="0,1"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --model) MODEL="$2"; shift 2 ;;
        --gpu)   GPU="$2";   shift 2 ;;
        -h|--help) usage ;;
        *) echo "Unknown option: $1" >&2; usage 1 ;;
    esac
done

if [[ -z "$MODEL" ]]; then
    echo "Error: --model is required" >&2
    usage 1
fi

case "$MODEL" in
    iq4_xs-v31) MODEL_PATH="$MODELS_DIR/unsloth-UD-IQ4_XS-v31/"; DRAFTING="auto" ;;
    q4_k_xl)    MODEL_PATH="$MODELS_DIR/unsloth-UD-Q4_K_XL";     DRAFTING="mtp"  ;;
    q5_k_xl)    MODEL_PATH="$MODELS_DIR/unsloth-UD-Q5_K_XL";     DRAFTING="mtp"  ;;
    q6_k_xl)    MODEL_PATH="$MODELS_DIR/unsloth-UD-Q6_K_XL";     DRAFTING="mtp"  ;;
    q8_k_xl)    MODEL_PATH="$MODELS_DIR/unsloth-UD-Q8_K_XL";     DRAFTING="mtp"  ;;
    *) echo "Error: unknown model '$MODEL'" >&2; usage 1 ;;
esac

exec /home/alvise/.local/bin/strata launch \
    --model-path "$MODEL_PATH" \
    --context 256k \
    --kv int8 \
    --vision off \
    --parallel 1 \
    --gpu "$GPU" \
    --access lan \
    --port 8000 \
    --no-tui \
    --no-api-key \
    --mtp on \
    --listen 192.168.1.200 \
    --draft-vocab en \
    --drafting "$DRAFTING" \
    --set STRATA_PIPELINE_AUTO=0 \
    --backend intel
