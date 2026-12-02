.intel_syntax noprefix

/*
 * No Clothing Extended for GTA VI (PPSA38500 v01.002.001, base VA 0x0)
 *
 * Hotkeys:
 *   R3 + D-pad Down (0x4400): Simultaneous Jason + Lucia clothing toggle
 *                             (per-ped snapshots, generalized re-dress guard,
 *                              preserves Mandy/Vicky on active player)
 *   R3 + D-pad Up   (0x1400): Experimental Nearby NPCs clothing strip
 *                             (skips Jason/Lucia/player, capped at 24 per press)
 *
 * Hook sites:
 *   0x6c7c1fb (5B, orig: call 0x1050)             -> jmp 0x8f69800
 *   0x5c38f5f (5B, orig: mov rdi,rbx; xor esi,esi) -> jmp 0x8f6ae00
 */

.equ PAD_STRIDE,        0x5c0
.equ PAD_COUNT,         4
.equ BTN_JASON_LUCIA,   0x4400
.equ BTN_NPCS,          0x1400

.equ HASH_LUCIA,        0x6b13b6b43f959856
.equ HASH_JASON,        0xfbf1dae41545b75d
.equ RTTI_CPED,         0x94821659

.equ NPC_CAP,           24

/* ============================================================================
 * CAVE 1: 0x8f69800 (max 0x27f = 639 bytes, must end before 0x8f69a7f)
 * Entry from 0x6c7c1fb
 * ============================================================================ */
.section .cave_entry, "ax"
cave_entry:
    call    FN_LOCK
    lea     rdx, [rip + PAD_ARRAY]
    mov     ecx, PAD_COUNT
.Lpad_loop:
    mov     eax, dword ptr [rdx + 0x30]
    mov     esi, dword ptr [rdx + 0x34]
    mov     edi, eax
    and     edi, BTN_JASON_LUCIA
    cmp     edi, BTN_JASON_LUCIA
    jne     .Lchk_npc_btn
    mov     edi, esi
    and     edi, BTN_JASON_LUCIA
    cmp     edi, BTN_JASON_LUCIA
    je      .Lpad_next
    or      dword ptr [rdx + 0x34], BTN_JASON_LUCIA
    mov     eax, 1
    jmp     .Ltriggered
.Lchk_npc_btn:
    mov     edi, eax
    and     edi, BTN_NPCS
    cmp     edi, BTN_NPCS
    jne     .Lpad_next
    mov     edi, esi
    and     edi, BTN_NPCS
    cmp     edi, BTN_NPCS
    je      .Lpad_next
    or      dword ptr [rdx + 0x34], BTN_NPCS
    mov     eax, 2
    jmp     .Ltriggered
.Lpad_next:
    add     rdx, PAD_STRIDE
    dec     ecx
    jne     .Lpad_loop
    jmp     RET_HOOK_FRAME

.Ltriggered:
    /* Preserve callee-saved regs; 6 pushes (48B) + sub 0x40 = 112B -> RSP % 16 == 0 */
    push    rbx
    push    rbp
    push    r12
    push    r13
    push    r14
    push    r15
    sub     rsp, 0x50
    /*
     * Stack frame layout (0x40 bytes):
     *   [rsp + 0x00] : u32 app_inst_out
     *   [rsp + 0x04] : u8  app_flag_out
     *   [rsp + 0x08] : u64 active_player_ped
     *   [rsp + 0x10] : u8  is_mandy_vicky (for active player, read by 0x8f6a000 at [caller_rsp+0x10])
     *   [rsp + 0x11] : u8  action (1 = Jason+Lucia, 2 = NPCs)
     *   [rsp + 0x12] : u8  toggle_dir (1 = strip, 2 = restore)
     *   [rsp + 0x14] : u32 npc_count / loop_i
     *   [rsp + 0x18] : u64 pool_ptr
     *   [rsp + 0x20] : u32 snap_handle (temp)
     *   [rsp + 0x28] : u64 snap_entry  (temp)
     *   [rsp + 0x30] : u32 ped_idx     (temp)
     *   [rsp + 0x34] : u32 max_count
     */
    mov     byte ptr [rsp + 0x11], al
    mov     r12, qword ptr [rip + PLAYER_PED_PTR]
    mov     qword ptr [rsp + 0x08], r12
    test    r12, r12
    je      .Ldone_exit

    /* Check active player RTTI */
    mov     rax, qword ptr [r12]
    mov     rdi, r12
    mov     esi, RTTI_CPED
    call    qword ptr [rax + 0x10]
    test    al, al
    je      .Ldone_exit

    /* Check if active player is Mandy/Vicky */
    mov     byte ptr [rsp + 0x10], 0
    mov     rax, qword ptr [r12 + 0x20]
    test    rax, rax
    je      .Lno_mv
    mov     eax, dword ptr [rax + 0x21c]
    call    FN_CAVE_MV_CHECK
    mov     byte ptr [rsp + 0x10], al
.Lno_mv:
    cmp     byte ptr [rsp + 0x11], 2
    je      .Ldo_npcs

    /* Action 1: if Mandy/Vicky, ensure stream is ready */
    cmp     byte ptr [rsp + 0x10], 0
    je      .Lmv_ok
    call    FN_CAVE_MV_STREAM
    test    eax, eax
    je      .Ldone_exit
.Lmv_ok:
    /* Determine toggle_dir from active player's snapshot state */
    mov     rcx, qword ptr [rip + PED_POOL_PTR]
    test    rcx, rcx
    je      .Ldone_exit
    mov     rax, r12
    sub     rax, qword ptr [rcx]
    xor     edx, edx
    mov     esi, dword ptr [rcx + 8]
    test    esi, esi
    je      .Ldone_exit
    div     rsi
    and     eax, 0x7f
    or      eax, 0x80
    mov     edi, eax
    call    find_snap_by_tag
    mov     al, 1
    cmp     r14d, -1
    je      .Lset_dir
    mov     al, 2
.Lset_dir:
    mov     byte ptr [rsp + 0x12], al

    /* Iterate Ped Pool for Jason + Lucia + active player */
    jmp     iterate_pool_protagonists

.Ldo_npcs:
    jmp     iterate_pool_npcs

.Ldone_exit:
    add     rsp, 0x50
    pop     r15
    pop     r14
    pop     r13
    pop     r12
    pop     rbp
    pop     rbx
    jmp     RET_HOOK_FRAME

/*
 * Helper: find_snap_by_tag
 * Input:  edi = tag byte ((ped_idx & 0x7f) | 0x80)
 * Output: r14d = handle (or -1), rax = entry ptr (if found)
 * Preserves rbx, rbp, r12, r13, r15.
 */
find_snap_by_tag:
    push    rbx
    push    rbp
    sub     rsp, 8
    mov     ebp, edi
    lea     rdi, [rip + APP_MUTEX]
    call    FN_LOCK
    mov     r14d, -1
    mov     ecx, dword ptr [rip + APP_POOL_COUNT]
    lea     rdx, [rip + APP_POOL_BASE]
    xor     ebx, ebx
.Lfs_loop:
    cmp     ebx, ecx
    jae     .Lfs_done
    cmp     byte ptr [rdx + 0x7a], 1
    jne     .Lfs_next
    cmp     byte ptr [rdx + 0x7d], 0
    jne     .Lfs_next
    cmp     byte ptr [rdx + 0x60], bpl
    jne     .Lfs_next
    movzx   r14d, word ptr [rdx + 0x78]
    shl     r14d, 0x10
    or      r14d, ebx
    jmp     .Lfs_done
.Lfs_next:
    add     rdx, 0x80
    inc     ebx
    jmp     .Lfs_loop
.Lfs_done:
    mov     rbx, rdx
    lea     rdi, [rip + APP_MUTEX]
    call    FN_UNLOCK
    mov     rax, rbx
    add     rsp, 8
    pop     rbp
    pop     rbx
    ret

/* ============================================================================
 * CAVE 2: 0x8f6b9a0 (max 608 bytes)
 * Pool iteration & per-ped strip/restore helpers
 * ============================================================================ */
.section .cave_extra, "ax"
iterate_pool_protagonists:
    mov     rcx, qword ptr [rip + PED_POOL_PTR]
    test    rcx, rcx
    je      .Ldone_exit
    mov     qword ptr [rsp + 0x18], rcx
    mov     eax, dword ptr [rcx + 0x0c]
    mov     dword ptr [rsp + 0x34], eax
    xor     ebx, ebx
.Lprot_loop:
    cmp     ebx, dword ptr [rsp + 0x34]
    jae     .Ldone_exit
    mov     rcx, qword ptr [rsp + 0x18]
    mov     rax, qword ptr [rcx + 0x20]
    mov     esi, dword ptr [rax + rbx * 4]
    mov     eax, esi
    not     eax
    test    eax, dword ptr [rcx + 0x28]
    jne     .Lprot_next

    /* Compute ped handle r13d before esi is overwritten by RTTI_CPED */
    mov     r13d, esi
    and     r13d, 0xfffe0000
    mov     eax, ebx
    and     eax, 0x1ffff
    or      r13d, eax

    /* Compute ped = pool_base + ebx * elem_size */
    mov     eax, ebx
    imul    eax, dword ptr [rcx + 8]
    add     rax, qword ptr [rcx]
    mov     r12, rax

    /* Check if active player or Lucia or Jason */
    cmp     r12, qword ptr [rsp + 0x08]
    je      .Lprot_rtti
    mov     rax, qword ptr [r12 + 0x20]
    test    rax, rax
    je      .Lprot_next
    mov     rdx, qword ptr [rax + 0x60]
    movabs  rax, HASH_LUCIA
    cmp     rdx, rax
    je      .Lprot_rtti
    movabs  rax, HASH_JASON
    cmp     rdx, rax
    jne     .Lprot_next

.Lprot_rtti:
    mov     rax, qword ptr [r12]
    mov     rdi, r12
    mov     esi, RTTI_CPED
    call    qword ptr [rax + 0x10]
    test    al, al
    je      .Lprot_next

    /* Compute tag ebp = (ebx & 0x7f) | 0x80 */
    mov     ebp, ebx
    and     ebp, 0x7f
    or      ebp, 0x80

    /* Find snapshot for this ped */
    mov     edi, ebp
    call    find_snap_by_tag
    mov     qword ptr [rsp + 0x28], rax
    cmp     byte ptr [rsp + 0x12], 2
    je      .Lprot_restore

    /* --- STRIP --- */
    cmp     r14d, -1
    jne     .Lprot_next /* already stripped */

    /* Create snapshot instance (mode=2) */
    mov     rdi, rsp
    lea     rsi, [rsp + 4]
    mov     edx, 2
    call    FN_APP_CREATE
    mov     edi, dword ptr [rsp]
    cmp     di, -1
    je      .Lprot_next
    mov     dword ptr [rsp + 0x20], edi
    call    FN_CAVE_IS_VALID
    test    eax, eax
    je      .Lprot_destroy_temp
    mov     rdi, r12
    mov     esi, dword ptr [rsp + 0x20]
    mov     edx, 2
    call    FN_APP_CLONE
    test    al, al
    je      .Lprot_destroy_temp

    /* Tag snapshot entry */
    movzx   eax, word ptr [rsp + 0x20]
    shl     eax, 7
    lea     rcx, [rip + APP_POOL_BASE]
    mov     byte ptr [rcx + rax + 0x60], bpl

    /* Create working instance (mode=0) */
    mov     rdi, rsp
    lea     rsi, [rsp + 4]
    mov     edx, 2
    call    FN_APP_CREATE
    mov     edi, dword ptr [rsp]
    cmp     di, -1
    je      .Lprot_next
    mov     dword ptr [rsp + 0x20], edi
    call    FN_CAVE_IS_VALID
    test    eax, eax
    je      .Lprot_destroy_temp
    mov     rdi, r12
    mov     esi, dword ptr [rsp + 0x20]
    xor     edx, edx
    call    FN_APP_CLONE
    test    al, al
    je      .Lprot_destroy_temp

    /* If active player & Mandy/Vicky, call FN_CAVE_MV_STRIP */
    cmp     r12, qword ptr [rsp + 0x08]
    jne     .Lprot_strip_std
    cmp     byte ptr [rsp + 0x10], 0
    je      .Lprot_strip_std
    mov     edi, dword ptr [rsp + 0x20]
    call    FN_CAVE_MV_STRIP
.Lprot_strip_std:
    /* If Lucia -> strip all items; else (Jason) -> commit empty/cloned */
    mov     rax, qword ptr [r12 + 0x20]
    test    rax, rax
    je      .Lprot_commit
    movabs  rcx, HASH_LUCIA
    cmp     qword ptr [rax + 0x60], rcx
    jne     .Lprot_commit
    mov     edi, dword ptr [rsp + 0x20]
    call    FN_CAVE_STRIP_ALL
    jmp     .Lprot_next
.Lprot_commit:
    mov     edi, dword ptr [rsp + 0x20]
    call    FN_CAVE_COMMIT
    jmp     .Lprot_next

.Lprot_restore:
    /* --- RESTORE --- */
    cmp     r14d, -1
    je      .Lprot_next
    mov     rax, qword ptr [rsp + 0x28]
    mov     byte ptr [rax + 0x60], 2
    cmp     r12, qword ptr [rsp + 0x08]
    jne     .Lprot_restore_std
    cmp     byte ptr [rsp + 0x10], 0
    je      .Lprot_restore_std
    mov     rdi, r12
    call    FN_CAVE_MANDY_RET
    mov     edi, r14d
    call    FN_APP_DESTROY
    jmp     .Lprot_next
.Lprot_restore_std:
    mov     edi, r14d
    call    FN_CAVE_IS_VALID
    test    eax, eax
    je      .Lprot_next
    mov     edi, r14d
    call    FN_CAVE_COMMIT
    jmp     .Lprot_next

.Lprot_destroy_temp:
    cmp     byte ptr [rsp + 4], 0
    jne     .Lprot_next
    mov     edi, dword ptr [rsp]
    call    FN_APP_DESTROY
.Lprot_next:
    inc     ebx
    jmp     .Lprot_loop

/* ============================================================================
 * CAVE 4: 0x8f6ae80 (max 384 bytes)
 * Action 2: Nearby NPCs Toggle (3x3 world sector filter, max 16, with restore)
 * ============================================================================ */
.section .cave_npcs, "ax"
iterate_pool_npcs:
    cmp     dword ptr [rip + NPC_STATE + 0], 0
    jne     npc_restore_all
    mov     dword ptr [rip + NPC_STATE + 4], 0

    mov     rax, qword ptr [rsp + 0x08]
    movsx   edx, word ptr [rax + 0x7c]
    mov     dword ptr [rsp + 0x38], edx
    movsx   edx, word ptr [rax + 0x7e]
    mov     dword ptr [rsp + 0x3c], edx

    mov     rcx, qword ptr [rip + PED_POOL_PTR]
    test    rcx, rcx
    je      .Ldone_exit
    mov     qword ptr [rsp + 0x18], rcx
    mov     eax, dword ptr [rcx + 0x0c]
    mov     dword ptr [rsp + 0x34], eax
    mov     dword ptr [rsp + 0x40], 0   /* pass 0: exact sector, pass 1: 3x3 ring */
.Lnpc_pass:
    xor     ebx, ebx
.Lnpc_loop:
    cmp     ebx, dword ptr [rsp + 0x34]
    jae     .Lnpc_pass_done
    cmp     dword ptr [rip + NPC_STATE + 4], NPC_CAP
    jae     .Lnpc_finish
    mov     rcx, qword ptr [rsp + 0x18]
    mov     rax, qword ptr [rcx + 0x20]
    mov     esi, dword ptr [rax + rbx * 4]
    mov     eax, esi
    not     eax
    test    eax, dword ptr [rcx + 0x28]
    jne     .Lnpc_next

    mov     r13d, esi
    and     r13d, 0xfffe0000
    mov     eax, ebx
    and     eax, 0x1ffff
    or      r13d, eax

    mov     eax, ebx
    imul    eax, dword ptr [rcx + 8]
    add     rax, qword ptr [rcx]
    mov     r12, rax

    /* Skip active player, Lucia, Jason */
    cmp     r12, qword ptr [rsp + 0x08]
    je      .Lnpc_next
    mov     rax, qword ptr [r12 + 0x20]
    test    rax, rax
    je      .Lnpc_next
    mov     rdx, qword ptr [rax + 0x60]
    movabs  rax, HASH_LUCIA
    cmp     rdx, rax
    je      .Lnpc_next
    movabs  rax, HASH_JASON
    cmp     rdx, rax
    je      .Lnpc_next

    /* 2-pass sector filter: pass 0 => dx==0 && dy==0; pass 1 => 3x3 ring excluding (0,0) */
    movsx   eax, word ptr [r12 + 0x7c]
    sub     eax, dword ptr [rsp + 0x38]
    movsx   edx, word ptr [r12 + 0x7e]
    sub     edx, dword ptr [rsp + 0x3c]
    cmp     dword ptr [rsp + 0x40], 0
    jne     .Lnpc_ring
    or      eax, edx
    jne     .Lnpc_next
    jmp     .Lnpc_rtti
.Lnpc_ring:
    mov     ecx, eax
    or      ecx, edx
    je      .Lnpc_next
    inc     eax
    cmp     eax, 2
    ja      .Lnpc_next
    inc     edx
    cmp     edx, 2
    ja      .Lnpc_next

.Lnpc_rtti:
    /* RTTI check */
    mov     rax, qword ptr [r12]
    mov     rdi, r12
    mov     esi, RTTI_CPED
    call    qword ptr [rax + 0x10]
    test    al, al
    je      .Lnpc_next

    call    npc_strip_one
.Lnpc_next:
    inc     ebx
    jmp     .Lnpc_loop
.Lnpc_pass_done:
    inc     dword ptr [rsp + 0x40]
    cmp     dword ptr [rsp + 0x40], 2
    jb      .Lnpc_pass
.Lnpc_finish:
    cmp     dword ptr [rip + NPC_STATE + 4], 0
    je      .Ldone_exit
    mov     dword ptr [rip + NPC_STATE + 0], 1
    jmp     .Ldone_exit

/* ============================================================================
 * CAVE 5: 0x8f6b5a0 (max 420 bytes)
 * NPC snapshot+strip helper & restore-all toggle
 * ============================================================================ */
.section .cave_npc_restore, "ax"
npc_strip_one:
    sub     rsp, 0x18
    /* Create snapshot instance (mode=2) */
    mov     rdi, rsp
    lea     rsi, [rsp + 4]
    mov     edx, 2
    call    FN_APP_CREATE
    mov     edi, dword ptr [rsp]
    cmp     di, -1
    je      .Lns_ret
    mov     dword ptr [rsp + 8], edi
    call    FN_CAVE_IS_VALID
    test    eax, eax
    je      .Lns_destroy
    mov     rdi, r12
    mov     esi, dword ptr [rsp + 8]
    mov     edx, 2
    call    FN_APP_CLONE
    test    al, al
    je      .Lns_destroy

    /* Tag snapshot entry temporarily; save handles after mode=0 succeeds */
    movzx   eax, word ptr [rsp + 8]
    shl     eax, 7
    lea     rcx, [rip + APP_POOL_BASE]
    mov     edx, ebx
    and     edx, 0x7f
    or      edx, 0x80
    mov     byte ptr [rcx + rax + 0x60], dl

    /* Create working instance (mode=0: keeps head/face/hair/body, drops clothes) */
    mov     rdi, rsp
    lea     rsi, [rsp + 4]
    mov     edx, 2
    call    FN_APP_CREATE
    mov     edi, dword ptr [rsp]
    cmp     di, -1
    je      .Lns_abort_snap
    mov     dword ptr [rsp + 0x0c], edi
    call    FN_CAVE_IS_VALID
    test    eax, eax
    je      .Lns_destroy_work
    mov     rdi, r12
    mov     esi, dword ptr [rsp + 0x0c]
    xor     edx, edx
    call    FN_APP_CLONE
    test    al, al
    je      .Lns_destroy_work

    /* Record {ped_handle, snap_handle} */
    mov     eax, dword ptr [rip + NPC_STATE + 4]
    lea     rcx, [rip + NPC_STATE + 8]
    mov     dword ptr [rcx + rax * 8], r13d
    mov     edx, dword ptr [rsp + 8]
    mov     dword ptr [rcx + rax * 8 + 4], edx
    inc     dword ptr [rip + NPC_STATE + 4]

    mov     edi, dword ptr [rsp + 0x0c]
    call    FN_CAVE_COMMIT
    jmp     .Lns_ret
.Lns_destroy_work:
    cmp     byte ptr [rsp + 4], 0
    jne     .Lns_abort_snap
    mov     edi, dword ptr [rsp]
    call    FN_APP_DESTROY
.Lns_abort_snap:
    movzx   eax, word ptr [rsp + 8]
    shl     eax, 7
    lea     rcx, [rip + APP_POOL_BASE]
    mov     byte ptr [rcx + rax + 0x60], 2
    mov     edi, dword ptr [rsp + 8]
    call    FN_APP_DESTROY
    jmp     .Lns_ret
.Lns_destroy:
    cmp     byte ptr [rsp + 4], 0
    jne     .Lns_ret
    mov     edi, dword ptr [rsp]
    call    FN_APP_DESTROY
.Lns_ret:
    add     rsp, 0x18
    ret

npc_restore_all:
    xor     ebx, ebx
    mov     ebp, dword ptr [rip + NPC_STATE + 4]
.Lnr_loop:
    cmp     ebx, ebp
    jae     .Lnr_done
    lea     rcx, [rip + NPC_STATE + 8]
    mov     r13d, dword ptr [rcx + rbx * 8]
    mov     r14d, dword ptr [rcx + rbx * 8 + 4]
    lea     rdi, [rip + APP_MUTEX]
    call    FN_LOCK
    xor     r12d, r12d
    movzx   eax, r14w
    cmp     eax, dword ptr [rip + APP_POOL_COUNT]
    jae     .Lnr_unlock
    shl     eax, 7
    lea     rdx, [rip + APP_POOL_BASE]
    add     rdx, rax
    mov     eax, r14d
    shr     eax, 0x10
    cmp     ax, word ptr [rdx + 0x78]
    jne     .Lnr_unlock
    cmp     byte ptr [rdx + 0x7c], 0
    jne     .Lnr_unlock
    mov     byte ptr [rdx + 0x60], 2
    mov     byte ptr [rdx + 0x7b], 1
    mov     r12d, 1
.Lnr_unlock:
    lea     rdi, [rip + APP_MUTEX]
    call    FN_UNLOCK
    test    r12d, r12d
    je      .Lnr_next
    mov     edi, r14d
    call    FN_CAVE_COMMIT
.Lnr_next:
    inc     ebx
    jmp     .Lnr_loop
.Lnr_done:
    mov     dword ptr [rip + NPC_STATE + 0], 0
    mov     dword ptr [rip + NPC_STATE + 4], 0
    jmp     .Ldone_exit

/* ============================================================================
 * CAVE 3: 0x8f6ae00 (max 256 bytes)
 * Generalized Re-dress Guard from 0x5c38f5f
 * ============================================================================ */
.section .cave_guard, "ax"
cave_guard:
    cmp     byte ptr [r14 + 0x60], 6
    jne     .Lguard_orig
    mov     rcx, qword ptr [rip + PED_POOL_PTR]
    test    rcx, rcx
    je      .Lguard_orig
    mov     esi, dword ptr [rcx + 8]
    test    esi, esi
    je      .Lguard_orig
    mov     rax, rbx
    sub     rax, qword ptr [rcx]
    jb      .Lguard_orig
    mov     edx, dword ptr [rcx + 0x0c]
    imul    rdx, rsi
    cmp     rax, rdx
    jae     .Lguard_orig
    xor     edx, edx
    div     rsi
    test    rdx, rdx
    jne     .Lguard_orig
    and     eax, 0x7f
    or      eax, 0x80
    mov     ecx, dword ptr [rip + APP_POOL_COUNT]
    lea     rdx, [rip + APP_POOL_BASE]
.Lguard_loop:
    test    ecx, ecx
    je      .Lguard_orig
    cmp     byte ptr [rdx + 0x7a], 1
    jne     .Lguard_next
    cmp     byte ptr [rdx + 0x7d], 0
    jne     .Lguard_next
    cmp     byte ptr [rdx + 0x60], al
    je      .Lguard_skip
.Lguard_next:
    add     rdx, 0x80
    dec     ecx
    jmp     .Lguard_loop
.Lguard_skip:
    jmp     RET_REDRESS_SKIP
.Lguard_orig:
    mov     rdi, rbx
    xor     esi, esi
    jmp     RET_REDRESS_ORIG
