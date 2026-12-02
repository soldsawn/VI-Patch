/*
 * Standalone PS5 ELF payload for No Clothing Extended (PPSA38500 v01.002.001).
 *
 * Hotkeys:
 *   R3 + D-pad Down: Simultaneous Jason + Lucia clothing toggle
 *   R3 + D-pad Up  : Experimental Nearby NPCs clothing strip (max 24 per press)
 */
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/sysctl.h>
#include <sys/types.h>
#include <sys/user.h>
#include <ps5/kernel.h>
#include <ps5/klog.h>

#include "nocloth_patches.h"

#define TITLE "PPSA38500"

typedef struct { char pad[45]; char msg[3075]; } notify_t;
int sceKernelSendNotificationRequest(int, notify_t *, size_t, int);
int sceKernelGetAppInfo(pid_t pid, void *info);

static void lg(const char *fmt, ...) {
    char b[1024];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(b, sizeof b, fmt, ap);
    va_end(ap);
    printf("[nocloth-ext] %s\n", b);
    klog_printf("[nocloth-ext] %s\n", b);
}

static void notify(const char *fmt, ...) {
    notify_t n;
    va_list ap;
    memset(&n, 0, sizeof n);
    strcpy(n.msg, "No Clothing Ext: ");
    va_start(ap, fmt);
    vsnprintf(n.msg + strlen(n.msg), 2000, fmt, ap);
    va_end(ap);
    lg("%s", n.msg);
    sceKernelSendNotificationRequest(0, &n, sizeof n, 0);
}

static int title_of(pid_t pid, char out[16]) {
    uint8_t info[0x100];
    size_t i, k;
    memset(info, 0, sizeof info);
    if (sceKernelGetAppInfo(pid, info)) return -1;
    for (i = 0; i + 9 <= sizeof info; i++) {
        for (k = 0; k < 9; k++) {
            uint8_t c = info[i + k];
            if (k < 4 ? (c < 'A' || c > 'Z') : (c < '0' || c > '9')) break;
        }
        if (k == 9) {
            memcpy(out, info + i, 9);
            out[9] = 0;
            return 0;
        }
    }
    return -1;
}

static pid_t find_gta(void) {
    int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_PROC, 0};
    size_t sz = 0;
    uint8_t *buf, *p;
    pid_t found = -1;
    char tid[16];
    if (sysctl(mib, 4, NULL, &sz, NULL, 0) || !(buf = malloc(sz))) return -1;
    if (sysctl(mib, 4, buf, &sz, NULL, 0)) {
        free(buf);
        return -1;
    }
    for (p = buf; p < buf + sz;) {
        struct kinfo_proc *ki = (struct kinfo_proc *)p;
        if (ki->ki_structsize <= 0) break;
        p += ki->ki_structsize;
        if (ki->ki_pid <= 0 || strncmp(ki->ki_comm, "eboot.bin", 9)) continue;
        if (!title_of(ki->ki_pid, tid) && !strcmp(tid, TITLE)) {
            found = ki->ki_pid;
            break;
        }
    }
    free(buf);
    return found;
}

static uint64_t eboot_base(pid_t pid) {
    uint32_t h;
    if (kernel_dynlib_handle(pid, "eboot.bin", &h)) return 0;
    intptr_t b = kernel_dynlib_mapbase_addr(pid, h);
    return b > 0 ? (uint64_t)b : 0;
}

static uint64_t g_dmap, g_cr3;

static uint64_t proc_cr3(pid_t pid) {
    intptr_t proc = kernel_get_proc(pid);
    if (!proc || !KERNEL_OFFSET_VMSPACE_VM_PMAP) return 0;
    uint64_t vms = (uint64_t)kernel_getlong(proc + KERNEL_OFFSET_PROC_P_VMSPACE);
    uint64_t d[2];
    if (!vms || kernel_copyout((intptr_t)(vms + KERNEL_OFFSET_VMSPACE_VM_PMAP + 32), d, sizeof d)) return 0;
    g_dmap = d[0] - d[1];
    return d[1];
}

static uint64_t v2p(uint64_t va, uint64_t *lim) {
    uint64_t e = g_cr3 & 0x000ffffffffff000ull;
    for (int sh = 39; sh >= 12; sh -= 9) {
        e = (uint64_t)kernel_getlong((intptr_t)(g_dmap + e + ((va >> sh) & 0x1ff) * 8));
        if (!(e & 1)) return (uint64_t)-1;
        if ((e & 0x80) || sh == 12) {
            e &= (1ull << 52) - (1ull << sh);
            e |= va & ((1ull << sh) - 1);
            if (lim) *lim = (e | ((1ull << sh) - 1)) + 1;
            return e;
        }
        e &= 0x000ffffffffff000ull;
    }
    return (uint64_t)-1;
}

static int phys_rw(uint64_t va, void *buf, size_t len, int wr) {
    uint8_t *p = buf;
    while (len) {
        uint64_t lim = 0, pa = v2p(va, &lim);
        if (pa == (uint64_t)-1) return -1;
        size_t c = (size_t)(lim - pa);
        if (c > len) c = len;
        if (!c || lim <= pa) return -1;
        int r = wr ? kernel_copyin(p, (intptr_t)(g_dmap + pa), c)
                   : kernel_copyout((intptr_t)(g_dmap + pa), p, c);
        if (r) return -1;
        va += c;
        p += c;
        len -= c;
    }
    return 0;
}

static size_t hexb(const char *h, uint8_t *o, size_t max) {
    size_t n = 0;
    unsigned v;
    while (h[0] && h[1] && n < max && sscanf(h, "%2x", &v) == 1) {
        o[n++] = (uint8_t)v;
        h += 2;
    }
    return n;
}

int main(void) {
    pid_t pid = find_gta();
    if (pid <= 0) {
        notify("GTA VI (%s) is not running", TITLE);
        return 1;
    }

    uint64_t base = eboot_base(pid);
    g_cr3 = proc_cr3(pid);
    if (!base || !g_cr3) {
        notify("could not reach GTA VI (pid %d)", pid);
        return 1;
    }

    lg("GTA pid %d base 0x%llx cr3 0x%llx", pid,
       (unsigned long long)base, (unsigned long long)g_cr3);

    if (base != 0x400000) {
        notify("unexpected eboot base 0x%llx (expected 0x400000)", (unsigned long long)base);
        return 1;
    }

    size_t n_lines = sizeof(g_nocloth_ext) / sizeof(g_nocloth_ext[0]);
    uint8_t orig[1024], patch[1024], cur[1024];

    /* Check if stock VI-Patch No clothing is already hooked at 0x6c7c1fb */
    int stock_active = 0;
    {
        uint8_t hcur[5];
        if (!phys_rw(base + 0x6c7c1fb, hcur, 5, 0)) {
            uint8_t hpatch[5];
            hexb(g_nocloth_ext[n_lines - 2].patch, hpatch, 5);
            if (!memcmp(hcur, hpatch, 5)) stock_active = 1;
        }
    }

    for (size_t i = 0; i < n_lines; i++) {
        const struct nc_pline *p = &g_nocloth_ext[i];
        if (p->len > sizeof(orig)) {
            notify("line %zu too large (%zu)", i, p->len);
            return 1;
        }
        hexb(p->orig, orig, p->len);
        hexb(p->patch, patch, p->len);
        if (phys_rw(base + p->rva, cur, p->len, 0)) {
            notify("read failed at 0x%llx (%s)", (unsigned long long)p->rva, p->desc);
            return 1;
        }
        if (!memcmp(cur, patch, p->len)) {
            lg("already applied: 0x%llx (%s)", (unsigned long long)p->rva, p->desc);
            continue;
        }
        int allow_upgrade = stock_active &&
                            (p->rva == STOCK_G7_ENTRY_RVA || p->rva == STOCK_G7_GUARD_RVA ||
                             p->rva == 0x8f6b9a0 || p->rva == 0x8f6ae80 ||
                             p->rva == 0x8f6b594 || p->rva == 0x8f6b5a0);
        if (memcmp(cur, orig, p->len) && !allow_upgrade) {
            notify("unexpected bytes at 0x%llx (%s) - wrong game version?",
                   (unsigned long long)p->rva, p->desc);
            return 1;
        }
        if (phys_rw(base + p->rva, patch, p->len, 1)) {
            notify("write failed at 0x%llx (%s)", (unsigned long long)p->rva, p->desc);
            return 1;
        }
        lg("patched 0x%llx (%zu B) - %s", (unsigned long long)p->rva, p->len, p->desc);
    }

    notify("Ready! R3+Down: Jason+Lucia | R3+Up: Nearby NPCs");
    return 0;
}
