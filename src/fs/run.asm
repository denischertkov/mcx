;==============================================================================
; fs/run.asm — Enter runs the .COM under the cursor
;
; CP/M loads a program over the TPA at 0100h, so MCX is overwritten. The
; bytes that perform the load are copied just below BDOS first and use only
; relative jumps, so they still work after the move. When the program exits
; it warm-boots to the CCP; MCX does not resume.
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
        LD      BC,run_image_end-run_image+RUN_PAD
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

        CALL    run_blank_tail
        CALL    term_reset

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

msg_notcom:     DB      "Not a COM file$"
msg_empty:      DB      "Empty file$"
msg_toobig:     DB      "Program too big$"
msg_runopen:    DB      "Cannot open$"
