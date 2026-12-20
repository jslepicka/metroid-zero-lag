; Routines that run every pass and mostly find nothing to do. Each keeps the original's results; only the work on
; empty slots is skipped. Where the original leaves $4B (the current slot) set, the next routine in UpdateWorld that
; reads it sets it first.

;@chunk RandJ $C000
        JMP Rand                ; RandomNumbers

;@chunk Rand
; RandomNumbers: the original adds 5 to $2E and $13 to $2F five times in a loop. Same sums at once ($19, $5F); X kept,
; A = $2E as the original returns it.
Rand:   LDA $2E
        CLC
        ADC #$19
        STA $2E
        LDA $2F
        CLC
        ADC #$5F
        STA $2F
        LDA $2E
        RTS

;@chunk XpJ $CB3F
        JSR Xp                  ; UpdateWorld: was JSR UpdateAllEnemyExplosions ($FA9D)

;@chunk Xp
; Enemy explosions: slots $C0-$D8 of the enemy table. Nothing to do when none is in use.
Xp:     LDA $6BB4
        ORA $6BBC
        ORA $6BC4
        ORA $6BCC
        BNE xp1
        RTS
xp1:    JMP $FA9D

;@chunk EpJ $F93B
        JMP Ep                  ; UpdateAllEnProjectiles

;@chunk Ep
; Enemy projectiles, slots $B0 down to $60: only the slots in use ($6AF4,X not 0) go through UpdateEnProjectile
; ($F949). For an empty one it only clears $6AF4,X again, if the slot's bit 1 of $0405 is clear.
Ep:     LDX #$B0
ep1:    LDA $6AF4,X
        BEQ ep2
        JSR $F949
        LDX $4B
ep2:    TXA
        SEC
        SBC #$10
        TAX
        CMP #$50
        BNE ep1
        RTS

;@chunk TbJ $CB51
        JSR Tb                  ; UpdateWorld: was JSR UpdateAllTileBlasts ($FE1B)

;@chunk Tb
; Blasted blocks: thirteen slots at $0500. Nothing to do when all are empty.
Tb:     LDA $05C0
        ORA $05B0
        ORA $05A0
        ORA $0590
        ORA $0580
        ORA $0570
        ORA $0560
        ORA $0550
        ORA $0540
        ORA $0530
        ORA $0520
        ORA $0510
        ORA $0500
        BNE tb9
        RTS
tb9:    JMP $FE1B

;@chunk PbJ $CB5A
        JSR Pb                  ; UpdateWorld: was JSR UpdateAllPipeBugHoles ($FAF2)

;@chunk Pb
; Pipe bug holes: four slots, $FF in $0728+8k when unused.
Pb:     LDA $0740
        AND $0738
        AND $0730
        AND $0728
        CMP #$FF
        BNE pb9
        RTS
pb9:    JMP $FAF2

;@chunk TzJ $FDF9
        JMP Tz                  ; UpdateTourianItems, after the item check: the zebetite loop

;@chunk Tz
; Zebetites: CheckZebetite ($FE05) acts only on status 2 in $0758+8k, which only Tourian's own code sets (bank 3: a hit,
; $A2B7) and which the next CheckZebetite turns into 3; nothing outside Tourian writes these slots but the room setup
; for Tourian's rooms ($EEDE). So outside Tourian (bank 3) the loop finds nothing to do.
Tz:     LDA $23
        CMP #$03
        BEQ tz1
        RTS
tz1:    .rom $FDF9,12             ; the original loop (its branch is relative: back into this copy)
        JMP $FE05

;@chunk MlJ $F038
        JMP Ml                  ; CollisionDetection: was STA $010F

;@chunk Ml
; CollisionDetection's first loop: the four mellow slots ($B0,X); skip it when none is in use.
Ml:     STA $010F
        LDA $C8
        ORA $C0
        ORA $B8
        ORA $B0
        BEQ ml9
        JMP $AFF4               ; the area bank's mellow loop (asm/area.asm): its own, or the original at $F03B
ml9:    JMP Dl
;@chunk VwJ $C2FA
        JMP Vw                  ; VRAMStructWriteData (NMI): was BCC $C2FD / INY

;@chunk Vw
; The NMI's copy of each VRAM string. A run of one repeated byte (C = 1) goes back to the original loop at $C300; a
; string of distinct bytes (C = 0) is copied here without the original's BCS and its INY before every byte. The
; original ends with Y on the last byte (then $C308 INY): here Y is already past it, so on to $C309.
Vw:     BCC vw0
        INY
        JMP $C300
vw0:    INY
vw1:    LDA ($00),Y
        STA $2007
        INY
        DEX
        BNE vw1
        JMP $C309

;@chunk EnLJ $F345
        JMP EnL                 ; UpdateAllEnemies

;@chunk EnL
; UpdateAllEnemies: slots $50 down to $00 through UpdateEnemy ($F351), which stores X in $4B; the next slot without
; the original's JSR Xminus16 ($F1F4) each time.
EnL:    LDX #$50
el1:    JSR $F351
        LDA $4B
        SEC
        SBC #$10
        TAX
        BNE el1
        JMP $F351
;@chunk DlJ $F082
        JMP Dl                  ; CollisionDetection's door loop (the mellow loop above falls into it)

;@chunk Dl
; Samus against the doors, slots $B0 down to $80 (status 2: closed), as $F082-$F09B without the JSR Xminus16 a slot.
Dl:     .rom $F082,2              ; CollisionDetection+$4E
dl1:    .rom $F084,5
        BNE dl2
        .rom $F08B,5
        BEQ dl9
        .rom $F092,6
dl2:    TXA
        SEC
        SBC #$10
        TAX
        BMI dl1
dl9:    JMP $F09D

;@chunk UmJ $CB42
        JSR Um                  ; UpdateWorld: was JSR UpdateAllMellows ($FC65)

;@chunk Um $C46E
; UpdateAllMellows by area bank ($23 = the bank mapped at $8000 in play): Kraid's own (asm/area.asm UmK), else $FC65.
Um:     LDA $23
        CMP #$04
        BEQ um4k                ; bank 4 (Kraid): its own at $AF90
        JMP $FC65
um4k:   JMP $AF90

;@chunk Ih $EE4A
; The item history search ($EE4A: is the item, door or Zebetite at $06/$07 in the list at $6887, $6886 bytes long?),
; in place. The original loads $07 again for every entry; here it stays in A, and the rare entry whose high byte
; matches is checked in IhC. Same answer: C, and Y (the entry found, else 0). A and N/Z differ, which no caller reads
; (each branches on C, then loads A: $EBCB, $EE14, $EEB9, $EED7).
Ih:     LDY $6886
        BEQ ihn
        LDA $07
ih1:    CMP $6886,Y
        BEQ ihc
ih2:    DEY
        DEY
        BNE ih1
ihn:    CLC
        RTS
ihc:    JMP IhC

;@chunk IhC
IhC:    LDA $06
        CMP $6885,Y
        BEQ ihf                 ; found: C = 1
        LDA $07
        JMP ih2
ihf:    RTS

;@chunk ZV
; Tourian's notes on the item history (asm/area.asm, zln / zlk): ZN, how many of its bytes have been looked at, then ZF,
; a flag each for Mother Brain and the five Zebetites. Here only so that WLoad, which copies the work-RAM code again at
; every area load, clears them: the list is rebuilt (new game, password) only before such a load.
ZV:     .byte $00
        .byte $00,$00,$00,$00,$00,$00
