; Sound engine (NMI, every frame): the routine at $B4BD in the code banks 0-5 share. With A = a channel
; group's request bits and X = its table ($B200+X: four bytes to $E0-$E3, one to $065C), it finds the first
; request bit and leaves its handler pointer in $E2/$E3 (or the table's default). The original copies the five
; bytes with ($E4),Y and finds the bit by shifting $064D in memory, ~265 cycles with no request, about ten times
; a frame. Same exits: no request: A = 0, Y = $10, C = 1, Z = 1, N = 0; request: Y = 2i+1, A = the request bits,
; C = 1; $E2, $E3, $064D and $065C as the original; X and V kept. $E0/$E1 are written only when there is a
; request and $E4/$E5 never: the original reads $E0/$E1 only right after a request ($B4EF) or after setting them
; ($B384), and $E4/$E5 only in its own copy loop. $B4EE must stay an RTS: the handler tables point at it (and
; nothing reads these bytes as data in banks 0-5, checked by watching every read).

;@chunk SndJ $B4BD
        STA $064D
        LDY $B204,X
        STY $065C
        LDY $B202,X
        STY $E2
        LDY $B203,X
        STY $E3
        TAY
        BNE sw
        LDY #$10                ; no request (A = 0): Z = 1, N = 0, C = 1 from the compare
        CMP #$00
        RTS
sw:     LDY $B200,X
        STY $E0
        LDY $B201,X
        STY $E1
        LDY #$00
        PHA
sl:     ASL A
        BCS SndF
        INY
        INY
        BNE sl
        .byte $EA,$EA           ; (unused)
        RTS                     ; $B4EE

;@chunk SndF $B4EF
SndF:   .rom 0:$B4EF,9            ; as $B4EF-$B4F6, then $B4EA-$B4EE ($064D was never changed)
        PLA
        RTS

;@chunk PadJ $C228
; The joypad bit loop (NMI, both controllers, every frame): the original keeps the result in A through PHA/PLA
; and ORs bits 0 and 1 through $00, 28 cycles a bit. Same eight reads of $4016,X; A = the result as before.
; $00 is overwritten right after (STY $00 at $C23D) and the carry left here is dead (the next carry use is the
; CMP at $C257).
        LDY #$08
pl:     LDA $4016,X
        AND #$03
        CMP #$01                ; C = bit 0 or bit 1
        ROL $00
        DEY
        BNE pl
        LDA $00
        NOP
