#!/usr/bin/env python3
"""Send nocloth-ext.elf to PS5 elfldr on 192.168.1.115:9021 and print output."""
import os
import socket
import sys

PS5_IP = sys.argv[1] if len(sys.argv) > 1 else "192.168.1.115"
PS5_PORT = 9021
ELF_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "nocloth-ext.elf")

with open(ELF_PATH, "rb") as f:
    data = f.read()

print(f"Sending {len(data)} bytes ({ELF_PATH}) to {PS5_IP}:{PS5_PORT}...")
with socket.create_connection((PS5_IP, PS5_PORT), timeout=10) as s:
    s.sendall(data)
    s.shutdown(socket.SHUT_WR)
    while True:
        chunk = s.recv(4096)
        if not chunk:
            break
        sys.stdout.write(chunk.decode("utf-8", errors="replace"))
        sys.stdout.flush()
print("\nDone.")
