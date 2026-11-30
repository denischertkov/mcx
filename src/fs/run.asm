;==============================================================================
; fs/run.asm — Enter runs the .COM under the cursor
;
; CP/M loads a program over the TPA at 0100h, so MCX is overwritten. The
; bytes that perform the load are copied just below BDOS first and use only
; relative jumps, so they still work after the move.
;
; Before the load, if A:$$$.SUB is absent, one record is written there: the
; same command that started MCX, so "A>F:MCX" comes back as F:MCX. A warm
; boot reloads the CCP, and the CCP runs that command. An existing $$$.SUB
; is left untouched, so an active SUBMIT batch is not replaced.
;
; The CCP cancels $$$.SUB when any console character is waiting. Programs
; that exit on a keypress leave that key, so the command is printed and
; then dropped. The warm-boot vector is pointed at a few bytes just under
; BDOS which discard pending keys and then jump to the real warm boot.
;
; The command tail at 0080h is cleared and both default FCBs are blank.
;==============================================================================

        INCLUDE "include/cpm.inc"
        INCLUDE "include/mcx.inc"

RUN_PAD         EQU     64              ; stack space under the loader

;------------------------------------------------------------------------------
; run_com — CY and (run_msg) on failure. Does not return when the program
; is launched.
;------------------------------------------------------------------------------
run_com:
        CALL    file_take_current
        JP      C,.rc_nofile
        LD      HL,file_src_name+8
        LD      A,(HL)
        CP      'C'
        JP      NZ,.rc_notcom
        INC     HL
        LD      A,(HL)
        CP      'O'
        JP      NZ,.rc_notcom
        INC     HL
        LD      A,(HL)
        CP      'M'
        JP      NZ,.rc_notcom

        CALL    file_cursor_name
        LD      DE,SIZE_OFF
        ADD     HL,DE
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        INC     HL
        LD      A,(HL)
        OR      A
        JP      NZ,.rc_big
        LD      A,D
        OR      E
        JP      Z,.rc_empty
        LD      (run_size),DE

        LD      HL,(0006h)
        LD      BC,run_image_end-run_image+RUN_PAD+(hook_end-hook_image)
        OR      A
        SBC     HL,BC
        LD      DE,TPA_START
        OR      A
        SBC     HL,DE                   ; HL = bytes that fit
        LD      DE,(run_size)
        OR      A
        SBC     HL,DE
        JR      C,.rc_big

        CALL    dir_bios_sel
        LD      A,(IX+P_DRIVE)
        CALL    bdos_set_drv
        LD      A,(file_src_drv)
        LD      C,A
        LD      HL,file_src_name
        LD      DE,run_fcb
        CALL    file_set_fcb
        LD      DE,DMA_DEFAULT
        LD      C,F_DMAOFF
        CALL    BDOS
        LD      DE,run_fcb
        LD      C,F_OPEN
        CALL    BDOS
        CP      0FFh
        JR      Z,.rc_open
        XOR     A
        LD      (run_fcb+FCB_CR),A
        LD      HL,(run_size)
        LD      B,7
.rsr:
        SRL     H
        RR      L
        DJNZ    .rsr
        LD      (run_recs),HL

        CALL    run_plant
        CALL    run_blank_tail
        CALL    term_reset
        CALL    run_hook_install

        LD      HL,(0006h)
        LD      BC,run_image_end-run_image
        OR      A
        SBC     HL,BC
        LD      (run_dest),HL
        EX      DE,HL
        LD      HL,run_image
        LD      BC,run_image_end-run_image
        LDIR
        LD      HL,(run_dest)
        PUSH    HL
        POP     IX
        JP      (IX)

.rc_nofile:
        LD      DE,msg_nofile
        JR      .rc_fail
.rc_notcom:
        LD      DE,msg_notcom
        JR      .rc_fail
.rc_empty:
        LD      DE,msg_empty
        JR      .rc_fail
.rc_big:
        LD      DE,msg_toobig
        JR      .rc_fail
.rc_open:
        LD      DE,msg_runopen
.rc_fail:
        LD      (run_msg),DE
        SCF
        RET

;------------------------------------------------------------------------------
; run_blank_tail — empty command tail and both default FCBs
;------------------------------------------------------------------------------
run_blank_tail:
        LD      HL,FCB1
        LD      D,H
        LD      E,L
        INC     DE
        LD      BC,007Fh-FCB1
        LD      (HL),0
        LDIR
        LD      HL,FCB1+1
        CALL    run_spaces
        LD      HL,006Dh
        CALL    run_spaces
        XOR     A
        LD      (DMA_DEFAULT),A
        RET

run_spaces:
        LD      B,11
.rs:
        LD      (HL),' '
        INC     HL
        DJNZ    .rs
        RET

;------------------------------------------------------------------------------
; run_remember — the command that started MCX. Called once from start.
; The CCP keeps that line in its buffer. "F:MCX" supplies drive F even when
; the logged drive is A. A bare "MCX" uses the logged drive.
;------------------------------------------------------------------------------
run_remember:
        CALL    bdos_get_drv
        LD      (run_home),A
        CALL    run_default_line
        CALL    run_from_ccp
        RET

run_default_line:
        LD      HL,run_line
        LD      A,(run_home)
        ADD     A,'A'
        LD      (HL),A
        INC     HL
        LD      (HL),':'
        INC     HL
        LD      (HL),'M'
        INC     HL
        LD      (HL),'C'
        INC     HL
        LD      (HL),'X'
        LD      A,5
        LD      (run_line_len),A
        RET

; Standard CCP is 800h below BDOS. SUBFCB at +07ACh starts 00,'$$$'.
run_from_ccp:
        LD      HL,(0006h)
        LD      DE,0800h-07ADh
        OR      A
        SBC     HL,DE
        LD      A,(HL)
        CP      '$'
        RET     NZ
        INC     HL
        LD      A,(HL)
        CP      '$'
        RET     NZ
        INC     HL
        LD      A,(HL)
        CP      '$'
        RET     NZ
        LD      HL,(0006h)
        LD      DE,0800h-7
        OR      A
        SBC     HL,DE
        LD      A,(HL)
        OR      A
        RET     Z
        CP      128
        RET     NC
        LD      B,A
        INC     HL
        CALL    run_skip_sp
        RET     Z
        CALL    run_take_drv
        CALL    run_take_name
        CALL    run_skip_ext
        LD      (run_rest),HL
        LD      A,B
        LD      (run_rest_n),A
        CALL    run_build_line
        RET

run_skip_sp:
.ss:
        LD      A,B
        OR      A
        RET     Z
        LD      A,(HL)
        CP      ' '
        RET     NZ
        INC     HL
        DEC     B
        JR      .ss

run_take_drv:
        LD      A,B
        CP      2
        RET     C
        INC     HL
        LD      A,(HL)
        DEC     HL
        CP      ':'
        RET     NZ
        LD      A,(HL)
        CALL    run_upper
        SUB     'A'
        RET     C
        CP      16
        RET     NC
        LD      (run_home),A
        INC     HL
        INC     HL
        DEC     B
        DEC     B
        RET

run_take_name:
        PUSH    HL
        PUSH    BC
        LD      HL,run_nam
        LD      D,H
        LD      E,L
        INC     DE
        LD      BC,8
        LD      (HL),0
        LDIR
        POP     BC
        POP     HL
        LD      DE,run_nam
        LD      C,8
.tn:
        LD      A,B
        OR      A
        RET     Z
        LD      A,(HL)
        CP      ' '
        RET     Z
        CP      '.'
        RET     Z
        CP      21h
        RET     C
        CALL    run_upper
        LD      (DE),A
        INC     HL
        INC     DE
        DEC     B
        DEC     C
        JR      NZ,.tn
        RET

run_skip_ext:
        LD      A,B
        OR      A
        RET     Z
        LD      A,(HL)
        CP      '.'
        RET     NZ
.se:
        LD      A,B
        OR      A
        RET     Z
        LD      A,(HL)
        CP      ' '
        RET     Z
        INC     HL
        DEC     B
        JR      .se

run_upper:
        CP      'a'
        RET     C
        CP      'z'+1
        RET     NC
        AND     5Fh
        RET

run_build_line:
        LD      DE,run_line
        LD      A,(run_home)
        ADD     A,'A'
        LD      (DE),A
        INC     DE
        LD      A,':'
        LD      (DE),A
        INC     DE
        LD      HL,run_nam
        LD      A,(HL)
        OR      A
        JR      NZ,.bl_nam
        LD      HL,run_mcx
.bl_nam:
        LD      C,2
.bl_nc:
        LD      A,(HL)
        OR      A
        JR      Z,.bl_tail
        LD      (DE),A
        INC     HL
        INC     DE
        INC     C
        JR      .bl_nc
.bl_tail:
        LD      HL,(run_rest)
        LD      A,(run_rest_n)
        OR      A
        JR      Z,.bl_len
        LD      B,A
.bl_tc:
        LD      A,C
        CP      126
        JR      NC,.bl_len
        LD      A,(HL)
        LD      (DE),A
        INC     HL
        INC     DE
        INC     C
        DJNZ    .bl_tc
.bl_len:
        LD      A,C
        LD      (run_line_len),A
        RET

run_mcx:        DB      'MCX',0

;------------------------------------------------------------------------------
; run_sweep — remove a used-up A:$$$.SUB (record count 0). A real batch,
; still holding commands, is left in place. Called after the command tail
; has been parsed: the search buffer is private.
;------------------------------------------------------------------------------
run_sweep:
        XOR     A
        CALL    run_sel_drv
        LD      C,0
        LD      HL,sub_name
        LD      DE,sub_fcb
        CALL    file_set_fcb
        LD      DE,run_sub
        LD      C,F_DMAOFF
        CALL    BDOS
        LD      DE,sub_fcb
        LD      C,F_SFIRST
        CALL    BDOS
        CP      0FFh
        RET     Z
        AND     3
        ADD     A,A
        ADD     A,A
        ADD     A,A
        ADD     A,A
        ADD     A,A
        LD      E,A
        LD      D,0
        LD      HL,run_sub
        ADD     HL,DE
        LD      DE,FCB_RC
        ADD     HL,DE
        LD      A,(HL)
        OR      A
        RET     NZ
        LD      C,0
        LD      HL,sub_name
        LD      DE,sub_fcb
        CALL    file_set_fcb
        LD      DE,sub_fcb
        LD      C,F_DELETE
        CALL    BDOS
        RET

;------------------------------------------------------------------------------
; run_plant — write one $$$.SUB record so the CCP restarts MCX. IX is the
; panel whose drive the child must see; it is restored before return.
; A failure here still returns: the program is launched either way.
;------------------------------------------------------------------------------
run_plant:
        PUSH    IX
        XOR     A
        CALL    run_sel_drv
        LD      C,0
        LD      HL,sub_name
        CALL    file_exists
        JR      NC,.rp_back
        CALL    run_sub_build
        LD      C,0
        LD      HL,sub_name
        LD      DE,sub_fcb
        CALL    file_set_fcb
        LD      DE,sub_fcb
        LD      C,F_MAKE
        CALL    BDOS
        INC     A
        JR      Z,.rp_back
        XOR     A
        LD      (sub_fcb+FCB_CR),A
        LD      DE,run_sub
        LD      C,F_DMAOFF
        CALL    BDOS
        LD      DE,sub_fcb
        LD      C,F_WRITE
        CALL    BDOS
        OR      A
        JR      NZ,.rp_del
        LD      DE,sub_fcb
        LD      C,F_CLOSE
        CALL    BDOS
        INC     A
        JR      NZ,.rp_back
.rp_del:
        LD      C,0
        LD      HL,sub_name
        LD      DE,sub_fcb
        CALL    file_set_fcb
        LD      DE,sub_fcb
        LD      C,F_DELETE
        CALL    BDOS
.rp_back:
        POP     IX
        CALL    dir_bios_sel
        LD      A,(IX+P_DRIVE)
        CALL    bdos_set_drv
        RET

; A = drive 0..15. BIOS SELDSK (E=1) and BDOS select. IX is preserved.
run_sel_drv:
        PUSH    AF
        LD      HL,(0001h)
        LD      DE,24
        ADD     HL,DE
        POP     AF
        LD      C,A
        PUSH    AF
        LD      E,1
        CALL    dir_jp_hl
        POP     AF
        JP      bdos_set_drv

; One 128-byte record: length, the remembered command, a trailing 0.
run_sub_build:
        LD      HL,run_sub
        LD      D,H
        LD      E,L
        INC     DE
        LD      BC,127
        LD      (HL),0
        LDIR
        LD      A,(run_line_len)
        OR      A
        RET     Z
        LD      (run_sub),A
        LD      C,A
        LD      B,0
        LD      HL,run_line
        LD      DE,run_sub+1
        LDIR
        RET

;------------------------------------------------------------------------------
; run_hook_install — keep a key left by the child from cancelling $$$.SUB.
; Lowers (0006) onto a trampoline so CALL 5 still reaches BDOS and a program
; that honours the top of memory does not overwrite the drain. No effect
; when the BIOS warm-boot slot is not the usual JP.
;------------------------------------------------------------------------------
run_hook_install:
        LD      HL,(0001h)
        LD      A,(HL)
        CP      0C3h
        RET     NZ
        LD      (run_wvec),HL
        INC     HL
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        LD      (run_wtarget),DE
        LD      HL,(run_wvec)
        LD      DE,3
        ADD     HL,DE
        LD      A,(HL)
        CP      0C3h
        RET     NZ
        LD      (run_const),HL
        LD      DE,3
        ADD     HL,DE
        LD      A,(HL)
        CP      0C3h
        RET     NZ
        LD      (run_conin),HL

        LD      HL,(0006h)
        LD      (run_real_bdos),HL
        LD      BC,hook_end-hook_image
        OR      A
        SBC     HL,BC
        LD      (run_hook_at),HL
        EX      DE,HL
        LD      HL,hook_image
        LD      BC,hook_end-hook_image
        LDIR

        LD      HL,(run_hook_at)
        INC     HL
        LD      DE,(run_real_bdos)
        CALL    run_poke
        LD      HL,(run_hook_at)
        LD      DE,hook_ldhl+1-hook_image
        ADD     HL,DE
        LD      DE,(run_hook_at)
        LD      HL,hook_saved-hook_image
        ADD     HL,DE
        EX      DE,HL
        LD      HL,(run_hook_at)
        LD      BC,hook_ldhl+1-hook_image
        ADD     HL,BC
        CALL    run_poke
        LD      HL,(run_hook_at)
        LD      DE,hook_ldde+1-hook_image
        ADD     HL,DE
        LD      DE,(run_wvec)
        CALL    run_poke
        LD      HL,(run_hook_at)
        LD      DE,hook_const+1-hook_image
        ADD     HL,DE
        LD      DE,(run_const)
        CALL    run_poke
        LD      HL,(run_hook_at)
        LD      DE,hook_conin+1-hook_image
        ADD     HL,DE
        LD      DE,(run_conin)
        CALL    run_poke
        LD      HL,(run_hook_at)
        LD      DE,hook_go+1-hook_image
        ADD     HL,DE
        LD      DE,(run_wtarget)
        CALL    run_poke

        LD      HL,(run_hook_at)
        LD      DE,hook_saved-hook_image
        ADD     HL,DE
        EX      DE,HL
        LD      HL,(run_wvec)
        LD      BC,3
        LDIR

        LD      HL,(run_hook_at)
        LD      (0006h),HL
        LD      HL,(run_wvec)
        LD      (HL),0C3h
        INC     HL
        LD      DE,(run_hook_at)
        LD      BC,hook_drain-hook_image
        EX      DE,HL
        ADD     HL,BC
        EX      DE,HL
        LD      (HL),E
        INC     HL
        LD      (HL),D
        RET

; HL = word address, DE = value
run_poke:
        LD      (HL),E
        INC     HL
        LD      (HL),D
        RET

;------------------------------------------------------------------------------
; Loader image. Executed only as a copy just below BDOS, with IX = that copy.
; No absolute references to this image: a relocated CALL would hit the
; original bytes, which the loaded program overwrites.
;------------------------------------------------------------------------------
run_image:
        LD      SP,IX
.rd:
        PUSH    IX
        POP     HL
        LD      BC,run_dma-run_image
        ADD     HL,BC
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        PUSH    DE
        LD      C,F_DMAOFF
        CALL    BDOS
        POP     HL
        LD      BC,128
        ADD     HL,BC
        PUSH    HL
        PUSH    IX
        POP     HL
        LD      BC,RUN_PAD
        OR      A
        SBC     HL,BC
        POP     DE
        PUSH    HL
        OR      A
        SBC     HL,DE
        POP     HL
        JR      C,.boom
        PUSH    IX
        POP     HL
        LD      BC,run_fcb-run_image
        ADD     HL,BC
        EX      DE,HL
        LD      C,F_READ
        CALL    BDOS
        OR      A
        JR      Z,.adv
        CP      1
        JR      Z,.eof
.boom:
        JP      0
.adv:
        PUSH    IX
        POP     HL
        LD      BC,run_recs-run_image
        ADD     HL,BC
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        DEC     DE
        DEC     HL
        LD      (HL),E
        INC     HL
        LD      (HL),D
        LD      A,D
        OR      E
        JR      Z,.eof
        PUSH    IX
        POP     HL
        LD      BC,run_dma-run_image
        ADD     HL,BC
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        DEC     HL
        PUSH    HL
        LD      HL,128
        ADD     HL,DE
        EX      DE,HL
        POP     HL
        LD      (HL),E
        INC     HL
        LD      (HL),D
        PUSH    IX
        POP     HL
        LD      BC,.rd-run_image
        ADD     HL,BC
        JP      (HL)
.eof:
        PUSH    IX
        POP     HL
        LD      BC,run_fcb-run_image
        ADD     HL,BC
        EX      DE,HL
        LD      C,F_CLOSE
        CALL    BDOS
        LD      DE,DMA_DEFAULT
        LD      C,F_DMAOFF
        CALL    BDOS
        LD      HL,(0006h)
        LD      SP,HL
        JP      TPA_START

run_fcb:        DS      FCB_SIZE
run_dma:        DW      TPA_START
run_recs:       DW      0
run_image_end:

run_size:       DW      0
run_dest:       DW      0
run_msg:        DW      0
run_home:       DB      0
run_nam:        DS      9
run_rest:       DW      0
run_rest_n:     DB      0
run_line:       DS      126
run_line_len:   DB      0
run_wvec:       DW      0
run_wtarget:    DW      0
run_const:      DW      0
run_conin:      DW      0
run_real_bdos:  DW      0
run_hook_at:    DW      0

sub_name:       DB      '$$$     SUB'
sub_fcb:        DS      FCB_SIZE
run_sub:        DS      128

; Copied just below BDOS. First instruction is the CALL 5 trampoline.
; Entered at hook_drain from the BIOS warm-boot slot. No CALL into this
; image: those addresses would hit the original bytes in the TPA.
hook_image:
        JP      0
hook_drain:
        LD      SP,0080h
hook_ldhl:
        LD      HL,0
hook_ldde:
        LD      DE,0
        LD      BC,3
        LDIR
        LD      B,16
hook_loop:
        PUSH    BC
hook_const:
        CALL    0
        OR      A
        JR      Z,hook_pop
hook_conin:
        CALL    0
        POP     BC
        DJNZ    hook_loop
        JR      hook_go
hook_pop:
        POP     BC
hook_go:
        JP      0
hook_saved:
        DB      0,0,0
hook_end:

msg_notcom:     DB      "Not a COM file$"
msg_empty:      DB      "Empty file$"
msg_toobig:     DB      "Program too big$"
msg_runopen:    DB      "Cannot open$"
