;==============================================================================
; fs/dir.asm — load a CP/M directory into a panel name list
;
; Public entry points:
;   dir_load      IX → panel struct; fills drive's file names, resets cursor
;
; Each stored entry is DIR_ENTRY_SIZE bytes: an 11-byte FCB name (attribute
; bit7 cleared) and a 3-byte little-endian size at SIZE_OFF.
;
; Multi-extent files produce several directory entries. The name is stored
; once. The size is the largest extent's byte length, which is the CP/M 2.2
; virtual size: ((S2*32 + EX) * 128 + RC) * 128. RC >= 80h means 128 records.
; That formula does not need the disk's extent mask.
; The finished list is sorted by the 11-byte name, so the 8-character
; name orders the rows and the extension breaks ties.
;==============================================================================

        INCLUDE "include/cpm.inc"
        INCLUDE "include/mcx.inc"

;------------------------------------------------------------------------------
; dir_load — IX = panel
;------------------------------------------------------------------------------
dir_load:
        PUSH    AF
        PUSH    BC
        PUSH    DE
        PUSH    HL
        PUSH    IY

        XOR     A
        LD      (IX+P_COUNT),A
        LD      (IX+P_COUNT+1),A
        LD      (IX+P_CURSOR),A
        LD      (IX+P_CURSOR+1),A
        LD      (IX+P_SCROLL),A
        LD      (IX+P_SCROLL+1),A

        CALL    dir_init_fcb

        ; Function 14 does not touch the BIOS if this drive is already
        ; current. The picker leaves the BIOS on the last probed disk, so
        ; re-selecting the same drive used to read an empty directory.
        CALL    dir_bios_sel
        LD      A,(IX+P_DRIVE)
        CALL    bdos_set_drv

        LD      DE,dir_dma
        LD      C,F_DMAOFF
        CALL    BDOS

        LD      DE,dir_fcb
        LD      C,F_SFIRST
        CALL    BDOS
        CP      0FFh
        JR      Z,.dl_done

.dl_store:
        ; A = 0..3 → raw 32-byte dir entry at dir_dma + A*32
        LD      L,A
        LD      H,0
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL                   ; *32
        LD      DE,dir_dma
        ADD     HL,DE

        ; Skip empty/deleted (user byte E5h)
        LD      A,(HL)
        CP      0E5h
        JR      Z,.dl_next

        INC     HL                      ; HL → 11-char name (+ attrs in bit7)
        CALL    dir_take_name           ; copy to dir_nb, strip attrs; HL → EX
        LD      A,(HL)
        AND     1Fh
        LD      (dir_ex),A
        INC     HL
        INC     HL                      ; S2
        LD      A,(HL)
        AND     1Fh
        LD      (dir_s2),A
        INC     HL                      ; RC
        LD      A,(HL)
        CP      80h
        JR      C,.dl_rcok
        LD      A,80h                   ; full logical extent
.dl_rcok:
        LD      (dir_rc),A
        CALL    dir_measure
        CALL    dir_find_name           ; CY set if already listed
        JR      NC,.dl_add
        CALL    dir_keep_max
        JR      .dl_next
.dl_add:
        CALL    dir_append_buf          ; append dir_nb + dir_sz
        JR      C,.dl_done              ; panel full

.dl_next:
        CALL    dir_restore_wild        ; '?' back; keep EX/S1/S2
        LD      DE,dir_fcb
        LD      C,F_SNEXT
        CALL    BDOS
        CP      0FFh
        JR      NZ,.dl_store

.dl_done:
        CALL    dir_sort
        POP     IY
        POP     HL
        POP     DE
        POP     BC
        POP     AF
        RET

;------------------------------------------------------------------------------
; dir_bios_sel — BIOS SELDSK of (IX+P_DRIVE), E=1 (already logged in)
;------------------------------------------------------------------------------
dir_bios_sel:
        PUSH    IX
        LD      HL,(0001h)
        LD      DE,24                    ; WBOOT → SELDSK
        ADD     HL,DE
        LD      A,(IX+P_DRIVE)
        LD      C,A
        LD      E,1
        CALL    dir_jp_hl
        POP     IX
        RET

dir_jp_hl:
        JP      (HL)

;------------------------------------------------------------------------------
; dir_init_fcb — zero FCB, set drive, ambiguous name
;------------------------------------------------------------------------------
dir_init_fcb:
        LD      HL,dir_fcb
        LD      B,FCB_SIZE
        XOR     A
.di_z:
        LD      (HL),A
        INC     HL
        DJNZ    .di_z
        LD      A,(IX+P_DRIVE)
        INC     A
        LD      (dir_fcb+FCB_DR),A
        ; fall through

;------------------------------------------------------------------------------
; dir_restore_wild — F1..T3 := '?'; DR and EX/S1/S2 untouched
;------------------------------------------------------------------------------
dir_restore_wild:
        LD      HL,dir_fcb+FCB_F1
        LD      B,11
.drw:
        LD      (HL),'?'
        INC     HL
        DJNZ    .drw
        RET

;------------------------------------------------------------------------------
; dir_take_name — HL → 11 raw dir name; copy to dir_nb with bit7 cleared
;------------------------------------------------------------------------------
dir_take_name:
        PUSH    BC
        PUSH    DE
        LD      DE,dir_nb
        LD      B,11
.dtn:
        LD      A,(HL)
        AND     7Fh
        LD      (DE),A
        INC     HL
        INC     DE
        DJNZ    .dtn
        POP     DE
        POP     BC
        RET

;------------------------------------------------------------------------------
; dir_find_name — search panel for dir_nb; CY = already present
;------------------------------------------------------------------------------
dir_find_name:
        PUSH    BC
        PUSH    DE
        PUSH    HL
        LD      C,(IX+P_COUNT)
        LD      B,(IX+P_COUNT+1)
        LD      A,B
        OR      C
        JR      Z,.df_miss
        PUSH    IX
        POP     HL
        LD      DE,P_NAMES
        ADD     HL,DE                   ; HL → first stored name
.df_loop:
        PUSH    BC
        PUSH    HL
        LD      DE,dir_nb
        LD      B,11
.df_cmp:
        LD      A,(DE)
        CP      (HL)
        JR      NZ,.df_next
        INC     DE
        INC     HL
        DJNZ    .df_cmp
        ; match — saved HL is the start of this panel entry
        POP     HL
        LD      (dir_at),HL
        POP     BC
        POP     HL
        POP     DE
        POP     BC
        SCF
        RET
.df_next:
        POP     HL
        LD      DE,DIR_ENTRY_SIZE
        ADD     HL,DE
        POP     BC
        DEC     BC
        LD      A,B
        OR      C
        JR      NZ,.df_loop
.df_miss:
        POP     HL
        POP     DE
        POP     BC
        OR      A                       ; NC = not found
        RET

;------------------------------------------------------------------------------
; dir_append_buf — append dir_nb to panel; CY if full
;------------------------------------------------------------------------------
dir_append_buf:
        PUSH    BC
        PUSH    DE
        PUSH    HL

        LD      L,(IX+P_COUNT)
        LD      H,(IX+P_COUNT+1)
        LD      DE,MAX_FILES
        OR      A
        SBC     HL,DE
        JR      NC,.da_full

        LD      L,(IX+P_COUNT)
        LD      H,(IX+P_COUNT+1)
        CALL    entry_addr
        EX      DE,HL
        LD      HL,dir_nb
        LD      BC,NAME_LEN
        LDIR
        LD      HL,dir_sz
        LD      BC,3
        LDIR
        XOR     A
        LD      (DE),A
        INC     DE
        LD      (DE),A

        LD      L,(IX+P_COUNT)
        LD      H,(IX+P_COUNT+1)
        INC     HL
        LD      (IX+P_COUNT),L
        LD      (IX+P_COUNT+1),H

        POP     HL
        POP     DE
        POP     BC
        OR      A
        RET

.da_full:
        POP     HL
        POP     DE
        POP     BC
        SCF
        RET

;------------------------------------------------------------------------------
; entry_addr — IX = panel, HL = index → HL → stored name. Clobbers DE, AF.
;------------------------------------------------------------------------------
entry_addr:
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL                   ; * DIR_ENTRY_SIZE (16)
        PUSH    IX
        POP     DE
        ADD     HL,DE
        LD      DE,P_NAMES
        ADD     HL,DE
        RET

;------------------------------------------------------------------------------
; dir_measure — dir_ex/dir_s2/dir_rc → dir_sz, 24-bit byte length
; bytes = (extent * 128 + rc) * 128, extent = S2*32 + EX
;------------------------------------------------------------------------------
dir_measure:
        PUSH    BC
        PUSH    DE
        PUSH    HL
        LD      A,(dir_s2)
        LD      L,A
        LD      H,0
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL                   ; *32
        LD      A,(dir_ex)
        LD      C,A
        LD      B,0
        ADD     HL,BC                   ; HL = extent
        XOR     A
        LD      B,14
.dm_sh:
        ADD     HL,HL
        ADC     A,A                     ; AHL = extent * 16384
        DJNZ    .dm_sh
        LD      C,A
        LD      A,(dir_rc)
        PUSH    HL
        LD      L,A
        LD      H,0
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL                   ; HL = rc * 128
        LD      E,L
        LD      D,H
        POP     HL
        ADD     HL,DE
        LD      A,C
        ADC     A,0
        LD      (dir_sz),HL
        LD      (dir_sz+2),A
        POP     HL
        POP     DE
        POP     BC
        RET

;------------------------------------------------------------------------------
; dir_keep_max — if dir_sz is larger than the size at (dir_at), replace it
;------------------------------------------------------------------------------
dir_keep_max:
        PUSH    BC
        PUSH    DE
        PUSH    HL
        LD      HL,(dir_at)
        LD      DE,SIZE_OFF
        ADD     HL,DE
        PUSH    HL
        INC     HL
        INC     HL                      ; stored high byte
        LD      DE,dir_sz+2
        LD      B,3
.dk:
        LD      A,(DE)
        CP      (HL)
        JR      C,.dk_old
        JR      NZ,.dk_new
        DEC     HL
        DEC     DE
        DJNZ    .dk
        JR      .dk_old
.dk_new:
        POP     HL
        EX      DE,HL
        LD      HL,dir_sz
        LD      BC,3
        LDIR
        JR      .dk_ret
.dk_old:
        POP     HL
.dk_ret:
        POP     HL
        POP     DE
        POP     BC
        RET

;------------------------------------------------------------------------------
; dir_sort — insertion sort of the panel by the 11-byte name. IX = panel.
;------------------------------------------------------------------------------
dir_sort:
        LD      A,(IX+P_COUNT)
        OR      (IX+P_COUNT+1)
        RET     Z
        LD      HL,0
        LD      (dir_i),HL
.ds_outer:
        LD      HL,(dir_i)
        INC     HL
        LD      (dir_i),HL
        LD      E,(IX+P_COUNT)
        LD      D,(IX+P_COUNT+1)
        OR      A
        SBC     HL,DE
        RET     NC                      ; i >= count
        LD      HL,(dir_i)
        CALL    entry_addr
        LD      DE,dir_key
        LD      BC,DIR_ENTRY_SIZE
        LDIR
        LD      HL,(dir_i)
        LD      (dir_j),HL
.ds_inner:
        LD      HL,(dir_j)
        LD      A,H
        OR      L
        JR      Z,.ds_place
        DEC     HL
        CALL    entry_addr
        PUSH    HL                      ; entry j-1
        LD      DE,dir_key
        LD      B,NAME_LEN
.ds_cmp:
        LD      A,(DE)
        CP      (HL)
        JR      C,.ds_shift             ; key < entry, shift it right
        JR      NZ,.ds_stop             ; key > entry, insert here
        INC     DE
        INC     HL
        DJNZ    .ds_cmp
.ds_stop:
        POP     HL
        JR      .ds_place
.ds_shift:
        POP     HL
        LD      D,H
        LD      E,L
        LD      BC,DIR_ENTRY_SIZE
        ADD     HL,BC                   ; entry j
        EX      DE,HL                   ; HL = j-1, DE = j
        LD      BC,DIR_ENTRY_SIZE
        LDIR
        LD      HL,(dir_j)
        DEC     HL
        LD      (dir_j),HL
        JR      .ds_inner
.ds_place:
        LD      HL,(dir_j)
        CALL    entry_addr
        EX      DE,HL
        LD      HL,dir_key
        LD      BC,DIR_ENTRY_SIZE
        LDIR
        JR      .ds_outer

dir_i:          DW      0
dir_j:          DW      0
dir_key:        DS      DIR_ENTRY_SIZE

dir_nb:         DS      11
dir_ex:         DB      0
dir_s2:         DB      0
dir_rc:         DB      0
dir_sz:         DS      3
dir_at:         DW      0
dir_dma:        DS      128
dir_fcb:        DS      FCB_SIZE
