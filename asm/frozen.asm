; Samus vs frozen enemies (SamusCollisionWithSolidEntities, $D976): a scan that returns at once when no enemy
; is frozen, then quick rejects before the original test, including pairs across the screen seam (SfX, and
; VFast for the enemy-hit test in vertical rooms). Instructions kept from the original come from the input ROM
; (.rom).

;@chunk HookSolid $D976
        JMP SolidFast           ; the loop at $D983, rewritten (below)

;@chunk SolidFast
; SamusCollisionWithSolidEntities ($D976): Samus against every frozen enemy (status 4), slots $50 down to $00,
; stopping at the first she stands on ($7D = 1), then the elevator ($D9A3: there with Y = 0 and $06/$08/$0A
; Samus's position, as the original has them). Callers read only $0307, $7D and $030A afterwards.
SolidFast: .rom $D976,8           ; $0307 = $7D = 0, Y = 0
        LDA #$04                ; most of the time nothing is frozen
        CMP $6B44
        BEQ SfAny
        CMP $6B34
        BEQ SfAny
        CMP $6B24
        BEQ SfAny
        CMP $6B14
        BEQ SfAny
        CMP $6B04
        BEQ SfAny
        CMP $6AF4
        BEQ SfAny
        JMP SfE
SfAny:  LDX #$50
        JMP SfL

;@chunk SfE
SfE:    LDA $0320               ; the elevator, as $D9A3
        BEQ sfr
        LDY #$00
        JSR $F186
        JMP $D9AA
sfr:    RTS

;@chunk SfLoop
; One slot. Same nametable (and Y = 0): the radius sums ($6AF5,X + $0301, $6AF6,X + $0302) are below 256 for
; every enemy and Samus, so |d| < r0 + r1 is |d| - r0 < r1 when |d| >= r0. When both tests pass the pair
; overlaps, and CheckCollisionOfXSlotAndYSlot ($F1FA) would only work out what is set here: $10 = 4, +2 if the
; enemy is above her (dy < 0), +1 if it is left of her (dx < 0); $11 = |dy|; $04 = the y radius sum.
sfy:    JMP SfY                 ; (here so that the branches to them, below, are short and usually not taken)
sfx:    JMP ($955E)             ; SfX through the area bank's vector: SfX itself, or Tourian's SXT (asm/area.asm)
SfL:    LDA $6AF4,X
        CMP #$04
        BNE SfN
        TYA                     ; Y is |dy| + 1 after a hit that was not "standing on it" (the original leaves it
        BNE sfy                 ;  so, and measures the remaining enemies with $0301+Y, $0302+Y: so does this)
        LDA $6AFB,X
        EOR $030C
        LSR A
        BCS sfx                 ; different nametables
        LDA $0400,X
        SEC
        SBC $030D
        BCS sv1
        EOR #$FF
        ADC #$01
        SEC
sv1:     SBC $0301
        BCC sv2
        CMP $6AF5,X
        BCS SfN
sv2:     LDA $0401,X
        SEC
        SBC $030E
        BCS sv3
        EOR #$FF
        ADC #$01
        SEC
sv3:     SBC $0302
        BCC sv4
        CMP $6AF6,X
        BCS SfN
sv4:     LDA $0401,X
        CMP $030E               ; C = 1: dx >= 0
        LDA #$02
        ROL A
        EOR #$01
        STA $10
        LDA $6AF5,X
        CLC
        ADC $0301
        STA $04
        LDA $0400,X
        SEC
        SBC $030D
        BCS sv5
        EOR #$FF
        ADC #$01
        INC $10
        INC $10
sv5:     STA $11
        JMP SfH
SfN:    TXA
        SEC
        SBC #$10
        TAX
        BPL SfL
        JMP SfE

;@chunk SfCross
; Different nametables, or Y not 0: the original's own tests, after a quick reject on the axis the nametable
; does not split (as 1.0 did).
SfY:    STY $0F                 ; ($0F: CheckCollisionOfXSlotAndYSlot sets it again)
        LDY #$00
        JSR $F186               ; Samus's position needs Y = 0
        LDY $0F
        JSR $F152
        JSR $F1BF
        JMP SfZ
SfX:    .rom $FB4B,9
        LDA $49
        AND #$02
        BNE sxh
        LDA $09                 ; vertical room: x
        SEC
        SBC $08
        BCS sx1
        EOR #$FF
        ADC #$01
sx1:    CMP $05
        BCS sxn
        BCC SfZ
sxh:    LDA $07                 ; horizontal room: y
        SEC
        SBC $06
        BCS sx2
        EOR #$FF
        ADC #$01
sx2:    CMP $04
        BCS sxn
SfZ:    JSR $F1FA
        BCS sxn
SfH:    JSR $D9BA               ; the original's hit handling: Z = 1 when she stands on it
        BNE sxn
        INC $7D
        JMP SfE
sxn:    JMP SfN

;@chunk CrossX
; FastHit's CrossNT (WRAM $76A8) jumps here: vertical rooms take VFast, horizontal ones carry on.
CrossX: LDA $49
        AND #$02
        BNE cx1
        JMP VFast
cx1:    JMP $76AE

;@chunk VFast
; FastHit across the nametable seam, vertical room ($49 & 2 = 0). X = enemy, Y = object, $07/$09/$0B from
; $F152. Same accept test as $F1FA: W = 256*($0B-$0A) + ($07-$06), pass if 0 <= |W|-16 < $04 and
; |$09-$08| < $05, with $0A = 1-$0B on the other nametable. C=1 reject, C=0 full check at $F140.
VFast:  LDA $6AF5,X
        .rom $F1E0,6              ; $F1E0 inline: CLC / ADC $0301,Y / STA $04
        LDA $07
        SEC
        SBC $030D,Y
        STA $05
        LDA $0B
        BEQ vB
        BCC vA0
        LDA $05                 ; $0B=1, no borrow: |W|-16 = d+240, needs d < 16
        CMP #$10
        BCS vr
        ADC #$F0
        CMP $04
        BCS vr
        BCC vx
vA0:    LDA $05                 ; $0B=1, borrow: |W|-16 = d-16, needs d >= 16
        SEC
        SBC #$10
        BCC vrej
        CMP $04
        BCS vr
        BCC vx
vB:     BCC vB0
        LDA #$F0                ; $0B=0, no borrow: |W|-16 = 240-d, needs d <= 240
        SEC
        SBC $05
        BCC vrej
        CMP $04
        BCS vr
        BCC vx
vB0:    LDA $05                 ; $0B=0, borrow: |W|-16 = 496-d, needs d >= 241
        CMP #$F1
        BCC vrej
        LDA #$F0
        SEC
        SBC $05
        CMP $04
        BCS vr
vx:     LDA $6AF6,X
        .rom $F1D9,6              ; $F1D9 inline: CLC / ADC $0302,Y / STA $05
        LDA $09
        SEC
        SBC $030E,Y
        BCS vx1
        EOR #$FF
        ADC #$01
vx1:    CMP $05
        BCS vr
        JMP $F140               ; C = 0 here: the full test (as the original's $F140)
vrej:   SEC
vr:     RTS                     ; C = 1: reject, back to FastHit's caller

;@chunk CrossP $76A8
        JMP CrossX              ; (WRAM: FastHit's CrossNT, patched each time WLoad runs)
        NOP
        NOP
        NOP

;@chunk FullP $76A0
        JMP ($8D5E)             ; (WRAM: FastHit's same-nametable exit, was JMP $F140; each area bank's vector at $8D5E
                                ;  holds $F140, or Tourian's HTA)

;@chunk CrossJ0 $76E2
        JMP ($8D5E)             ; (WRAM: FastHit's horizontal-room seam exits, enemy on name table 0 / 1; was JMP $F140)

;@chunk CrossJ1 $76F7
        JMP ($8D5E)
