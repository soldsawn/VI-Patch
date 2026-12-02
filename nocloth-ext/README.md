# No Clothing Extended (`v3.0`)

Extended version of `VI-Patch`'s **No clothing** patch for **Grand Theft Auto VI (`PPSA38500 v01.002.001`)**.

## Hotkeys
- **`D-pad Down` (hold) + `R3`**: Toggle clothing for **both Jason and Lucia simultaneously** (with independent per-ped snapshots and a generalized re-dress guard; preserves Mandy/Vicky support on the active player).
- **`D-pad Up` (hold) + `R3`**: Toggle clothing for **nearby NPCs** (up to 24 NPCs, 2-pass proximity scan prioritizing the player's immediate 32m × 32m sector, clothes-only `mode=0` strip with snapshot restore).
  - *Note:* Modular-wardrobe NPCs keep their face/hair/body; single-mesh/uniform NPCs whose face/body are tied to their outfit set may lose their face while stripped and restore it when toggled back off.

## Files
- `nocloth_ext.S` — x86-64 assembly for the 5 code caves (`0x8f69800`, `0x8f6b9a0`, `0x8f6ae00`, `0x8f6ae80`, `0x8f6b5a0`).
- `gen_patches.py` — assembles & verifies RIP-relative targets via `capstone`, generates `nocloth_patches.h`, `PPSA38500_nocloth_ext.xml`, and updates `../src/PPSA38500.xml` and `../src/patches.h`.
- `nocloth_loader.c` — standalone PS5 ELF payload (`nocloth-ext.elf`) that hot-patches a running `PPSA38500` process.
- `build.sh` — builds `nocloth-ext.elf` via `/opt/ps5-payload-sdk/bin/prospero-clang`.
- `deploy.py` — sends `nocloth-ext.elf` to PS5 `elfldr` (`<ip>:9021`).

## Build & Deploy
```bash
# In WSL (Ubuntu-24.04 with ps5-payload-sdk)
./build.sh

# Send to PS5 (e.g. 192.168.1.152:9021)
python3 deploy.py 192.168.1.152
```
