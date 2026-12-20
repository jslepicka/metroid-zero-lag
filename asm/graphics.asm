;@chunk GfxJ $C7AB
        JMP LGfx                ; LoadGFX: the table now lives in bank 6

;@chunk LGfx
; LoadGFX with the GFXInfo table moved to bank 6 at GFXT (7-byte entries, as the original).
LGfx:   LDA #$FF
LG1:    .rom $C7AD,4              ; LoadGFX+$2
        BPL LG1
        PHA
        LDY #$06
        JSR $C4EF               ; BankSwitch to 6 (Y kept)
        PLA
        TAY
        LDX #$06
LG2:    LDA GFXT,Y
        .rom $C7B9,4              ; LoadGFX+$E
        BPL LG2
        .rom $C7BF,22             ; the graphics' bank; CopyGFXBlock; back to the current bank

;@chunk LoadList
; The pattern-table set-ups (were LDY #id / JSR LoadGFX sequences at $C5D7-$C6DF): X = list offset in
; GLIST (bank 6). $FE: load the next id only if Samus has no suit ($69B3); $FF: end. The body is in bank 6
; (LoadL6 at WLOADA, lib/stage2.py) and ends like the originals: current bank mapped, A = Y = bank, X = $FF.
LoadList: LDY #$06
        JSR $C4EF
        JMP WLOADA

;@chunk GTitle
GTitle:  LDX #$00
        JMP LoadList

;@chunk GTitle2
GTitle2:  LDX #$01
        JMP LoadList

;@chunk GBrin
GBrin:  LDX #$0A
        JMP LoadList

;@chunk GTour
GTour:  LDX #$19
        JMP LoadList

;@chunk GEnd
GEnd:  LDX #$35
        JMP LoadList

;@chunk GC6D6
GC6D6:  LDX #$3A
        JMP LoadList

;@chunk InitB $C5B6
; InitBank2, 4 and 5 (Norfair, Kraid's lair, Ridley's hideout: were three copies at $C583, $C5B6 and $C5C3, each
; LDA #$00 / STA $1D / JSR ScreenNmiOff / JSR <its graphics> / JMP NMIOn): one body, X = the area's load list.
; ScreenNmiOff and LoadList keep X.
IB2:    LDX #$11
        BNE ib0
IB4:    LDX #$24
        BNE ib0
IB5:    LDX #$2D
ib0:    .rom $C583,7              ; InitBank2: $1D = 0, ScreenNmiOff
        JSR LoadList
        JMP $C487

;@chunk BIT2 $C523
        .byte <IB2,>IB2         ; BankInitTable, banks 2, 4 and 5 (was $C583, $C5B6, $C5C3)
;@chunk BIT4 $C527
        .byte <IB4,>IB4,<IB5,>IB5

;@chunk PC54C $C54C
        JSR GTitle
;@chunk PC572 $C572
        JSR GBrin
;@chunk PC5A2 $C5A2
        JSR GTour
;@chunk PC5D4 $C5D4
        JMP GEnd

;@chunk HookNtF $E5BF
        JSR NtF                 ; was JSR SeparateControlBits

;@chunk NtF
; UpdateNameTable's data, in place of JSR SeparateControlBits (A = control byte, X = VRAM buffer index,
; Y = 0). When the control byte and the whole column or row fit in the buffer, copy all but the last
; byte here (the original loop costs ~70 cycles a byte) and leave $00/$01 where the original would be
; with one byte to go: the original loop does the last byte and ends with its own registers, flags
; and zero page. Otherwise SeparateControlBits and the original loop run exactly as before (including
; the buffer-full exit, which drops UpdateNameTable's return address).
NtF:    PHP
        PHA
        AND #$3F
        STA $05                 ; the count (SeparateControlBits stores the same)
        TXA
        CLC
        ADC $05
        CMP #$4E
        PLA
        BCS nfo
        PLP
        JSR $C3C6               ; cannot fill the buffer now
        LDA $05
        SEC
        SBC #$01
        STA $06                 ; bytes to copy here ($06 ends 0 in the original too)
        BIT $04
        BMI nfc
        LDA $06                 ; a row: stride 1, two bytes a turn
        LSR A
        BCC nfr
        LDA ($00),Y             ; (an odd count: one first)
        STA $07A1,X
        INX
        INY
        CPY $06
        BEQ nfe
nfr:    LDA ($00),Y
        STA $07A1,X
        INY
        LDA ($00),Y
        STA $07A2,X
        INX
        INX
        INY
        CPY $06
        BNE nfr
        BEQ nfe
nfc:    LDA ($00),Y             ; a column: stride 32
        STA $07A1,X
        INX
        TYA
        CLC
        ADC #$20
        TAY
        BCC nfc1
        INC $01
nfc1:   DEC $06
        BNE nfc
nfe:    .rom $C2A8,6              ; $00/$01 += what Y covered ($01 already carried)
        BCC nfe1
        INC $01
nfe1:   LDA #$01
        STA $05
        LDY #$00
        RTS
nfo:    PLP
        JMP $C3C6

;@chunk CGB $C7D5
; CopyGFXBlock in place: the same bytes to the PPU ($03/$04 address, $01/$02 source, $05/$06 count), in a shorter
; loop that sets the PPU address once (it counts on by itself). A length of $8000 or more is a compressed block
; (lib/stage2.py gfx_compress): the length field holds its decoder's address in the same bank, which writes it.
CGB:    BIT $06
        BMI cgz
        .rom $C7DB,12
        LDX $05
        BNE cg1
        DEC $06
cg1:    LDA ($01),Y
        STA $2007
        INY
        BNE cg2
        INC $02
cg2:    DEX
        BNE cg1
        DEC $06
        BPL cg1
        RTS
cgz:    JMP ($0005)

