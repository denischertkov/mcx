;==============================================================================
; help/help.asm — F1 help overlay
;
; Public entry points:
;   help_show     clear, print help text, wait for key, return
;==============================================================================

        INCLUDE "include/cpm.inc"

;------------------------------------------------------------------------------
; help_show
;------------------------------------------------------------------------------
help_show:
        PUSH    DE
        CALL    term_cls
        LD      DE,help_text
        CALL    bdos_print
        CALL    keys_get
        POP     DE
        RET

help_text:
        DB      "MCX - dual-panel file manager for CP/M 2.2",CR,LF
        DB      CR,LF
        DB      "Usage: MCX [d:] [d:] [/c|/b]   /c color, /b mono",CR,LF
        DB      CR,LF
        DB      "Keys:",CR,LF
        DB      "  Arrows     move cursor in active panel",CR,LF
        DB      "  Home/End   first / last file in the panel",CR,LF
        DB      "  Tab        switch active panel",CR,LF
        DB      "  Enter      run .COM (returns to CP/M)",CR,LF
        DB      "  F1         this help",CR,LF
        DB      "  F3         view text (arrows, PgUp/PgDn, Space)",CR,LF
        DB      "  F4         edit text (F2 save, Esc exit/save prompt)",CR,LF
        DB      "  F5         copy to other panel's drive",CR,LF
        DB      "  F6         rename in active panel",CR,LF
        DB      "  F8         delete (Y to confirm)",CR,LF
        DB      "  F10/Ctrl-C quit to CP/M",CR,LF
        DB      "  Ctrl-L     LEFT panel: drive menu",CR,LF
        DB      "  Ctrl-R     RIGHT panel: drive menu",CR,LF
        DB      CR,LF
        DB      "Drive menu: arrows/Enter, or letter A-P, Esc=cancel.",CR,LF
        DB      "Size column: bytes, rounded up to 128.",CR,LF
        DB      "(C) 20261130 Denis Chertkov, denis@chertkov.info",CR,LF
        DB      CR,LF
        DB      "Press any key to return...$"
