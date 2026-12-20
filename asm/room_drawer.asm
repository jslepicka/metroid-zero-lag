; Room drawer (SetupRoom from $EA3F to EndOfRoomObjects / EndOfRoom). Same room RAM, the same
; zero page left behind and the same A/X/Y as the original, checked for every room against the original.
;   - the build splits each area's metatile table (4 bytes per metatile) into four tables M apart (top left,
;     top right, bottom left, bottom right); only the room drawer reads it (checked by watching every read)
;   - fill: 15 name-table stores and the attribute store per pass over 64 offsets (a copy per half)
;   - metatiles: Y = metatile, X = position in the page; the four stores go through absolute,X addresses whose
;     high byte is set once per row; the structure byte through a self-modified address; the loop ends at
;     the row's end position (clipped at the end of the line once per row)
;   - attributes (objects whose palette differs from the room's): after the row's tiles, one pass over the
;     row's attribute bytes, two metatiles per read-modify-write where they share a byte; exact, since
;     (b & M0 | S0) & M1 | S1 = b & (M0 & M1) | (S0 & M1 | S1), in the original's order
;   - what the original leaves in $00/$01, $0E, $10, $11 after the last row is worked out once, at the end
; Chunks ending in _W run from WRAM (self-modified).

SHP  = $6FF0                    ; object palette shifted for the four attribute quadrants (as UpdateAttrib)
PV   = $6FF4                    ; fill: the attribute value (read only by the fill, before any object)
PVT  = $6FF4                    ; RowEndA pair values, per object: +0 upper half, +2 lower half of an attribute block
RCNT = $6FF7                    ; RowEndA / DEnd: metatile count
TB   = $74FE                    ; this area's fill table (48 bytes, one per room), copied by WLoad
TBTAG = $752E                   ; the area bank it was copied for
; The drawer keeps its working values in zero page the original never uses, $F1-$F7, where the original's
; drawing uses $00, $01, $02, $03, $0E, $10 and $11; when a room is finished they are copied to those (DTail),
; so the game finds what the original leaves there. That lets a room be drawn ahead of time (asm/flip.asm)
; without touching anything the game uses.
; Pre-drawing: $22 is $80 while the pre-drawer runs; $F8 says a pre-draw is in progress (1, 3 or $83 not started,
; 2 or $82 suspended) and $F9 is its room (also the room of a draw in the entry pass). In work RAM the original
; never uses ($6800-$682F):
FIN0 = $6800                    ; what a finished pre-draw leaves in zero page, per name table (17 bytes, ZD's order)
FIN1 = $6811
SS1  = $6822                    ; the stack pointer of the suspended pre-drawer ($F8 = $82: its interrupt frame right above)
RA   = $32                      ; and its A, X, Y (SpareMem32, SpareMem0724: nothing in the game reaches them)
RX   = $0724
RY   = $0725
PY   = $6823                    ; the map cell being looked at (y, x)
PX   = $6824
PA   = $6825                    ; scroll axis: 0 vertical, 1 horizontal
PS   = $6826                    ; scroll position on that axis
GD   = $6827                    ; Gen: the bits to change
TAG0 = $6828                    ; the room finished in each name table's spare buffer ($FF: none)
MK0  = $682A                    ;  and its end marker ($FD or $FF)
PDNT = $682C                    ; the name table of the pre-draw in progress
PN   = $682D                    ; candidate name table
PL   = $682E                    ; the pass counter when there was nothing left to pre-draw

;@chunk RJ $EA3F
        JMP FD
;@chunk RJ2 $EA5D
        JMP DR                  ; SetupRoom's $FE path (no room uses the placeholder)

;@chunk FD
; The name table's buffers were switched at the start of SetupRoom (FlipF, asm/flip.asm). If the room was
; pre-drawn into the one now in use, nothing is drawn (Hit). Otherwise draw it now, which ends any pre-draw
; in progress.
FD:     JSR $EB85               ; the name table the room goes on
        TAX
        LDA TAG0,X
        CMP $5A
        BNE fdm
        JMP Hit
fdm:    LDA #$FF
        STA TAG0,X
        LDA #$00
        STA $F8
        LDA $02                 ; (the attribute pointer stays as it is if no object changes the attributes)
        STA $F3
        LDA $03
        STA $F4
        LDA $5A
        STA $F9
        JSR FDp
        JSR $EA05               ; SelectRoomRAM: $39/$3A
AfterSel:
        LDX $23                 ; area bank: the four tile tables are M apart
        LDA $3F
        STA T0+1
        CLC
        ADC MTab-1,X
        STA T1+1
        LDA $40
        STA T0+2
        ADC #$00
        STA T1+2
        LDA T1+1
        ADC MTab-1,X
        STA T2+1
        LDA T1+2
        ADC #$00
        STA T2+2
        LDA T2+1
        ADC MTab-1,X
        STA T3+1
        LDA T2+2
        ADC #$00
        STA T3+2
        LDX $68
        LDA $F018,X             ; InitTables' attribute fill for the room palette
        STA PV
        LDA #$00                ; name-table rows the room's objects cover at the top and bottom: skip their
        LDX $23                 ;  fill (TB: this area's table, copied by WLoad; byte offset of the first
        CPX TBTAG               ;  store to run, 45 = none)
        BNE fd6
        LDX $F9
        LDA TB,X
fd6:    SEC
        SBC #$3A                ; the loop's branch back to that store (it ends 58 bytes on)
        STA FAB+1
        JSR Gen                 ; the stores' high bytes, for the buffer in $3A
        LDY #$FF                ; (the loop's INY makes it 0)
        LDA #$FF
        JMP FAI
MTab:   .byte $MT1,$MT2,$MT3,$MT4,$MT5

;@chunk FDp_Q
; A = room: $33/$34 = its data after the palette byte, $68 = the palette (as SetupRoom from $EA41).
FDp:    .rom $EA41,17             ; SetupRoom+$16
        INC $33
        BNE fp1
        INC $34
fp1:    RTS

;@chunk Gen
; Point the fill's 16 stores at the buffer whose high byte is in $3A: the buffers' high bytes differ in the
; same bits for every store.
Gen:    LDA FA0+2
        EOR $3A
        BEQ gn9
        STA GD
        LDA FA0+50
        EOR GD
        STA FA0+50
        LDY #$2C
gn1:    LDA FA0,Y
        EOR GD
        STA FA0,Y
        DEY
        DEY
        DEY
        BPL gn1
gn9:    RTS

;@chunk Fill_W
; Name table to $FF, attribute table to the room fill. The rows go outside in, so the covered top and bottom
; rows the table skips are the first stores; entered at the INY (Y = $FF) with the branch back patched to the
; first store to run. The addresses are set by Gen.
FA0:    STA $6000,Y
        STA $6380,Y
        STA $6040,Y
        STA $6340,Y
        STA $6080,Y
        STA $6300,Y
        STA $60C0,Y
        STA $62C0,Y
        STA $6100,Y
        STA $6280,Y
        STA $6140,Y
        STA $6240,Y
        STA $6180,Y
        STA $6200,Y
        STA $61C0,Y
        LDA PV
        STA $63C0,Y
        LDA #$FF
FAI:    INY
        CPY #$40
FAB:    BNE FA0
        JMP FillE

;@chunk FillE
; As InitTables leaves it: $00 = 0, $01 = page + 3 (X and Y are set again before they matter).
FillE:  LDA #$00
        STA $F1
        LDA $3A
        CLC
        ADC #$03
        STA $F2
        JMP DR

;@chunk DR
DR:     LDY #$00
        LDA ($33),Y
        CMP #$FD
        BCC DRO
        BEQ de0                 ; $FD: end of the objects
        CMP #$FE
        BNE de0                 ; $FF: end of the room
        JMP $EABC
de0:    JMP DEnd
DRO:    STA $F5                 ; position %yyyyxxxx
        ASL A
        ASL A
        AND #$C0
        STA $37
        LDA $F5
        AND #$0F
        ASL A
        ORA $37
        STA $37
        LDA $F5
        ASL A
        ROL A
        ROL A
        AND #$03
        CLC
        ADC $3A
        STA $38
        LDY #$01
        LDA ($33),Y
        .rom $EA97,11             ; DrawRoomObject+$37
        LDY #$02
        LDA ($33),Y
        STA $67
        CMP $68
        BEQ dro1
        STA SHP                 ; palette differs: as UpdateAttrib's shifts, and attributes after each row
        ASL A
        ASL A
        STA SHP+1
        BCS c1
        ASL A
        ASL A
        STA SHP+2
        BCS c2
        ASL A
        ASL A
        STA SHP+3
        JMP c3
c1:     STA SHP+2
c2:     STA SHP+3
c3:     LDA SHP                 ; pair values for RowEndA: (S0 & M1) | S1 and (S2 & M3) | S3
        AND #$F3
        ORA SHP+1
        STA PVT
        LDA SHP+2
        AND #$3F
        ORA SHP+3
        STA PVT+2
        LDA #<RowEndA
        STA MX+1
        LDA #>RowEndA
        STA MX+2
        JMP dro2
dro1:   LDA #<RowEnd
        STA MX+1
        LDA #>RowEnd
        STA MX+2
dro2:   JSR DS
        LDA $33
        CLC
        ADC #$03
        STA $33
        BCC d3
        INC $34
d3:     JMP DR

;@chunk DS
; The object's structure rows. Per row, as the original: $0E = n, $00/$01 = row start; stop at $FF or where
; the row would reach the attribute table. RowEnd (after a row) falls into DS.
RowEnd: LDA $F5                 ; structure += n + 1
        SEC
        ADC $35
        STA $35
        BCC re1
        INC $36
        CLC
re1:    LDA $37                 ; row base += $40
        .rom $EA75,4              ; DrawRoomObject+$15
        BCC DS
        INC $38
DS:     LDY #$00
        LDA ($35),Y
        CMP #$FF
        BNE ds0
        RTS
ds0:    TAX
        .rom $EF13,6              ; n = low nibble, 0 means 16
ds1:    STA $F5
        ASL A
        STA $F7                 ; 2n (scratch: $11 is set at the end)
        TXA
        AND #$F0
        LSR A
        LSR A
        LSR A                   ; 2 * x offset, carry clear
        ADC $37
        STA $F1
        TAX                     ; X = position in the page
        LDA $38
        ADC #$00
        STA $F2
        CMP S0+2                ; the stores' page (the same for most rows; harmless if the row then stops)
        BEQ ok
        STA S0+2
        STA S1+2
        STA S2+2
        STA S3+2
ok:     AND #$03                ; the half's last page: stop at the attribute table
        CMP #$03
        BNE ok2
        CPX #$A0
        BCC ok2
        RTS
ok2:    TXA                     ; end position: start + 2n, or the end of the line if the row reaches it
        ORA #$E0
        CLC
        ADC $F7
        BCS clip
        TXA
        ADC $F7
ce:     STA CE+1
        LDA $35                 ; metatile bytes from ($35)+1
        SEC
        ADC #$00
        STA SF+1
        LDA $36
        ADC #$00
        STA SF+2
        JMP Mt
clip:   TXA                     ; (when it ends exactly there, both give start + 2n)
        ORA #$1F
        ADC #$00                ; (carry set: +1)
        JMP ce

;@chunk Mt_W
Mt:
SF:     LDY $FFFF               ; metatile (self-modified address, stepped below)
        INC SF+1
        BNE m1
        INC SF+2
m1:
T0:     LDA $FFFF,Y
S0:     STA $FF00,X
T1:     LDA $FFFF,Y
S1:     STA $FF01,X
T2:     LDA $FFFF,Y
S2:     STA $FF20,X
T3:     LDA $FFFF,Y
S3:     STA $FF21,X
        INX
        INX
CE:     CPX #$00
        BNE Mt
MX:     JMP RowEnd              ; RowEnd, or RowEndA for an object whose palette differs

;@chunk RowEndA
; The row's attribute updates (palette SHP) for the metatiles from $00 to the end position, in the original's
; order per byte. Leaves $02/$03 at the last metatile's attribute byte, as UpdateAttrib does.
RowEndA:
        LDA $F1                 ; attribute row: lo = $C0 | ((hi&3)<<1 | lo>>7) << 3, hi = (hi & 4) | $63
        ASL A
        LDA $F2
        AND #$03
        ROL A
        ASL A
        ASL A
        ASL A
        ORA #$C0
        STA $F3
        LDA $3A
        ORA #$03
        STA $F4
        LDX #$00                ; quadrant pair: 2 in the lower half of the attribute block
        BIT $F1
        BVC ra1
        LDX #$02
ra1:    LDA CE+1                ; metatiles in the row
        SEC
        SBC $F1
        LSR A
        STA RCNT
        LDA $F1                 ; first byte; C = odd first column
        AND #$1F
        LSR A
        LSR A
        TAY
        BCC ra2
        LDA $EFF5,X             ; odd first column: the byte's second quadrant alone
        AND ($F3),Y
        ORA SHP+1,X
        STA ($F3),Y
        INY
        DEC RCNT
        BEQ rad
ra2:    LSR RCNT                ; pairs in one byte
        BEQ ra3
ra5:    LDA ($F3),Y
        AND PMC,X
        ORA PVT,X
        STA ($F3),Y
        INY
        DEC RCNT
        BNE ra5
ra3:    LDA #$02                ; the last column even (bit 1 of the end position): its quadrant alone
        BIT CE+1
        BEQ rad
        LDA $EFF4,X
        AND ($F3),Y
        ORA SHP,X
        STA ($F3),Y
        INY
rad:    DEY                     ; $02 = the last metatile's byte
        TYA
        ORA $F3
        STA $F3
        JMP RowEnd
PMC:    .byte $F0,$00,$0F

;@chunk DEnd
; End of the objects. Unless the last row looked at stopped at the attribute table (then the zero page is as
; the original leaves it), leave what the original leaves after that row: $00/$01 = start + 2 * drawn,
; $0E = n - drawn + 1 if it stopped at the end of the line, else 0. $11 = 4m + 4 of the last metatile drawn,
; $10 = 0. Then A = the marker, X = $FF, Y = 0.
DEnd:   PHA
        LDA $F2
        AND #$03
        CMP #$03
        BNE dn1
        LDA $F1
        CMP #$A0
        BCS dn3
dn1:    LDA CE+1
        SEC
        SBC $F1
        LSR A
        STA RCNT                ; drawn
        LDA CE+1
        CMP $F1                 ; below the start: the row ended at the end of the page
        STA $F1
        BCS dn2
        INC $F2
dn2:    AND #$1F
        BNE dn2a
        LDA $F5
        SEC
        SBC RCNT
        CLC
        ADC #$01
        BNE dn2b
dn2a:   LDA #$00
dn2b:   STA $F5
dn3:    LDA SF+1                ; the last metatile drawn is just before the metatile address
        SEC
        SBC #$01
        STA $F6
        LDA SF+2
        SBC #$00
        STA $F7
        LDY #$00
        LDA ($F6),Y
        ASL A
        ASL A
        CLC
        ADC #$04
        STA $F7
        STY $F6
DTail:  BIT $22
        BPL dt1
        PLA
        JMP PDone               ; a pre-draw ends here
dt1:    LDX #$06                ; the working values, to where the original leaves them
dt2:    LDY ZO,X
        LDA $F1,X
        STA $0000,Y
        DEX
        BPL dt2
        LDY #$00
dt3:    PLA
        LDX #$FF
        CMP #$FD
        BEQ de1
        JMP $EAF4               ; EndOfRoom
de1:    JMP $EACA               ; EndOfRoomObjects
