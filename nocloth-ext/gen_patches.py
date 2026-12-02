#!/usr/bin/env python3
"""
Assemble nocloth_ext.S, verify cave sizes & RIP-relative targets via capstone,
and generate nocloth_patches.h + PPSA38500_nocloth_ext.xml.
"""
import os
import re
import subprocess
import sys
try:
    from capstone import Cs, CS_ARCH_X86, CS_MODE_64
except ImportError:
    Cs = None

HERE = os.path.dirname(os.path.abspath(__file__))
VIPATCH_H = os.path.join(HERE, "..", "src", "patches.h")


def run_binutil(cmd):
    if os.name == "nt":
        # Convert Windows paths in cmd to WSL /mnt/... paths
        wsl_cmd = []
        for a in cmd:
            if len(a) >= 3 and a[1:3] == ":\\":
                drive = a[0].lower()
                rest = a[3:].replace("\\", "/")
                wsl_cmd.append(f"/mnt/{drive}/{rest}")
            else:
                wsl_cmd.append(a)
        subprocess.check_call(["wsl", "-d", "Ubuntu-24.04", "--"] + wsl_cmd)
    else:
        subprocess.check_call(cmd)

CAVES = [
    (".cave_entry", 0x8f69800, 0x27f, "No clothing ext: entry & snap finder"),
    (".cave_extra", 0x8f6b9a0, 608,   "No clothing ext: protagonist loop"),
    (".cave_guard",       0x8f6ae00, 128, "No clothing ext: generalized re-dress guard"),
    (".cave_npcs",        0x8f6ae80, 384, "No clothing ext: nearby NPCs loop"),
    (".cave_npc_restore", 0x8f6b594, 432, "No clothing ext: NPC strip+restore helpers"),
]

HOOKS = [
    # 0x6c7c1fb: call 0x1050 (e8 50 4e 38 f9) -> jmp 0x8f69800 (e9 00 d6 2e 02)
    (0x6c7c1fb, bytes.fromhex("e8504e38f9"), bytes([0xe9]) + (0x8f69800 - (0x6c7c1fb + 5)).to_bytes(4, "little", signed=True)),
    # 0x5c38f5f: mov rdi, rbx; xor esi, esi (48 89 df 31 f6) -> jmp 0x8f6ae00
    (0x5c38f5f, bytes.fromhex("4889df31f6"), bytes([0xe9]) + (0x8f6ae00 - (0x5c38f5f + 5)).to_bytes(4, "little", signed=True)),
]

UNTOUCHED_G7_ADDRS = [0x8f69580, 0x8f6a000, 0x8f6a39e]

# Also preserve 0x8f69a7f..0x8f69b7c (254B) from stock g7[1] (offset 0x27f..0x37d)
STOCK_G7_KEEP_START = 0x8f69a7f
STOCK_G7_KEEP_OFFSET = 0x8f69a7f - 0x8f69800  # 0x27f


def extract_stock_g7():
    with open(VIPATCH_H, "r", encoding="utf-8") as f:
        txt = f.read()
    m = re.search(r"static const struct pline g7\[\] = \{(.*?)\};", txt, re.S)
    if not m:
        raise RuntimeError("Could not find g7[] in src/patches.h")
    entries = re.findall(r'\{(0x[0-9a-fA-F]+),\s*(\d+),\s*"([0-9a-fA-F]+)",\s*"([0-9a-fA-F]+)"\}', m.group(1))
    out = {}
    for addr_s, length_s, orig_s, patch_s in entries:
        out[int(addr_s, 16)] = (bytes.fromhex(orig_s), bytes.fromhex(patch_s))
    return out


def build_and_extract():
    ld_path = os.path.join(HERE, "nocloth_ext.ld")
    obj_path = os.path.join(HERE, "nocloth_ext.o")
    elf_path = os.path.join(HERE, "nocloth_ext.tmp.elf")
    asm_path = os.path.join(HERE, "nocloth_ext.S")

    with open(ld_path, "w", encoding="utf-8") as f:
        f.write("""
PAD_ARRAY         = 0xe063630;
PLAYER_PED_PTR    = 0xdcdbcb0;
PED_POOL_PTR      = 0xdcece80;
APP_MUTEX         = 0xb0f8b50;
APP_POOL_COUNT    = 0xb10656c;
APP_POOL_BASE     = 0xb106570;
FN_UNLOCK         = 0x1000;
FN_LOCK           = 0x1050;
FN_APP_CREATE     = 0x29a9870;
FN_APP_DESTROY    = 0x29abd90;
FN_APP_CLONE      = 0x29ac4b0;
FN_CAVE_MANDY_RET = 0x8f69630;
FN_CAVE_MV_CHECK  = 0x8f6a010;
FN_CAVE_MV_STRIP  = 0x8f6a000;
FN_CAVE_MV_STREAM = 0x8f696b4;
FN_CAVE_IS_VALID  = 0x8f69a7f;
FN_CAVE_COMMIT    = 0x8f69afc;
FN_CAVE_STRIP_ALL = 0x8f6a39e;
RET_HOOK_FRAME    = 0x6c7c200;
RET_REDRESS_SKIP  = 0x5c3900b;
RET_REDRESS_ORIG  = 0x5c38f64;
NPC_STATE         = 0xe7c7f00;
SECTIONS {
""")
        for sec, addr, _, _ in CAVES:
            f.write(f"  {sec} 0x{addr:x} : {{ *({sec}) }}\n")
        f.write("}\n")

    run_binutil(["as", "--64", "-o", obj_path, asm_path])
    run_binutil(["ld", "-T", ld_path, "-o", elf_path, obj_path])

    bins = {}
    for sec, addr, max_sz, desc in CAVES:
        bin_path = os.path.join(HERE, f"{sec[1:]}.bin")
        run_binutil(["objcopy", "-O", "binary", "-j", sec, elf_path, bin_path])
        with open(bin_path, "rb") as f:
            b = f.read()
        os.remove(bin_path)
        print(f"[OK] {sec:12s} @ 0x{addr:08x}: {len(b):3d} / {max_sz:3d} bytes ({desc})")
        if len(b) > max_sz:
            raise RuntimeError(f"Section {sec} exceeded budget: {len(b)} > {max_sz}")
        bins[addr] = b

    for p in (ld_path, obj_path, elf_path):
        if os.path.exists(p):
            os.remove(p)
    return bins


def verify_disasm(bins):
    if Cs is None:
        print("[WARN] capstone not installed; skipping disasm printout")
        return
    md = Cs(CS_ARCH_X86, CS_MODE_64)
    for sec, addr, _, _ in CAVES:
        b = bins[addr]
        print(f"\n=== Disassembly {sec} @ 0x{addr:08x} ===")
        for ins in md.disasm(b, addr):
            extra = ""
            if "rip" in ins.op_str:
                m = re.search(r"\[rip\s*([+-])\s*0x([0-9a-fA-F]+)\]", ins.op_str)
                if m:
                    sign = 1 if m.group(1) == "+" else -1
                    disp = int(m.group(2), 16)
                    target = ins.address + ins.size + sign * disp
                    extra = f"  ; -> 0x{target:x}"
            print(f"  {ins.address:08x}: {ins.mnemonic:8s} {ins.op_str}{extra}")


def emit_header(bins, stock_g7):
    lines = []
    # 1. Untouched stock g7 caves (0x8f69580, 0x8f6a000, 0x8f6a39e)
    for addr in UNTOUCHED_G7_ADDRS:
        orig, patch = stock_g7[addr]
        lines.append((addr, orig, patch, "stock g7 helper"))

    # 2. Stock g7[1] tail (0x8f69a7f..0x8f69b7c: is_inst_valid + commit_inst)
    orig1, patch1 = stock_g7[0x8f69800]
    tail_orig = orig1[STOCK_G7_KEEP_OFFSET:]
    tail_patch = patch1[STOCK_G7_KEEP_OFFSET:]
    lines.append((STOCK_G7_KEEP_START, tail_orig, tail_patch, "stock g7 is_inst_valid + commit_inst"))

    # 3. New caves
    for sec, addr, _, desc in CAVES:
        b = bins[addr]
        lines.append((addr, b"\x00" * len(b), b, desc))

    # 4. Hooks
    for addr, orig, patch in HOOKS:
        lines.append((addr, orig, patch, "hook"))

    hdr_path = os.path.join(HERE, "nocloth_patches.h")
    with open(hdr_path, "w", encoding="utf-8") as f:
        f.write("/* Auto-generated by gen_patches.py -- do not edit manually */\n")
        f.write("#pragma once\n#include <stddef.h>\n#include <stdint.h>\n\n")
        f.write("struct nc_pline { uint64_t rva; size_t len; const char *orig; const char *patch; const char *desc; };\n\n")
        f.write("static const struct nc_pline g_nocloth_ext[] = {\n")
        for addr, orig, patch, desc in lines:
            f.write(f'  {{0x{addr:x}, {len(patch)}, "{orig.hex()}", "{patch.hex()}", "{desc}"}},\n')
        f.write("};\n")
        # Also export stock g7[1] and g7[4] patched hex so loader can detect & upgrade from stock VI-Patch No clothing
        f.write(f'static const uint64_t STOCK_G7_ENTRY_RVA = 0x8f69800;\n')
        f.write(f'static const size_t   STOCK_G7_ENTRY_LEN = {len(patch1)};\n')
        _, p_guard = stock_g7[0x8f6ae00]
        f.write(f'static const uint64_t STOCK_G7_GUARD_RVA = 0x8f6ae00;\n')
        f.write(f'static const size_t   STOCK_G7_GUARD_LEN = {len(p_guard)};\n')
    print(f"\n[OK] Wrote {hdr_path}")

    xml_path = os.path.join(HERE, "PPSA38500_nocloth_ext.xml")
    xml_lines = []
    # Merge 0x8f69800 + tail (0x8f69a7f..0x8f69b7c) into one 893-byte block for XML / patches.h
    merged_entry = bins[0x8f69800] + b"\x00" * (STOCK_G7_KEEP_OFFSET - len(bins[0x8f69800])) + tail_patch
    merged_orig = b"\x00" * len(merged_entry)
    xml_entries = [
        (0x8f69580, stock_g7[0x8f69580][0], stock_g7[0x8f69580][1]),
        (0x8f69800, merged_orig, merged_entry),
        (0x8f6a000, stock_g7[0x8f6a000][0], stock_g7[0x8f6a000][1]),
        (0x8f6a39e, stock_g7[0x8f6a39e][0], stock_g7[0x8f6a39e][1]),
        (0x8f6ae00, b"\x00" * len(bins[0x8f6ae00]), bins[0x8f6ae00]),
        (0x8f6ae80, b"\x00" * len(bins[0x8f6ae80]), bins[0x8f6ae80]),
        (0x8f6b594, b"\x00" * len(bins[0x8f6b594]), bins[0x8f6b594]),
        (0x8f6b9a0, b"\x00" * len(bins[0x8f6b9a0]), bins[0x8f6b9a0]),
    ] + [(addr, orig, patch) for addr, orig, patch in HOOKS]

    note = (
        "Hold D-pad Down + press R3: clothes off / back on for Jason and Lucia simultaneously "
        "(per-ped snapshots + generalized re-dress guard; Mandy/Vicky preserved on active player). "
        "Hold D-pad Up + press R3: toggle clothes off / back on for nearby NPCs (up to 24)."
    )
    meta_block = (
        f'  <Metadata Title="Grand Theft Auto VI" Name="No clothing" Note="{note}" '
        f'Author="ZiZc3 / nocloth-ext" PatchVer="3.0" AppVer="01.002.001" AppElf="eboot.bin">\n'
        f'    <PatchList>\n'
    )
    for addr, _, patch in xml_entries:
        va = addr + 0x400000
        meta_block += f'      <Line Type="bytes" Address="0x{va:08x}" Value="{patch.hex()}" />\n'
    meta_block += '    </PatchList>\n  </Metadata>'

    with open(xml_path, "w", encoding="utf-8") as f:
        f.write(meta_block + "\n")
    print(f"[OK] Wrote {xml_path}")

    # Update ../src/PPSA38500.xml
    vipatch_xml = os.path.join(HERE, "..", "src", "PPSA38500.xml")
    with open(vipatch_xml, "r", encoding="utf-8") as f:
        xtxt = f.read()
    xtxt_new, n_sub = re.subn(
        r'  <Metadata Title="Grand Theft Auto VI" Name="No clothing" .*?</Metadata>',
        meta_block,
        xtxt,
        count=1,
        flags=re.S,
    )
    if n_sub != 1:
        raise RuntimeError("Could not update No clothing block in src/PPSA38500.xml")
    with open(vipatch_xml, "w", encoding="utf-8") as f:
        f.write(xtxt_new)
    print(f"[OK] Updated {vipatch_xml}")

    # Update ../src/patches.h (g7[] + GROUPS count)
    with open(VIPATCH_H, "r", encoding="utf-8") as f:
        ptxt = f.read()
    g7_block = "/* No clothing v3.0 (Jason+Lucia R3+Down, Nearby NPCs R3+Up) */\nstatic const struct pline g7[] = {\n"
    for addr, orig, patch in xml_entries:
        g7_block += f'  {{0x{addr:x}, {len(patch)}, "{orig.hex()}", "{patch.hex()}"}},\n'
    g7_block += "};"
    ptxt_new, n_g7 = re.subn(
        r'/\* No clothing .*?\*/\s*static const struct pline g7\[\] = \{.*?\};',
        g7_block,
        ptxt,
        count=1,
        flags=re.S,
    )
    if n_g7 != 1:
        raise RuntimeError("Could not update g7[] in src/patches.h")
    ptxt_new, n_grp = re.subn(
        r'\{"No clothing",\s*0,\s*\d+,\s*g7\}',
        f'{{"No clothing", 0, {len(xml_entries)}, g7}}',
        ptxt_new,
        count=1,
    )
    if n_grp != 1:
        raise RuntimeError("Could not update GROUPS entry for g7 in src/patches.h")
    with open(VIPATCH_H, "w", encoding="utf-8") as f:
        f.write(ptxt_new)
    print(f"[OK] Updated {VIPATCH_H}")


if __name__ == "__main__":
    stock_g7 = extract_stock_g7()
    bins = build_and_extract()
    verify_disasm(bins)
    emit_header(bins, stock_g7)
