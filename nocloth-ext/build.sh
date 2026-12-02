#!/usr/bin/env bash
set -euo pipefail
export PS5_PAYLOAD_SDK=/opt/ps5-payload-sdk
CC="$PS5_PAYLOAD_SDK/bin/prospero-clang"

cd "$(dirname "$0")"
python3 gen_patches.py
"$CC" -Wall -Wextra -O2 -o nocloth-ext.elf nocloth_loader.c
ls -lh nocloth-ext.elf
