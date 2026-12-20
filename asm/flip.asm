; Room buffers. The original keeps the room on name table 0 at $6000 and the one on name table 3 at $6400.
; Here each name table has two buffers, $6000/$7800 and $6400/$7C00, and the one in use is kept in B0/B1
; (their high bytes). Bit 2 of a room RAM pointer's high byte still says which name table it belongs to,
; as in the original, so the code that tests that bit is unchanged; what changes is every place that builds
; a pointer from the constant $60, or steps from one name table's buffer to the other's.
;   B0   = $26   high byte of name table 0's buffer ($60 or $78)
;   B1   = $27   high byte of name table 3's buffer ($64 or $7C)
;   FLIP = $21   B0 EOR B1: steps a pointer to the other name table's buffer (the original's EOR #$04)
; $21, $22, $26 and $27 are never read or written by the original.

;@chunk MRP $E96A
; MakeRoomRAMPtr, in place: $04/$05 = the room RAM address of (y $02, x $03) on name table $0B, with the
; buffer's high byte in place of $60. It costs no more cycles than the original (it runs several times a pass:
; shots, bombs, enemy projectiles). Unlike the original it returns A = $04 and C undefined: every caller
; (GetObjRoomRAMPtr, GetEnemyRoomRAMPtr, the areas' door code, the shot test) loads A and sets C before
; using them.
MRP:    LDA $0B
        LSR A
        LDA $26
        BCC mr1
        LDA $27
mr1:    LSR A
        LSR A
        STA $05
        .rom $E96E,21             ; MakeRoomRAMPtr+$4
        RTS

;@chunk L798J $D798
        JMP L798

;@chunk L798
; The end of the bomb's pointer step ($D798): the original wraps the high byte inside $60-$67. Bits 0-2 are
; the page and the name table; the buffer comes from the name table the step landed on.
L798:   AND #$07
        STA $05
        AND #$04
        BEQ l80
        LDA $05
        AND #$03
        ORA $27
        STA $05
        RTS
l80:    LDA $05
        ORA $26
        STA $05
        RTS

;@chunk BX1 $D73A
        EOR $21                 ; was EOR #$04: the bomb's step to the other name table
;@chunk BX2 $D766
        EOR $21

;@chunk CleanJ $EA39
        JSR Clean               ; SetupRoom: was JSR $EC9B (remove the old room's objects)

;@chunk Clean
; The whole of $EC9B (up to its jump to the area's own cleanup) rewritten for speed: the same slots with the
; same tests and stores, but the slot loops are straight-line code or step X without a subroutine call.
; Y = the name table the room goes on, as in the original, except where it is that times four.
Clean:  LDX $49                 ; the scroll bits ($ED51 twice)
        DEX
        TXA
        EOR #$03
        TAX
        AND $6C
        STA $6C
        TXA
        AND $6D
        STA $6D
        LDA $FF                 ; (JSR $EB85 / TAY)
        EOR $49
        AND #$01
        TAY
        SEC
        LDX #$50                ; enemies
kl1:    TYA
        EOR $6AFB,X
        AND #$01
        BNE kl2
        .rom $ECB4,10
kl2:    TXA
        SBC #$10
        TAX
        BCS kl1
        .rom $ECC3,19             ; the $B0 slots
        SEC
        LDX #$B0                ; projectiles ($ED65)
kl3:    .rom $ED67,13
kl4:    TXA
        SBC #$10
        TAX
        BMI kl3
        TYA                     ; ($ED5B)
        EOR #$01
        TAX
        LDA #$00
        STA $6C,X
        JMP Clean2

;@chunk Clean2
Clean2: TYA
        ASL A
        ASL A
        TAY
        SEC
        LDX #$C0                ; tile blasts
kt1:    .rom $ECE4,11
kt2:    TXA
        SBC #$10
        TAX
        BCS kt1
        TYA
        LSR A
        LSR A
        TAY
        LDA $03D0               ; ($ED7A)
        CMP #$05
        BCC kd0
        TYA
        EOR $03DC
        LSR A
        BCS kd0
        STA $03D0
kd0:
        LDA $03E0
        CMP #$05
        BCC kd1
        TYA
        EOR $03EC
        LSR A
        BCS kd1
        STA $03E0
kd1:
        LDA $03F0
        CMP #$05
        BCC kd2
        TYA
        EOR $03FC
        LSR A
        BCS kd2
        STA $03F0
kd2:
        .rom $ED09,10
        JMP Clean3

;@chunk Clean3
Clean3:
        .rom $ED13,19             ; (already steps X in line)
        .rom $ED26,10
        CPY $0744
        BNE kr0
        LDA #$FF
        STA $0740
kr0:
        CPY $073C
        BNE kr1
        LDA #$FF
        STA $0738
kr1:
        CPY $0734
        BNE kr2
        LDA #$FF
        STA $0730
kr2:
        CPY $072C
        BNE kr3
        LDA #$FF
        STA $0728
kr3:
        CPY $074B               ; ($ED8C)
        BNE ks0
        LDA #$FF
        STA $0748
ks0:
        CPY $0753
        BNE ks1
        LDA #$FF
        STA $0750
ks1:
        JMP $95AE               ; the area's own

;@chunk FlipJ $EA3C
        JSR FlipF               ; SetupRoom: was JSR $ED98 (set up the room's items)

;@chunk FlipF
; A new room goes into its name table's other buffer, which becomes the one in use from here on. This is after
; the old room's objects are removed (Tourian finds the old room's zebetites by their room RAM address) and
; before the new room's items are set up (the new zebetites take their address there). Then on to $ED98.
FlipF:  JSR $EB85               ; the name table the room goes on
        TAX
        LDA $26,X
        EOR #$18
        STA $26,X
        LDA $26
        EOR $27
        STA $21
        JMP $ED98

;@chunk SelB $EA08
        JSR Base                ; SelectRoomRAM: was ASL A / ASL A / ORA #$60
        NOP

;@chunk TabR $E56D
        .byte $BE,$26,$00       ; GetNameAddrs: LDX $0026,Y (was LDX $E562,Y, the table $60,$64)

;@chunk StJ $DAB9
        JSR StatHi              ; the statues' tile pointer: was ASL A / ASL A / ORA $DAD6,Y
        NOP
        NOP
;@chunk StT $DAD6
        .byte $01,$00,$00,$00   ; that table's pages (it held $61,$60,$60,$60)

;@chunk Base_Q
; A = name table (0 or 1): A = the high byte of its buffer, C = 0.
Base:   LSR A
        BCS ba1
        LDA $26
        RTS
ba1:    LDA $27
        CLC
        RTS

;@chunk Base1
Base1:  JSR Base                ; Tourian: was ASL A / ASL A / ORA #$61
        ORA #$01
        RTS

;@chunk BrJ $DB02
        JSR Base2               ; the statue bridge's blocks: was ASL A / ASL A / ORA #$62
        NOP

;@chunk Base2
Base2:  JSR Base
        ORA #$02
        RTS

;@chunk ZCmp
; Tourian's cleanup at room load ($9C87): a zebetite whose room RAM high byte ($075A,X) is the one of the room being
; replaced is removed. Was JSR GetRoomRAMPtrHi / EOR $075A,X (patched in stage2.py). Compared without bits 3-4, which
; tell the two buffers of a name table apart and are 0 in every pointer of the original: a zebetite kept from before a
; game over (its address in a $78-$7F buffer, the screens since copied back to $60-$67) is still recognised.
ZCmp:   JSR $9D64
        EOR $075A,X
        AND #$E7
        RTS

;@chunk MbHi
; Mother Brain's explosion and final sweep (Tourian $9F1A and $A08C, patched in stage2.py): the high byte of
; a tile pointer on her name table ($9D), page 1 plus the carry from the low byte. Was PHP / LDA $9D /
; ASL A / ASL A / PLP / ADC #$61 (or ORA #$61 / PLP / ADC #$00).
MbHi:   PHP
        LDA $9D
        JSR Base1
        PLP
        ADC #$00
        RTS

;@chunk StatHi
StatHi: JSR Base
        ORA $DAD6,Y
        RTS

;@chunk TbP $FF25
; DrawTileBlast: the PPU address of a room RAM pointer. The original keeps bits 0-3 and 5 of the high byte,
; after setting bits 2-3 for name table 3; that only works for $60-$67. Same result from the page and the
; name-table bit alone (A and the flags are not used before they are set again).
        LDA $01
        AND #$07
        ORA #$20
        STA $01
        .rom $FF27,6
        ORA #$08
        STA $01
tb1:

;@chunk RegJ $FEEA
        JSR Reg                 ; DrawTileBlast: was LDA $0509,X (then STA $01)

;@chunk Reg
; The room RAM address of a blasted block, for drawing it: the page from the address the block keeps ($0508/$0509,X),
; the buffer from the one now in use on its name table. A block still growing back when a new room loads on that
; name table goes into the new room, as in the original (which has one buffer per name table); otherwise it would go
; into the buffer the old room was in, which is no longer shown: drawn on screen but missing from the room.
Reg:    LDA $0509,X
        LSR A
        LSR A
        LSR A                   ; C = the name table (bit 2)
        LDA $26
        BCC rg1
        LDA $27
rg1:    EOR $0509,X             ; the buffer's bits 3-7, the block's bits 0-2
        AND #$F8
        EOR $0509,X
        RTS

; ---------------------------------------------------------------------------------------------------------
; Pre-drawing. While the main loop waits for the next frame, the rooms the scroll can reach next are drawn
; into the spare buffers by the same drawer. When the game then asks for one of them, the spare buffer
; becomes the one in use and nothing is drawn.
;   The pre-drawer is a background task. It touches nothing the game uses: the spare buffers, the drawer's
;   own zero page ($F1-$F7, and $33-$3A, $67, $68, which nothing but the room setup reads and which the room
;   setup sets again), and its variables. The NMI that starts the next frame suspends it where it is: its
;   registers and return address stay on the stack where the NMI put them, the main loop goes on below them,
;   and the next wait resumes it through the NMI handler's own ending. So the game's pass starts as soon as
;   the NMI is over, however much of a room is left to draw.

;@chunk IdleJ $C0CB
        JSR Idle                ; was TAY / LDA $1A: the main loop's wait for the frame (asm/flip_fixed.asm)

;@chunk Plan
; The room the scroll loads next if it goes on, then the one it loads if it turns round. With two rooms on
; screen those go to different name tables, so both can wait in the spare buffers. With one room on screen
; they go to the same name table: the room behind is drawn only if there is nothing ahead.
; C = 0: a pre-draw was set up.
Plan:   LDA $4F
        STA PY
        LDA $50
        STA PX
        LDA $49
        LSR A
        TAX                     ; X = 0 vertical, 1 horizontal; C: scrolling down or right
        STX PA
        LDA $FF
        AND #$01
        EOR #$01
        STA PN                  ; the other name table
        LDA $56                 ; going through a door: by the door's side (below)
        BEQ pq0
        TXA
        BEQ pvs
        LDA $56                 ; a door in a horizontal room: $56 is 1 (right) or 2 (left), +$80 until the
        LSR A                   ;  scroll starts (SamusEnterDoor $8B13). Not her x: she is carried past the screen
        JMP pq9                 ;  edge, where it wraps. C = the right-hand door
; Vertical, going through a door out of a shaft ($56 is set some 20 passes before the next room loads; it is 3 or 4
; while the screen scrolls to line up with the door): plan as on a horizontal screen, from the room Samus is in (the
; door's row). The room behind the door goes on the other name table from hers. Her row: $4F when one room is on
; screen; with two, $4F names the top room after scrolling up and the lower one after scrolling down. Doors are in the
; middle of a room ($030D = $70 as she goes through), so she is in the lower room when the scroll is $80 or more;
; not from her name table bit, which her x wrapping in the door can change.
pvs:    BCC pv2                 ; C is still the scroll direction from the LSR above: up
        LDA $FC
        BEQ pv2
        DEC PY                  ; two rooms on screen after scrolling down: $4F named the lower room
pv2:    LDA $FC
        ASL A
        BCC pv1                 ; in the top room (or the only one)
        INC PY
        JSR PF                  ; in the lower room: the other name table from hers is the top one
pv1:    INX                     ; X was 0: plan as horizontal
        STX PA
        LDA $030E               ; which way: the door's side, from her x (as VerticalRoomCentered, $E21B,
        ASL A                   ;  decides it); C = the right-hand door
        JMP pq9
pq0:    TXA                     ; horizontal: by the way Samus moves, not by the last scroll, so that turning
        BNE pqh                 ;  back inside a room prepares the room she is now heading for
        LDA $FC                 ; vertical, two rooms on screen: by the scroll direction (C from the LSR)
        BNE pq9
        LDA $030D               ; one room on screen: the edge of the scrolling band ($65 up, $84 down) Samus
        CMP #$75                ;  is nearer; C = down. Above the middle but falling fast ($0308 >= 2 pixels a pass):
        BCS pq9                 ;  down, the room below is the one she reaches first. Falling slower, near the top of a
        LDA $0308               ;  jump: still up. A hit can throw her up again at once, with the top edge a pass or two
        BMI pq9                 ;  away, while the bottom one is 8 passes off when she gets to 2 pixels a pass
        CMP #$02
        JMP pq9
        .byte $EA,$EA,$EA       ; (unused: the size stays)
pqh:    LDA $51                 ; the screen only scrolls once she is past the middle band ($51 below $71 or from
        CMP #$8F                ;  $8F up: MoveSamusLeft/Right $E643/$E685), so the room on her side of it is the only
                                ;  one that can load next; a knockback can carry her that way at once, whichever way
                                ;  she moves (C = 1: right)
        BCS pq9
        CMP #$71
        BCC pq9
pqs:    LDA #$7F                ; her speed ($0309.$0313) keeps its sign while she slows after turning
        CMP $0309               ;  round; standing still: the way she faces
        BCC pq9                 ; moving left (C = 0)
        LDA $0309
        ORA $0313
        BNE pq9                 ; moving right (C = 1)
        LDA #$00
        CMP $4D                 ; C = facing right ($4D: 0 right, 1 left)
pq9:    LDA $FC,X
        STA PS
        BEQ pqz
        TXA                     ; vertical (X = 0): nothing to correct (C, the direction, is kept)
        BEQ pqy
; Two rooms side by side, moving against the last scroll: $50 still names the room on the far side from the one
; she heads into (ScrollLeft / ScrollRight, $E6A7 / $E6D2, step it once more when they reverse), so step it here.
        LDA $49
        BCS pqr
        LSR A
        BCC pqy                 ; last scrolled left: $50 is right
        DEC PX
        CLC
        BCC pqy
pqr:    LSR A
        BCS pqy                 ; last scrolled right
        INC PX
        SEC
pqy:    LDA PS
pqz:    BCS pp0
        JMP pm

pp0:    BEQ pp1
        JSR PF                  ; down or right with two rooms on screen: this name table
pp1:    INC PY,X
        JSR Try
        BCC plr
        LDX PA                  ; behind: two cells back (one if only one room is on screen)
        DEC PY,X
        DEC PY,X
        LDY PS                  ; (A is still what Try found ahead)
        BNE pp2
        JMP pr
pp2:    DEC PY,X
        JSR PF
        JMP Try
plr:    RTS

;@chunk PlanM
pm:     DEC PY,X                ; up or left
        JSR Try
        BCC pl9
        LDX PA
        INC PY,X
        INC PY,X
        LDY PS
        BEQ pr
        INC PY,X
        JSR PF
        JMP Try
pr:     CMP #$FF                ; one room on screen, so the same spare buffer: unless it holds the room
        BNE pl8                 ;  ahead already (A from Try: that room; $FF: no room ahead)
        JMP Try
pl8:    SEC
pl9:    RTS

;@chunk PF
PF:     LDA PN
        EOR #$01
        STA PN
        RTS

;@chunk Try_W
Try:    LDA PY                  ; both below 32: a cell of the map
        ORA PX
        CMP #$20
        BCS tf
        LDA PY
        LSR A
        LSR A
        LSR A
        ORA #$70
        STA tm+2
        LDA PY
        ASL A
        ASL A
        ASL A
        ASL A
        ASL A
        ORA PX
        TAY
tm:     LDA $7000,Y             ; the world map
        CMP #$FF
        BEQ tn
        LDX PN
        CMP TAG0,X
        BEQ tn
        STA $F9
        STX PDNT
        LDA #$FF
        STA TAG0,X
        INC $F8                 ; planned: $F8 0 -> 1, or $82 -> $83 if the planning was suspended and resumed
                                ;  (Idle takes any value but 0 and 2 as planned; the task then sets 0 or 2)
        CLC
        RTS
tf:     LDA #$FF                ; (outside the map: no room)
tn:     SEC                     ; A: the room if it is drawn already, else $FF
        RTS

;@chunk PStart
PStart: LDA #$00
        STA $F4                 ; (stays 0 if no object changes the attributes)
        STA $39
        LDX PDNT
        LDA $26,X
        EOR #$18
        STA $3A
        LDA $F9
        JSR FDp
        JMP AfterSel

;@chunk FX_W
; What a finished pre-draw leaves in zero page is kept per name table (X), in the order of ZD. The first seven
; are the drawer's working values ($F1-$F7), which the original leaves in $00, $01, $02, $03, $0E, $10, $11.
FX:     TXA
        BEQ fq1
        LDA #$11                ; FIN1 is 17 bytes after FIN0
fq1:    STA fqs+1
        LDY #$10
fq2:    LDX ZD,Y
        LDA $00,X
fqs:    STA FIN0,Y
        DEY
        BPL fq2
        RTS

;@chunk ZD
ZD:     .byte $F1,$F2,$F3,$F4,$F5,$F6,$F7,$33,$34,$35,$36,$37,$38,$39,$3A,$67,$68

;@chunk ZO_P
; Where the original leaves the drawer's seven working values ($F1-$F7).
ZO:     .byte $00,$01,$02,$03,$0E,$10,$11

;@chunk Irs
; Idle's first resume after a suspension (in the wait, not in the NMI's time): the handler's pushes above SS1
; (Y, X, A, its PHP) go to RY, RX, RA and SS1 moves up past them, so that the interrupt's own frame is right
; above it; $F8 = $82 says so. An NMI during this stacks below the frame (the main loop's stack is below it).
Irs:    LDX SS1
        LDA $0101,X
        STA RY
        LDA $0102,X
        STA RX
        LDA $0103,X
        STA RA
        INX
        INX
        INX
        INX
        STX SS1
        LDA #$82
        STA $F8
        JMP irn

;@chunk Susp
; NmiOut found D set (the NMI interrupted the pre-drawer) or $22 armed with D clear (Idle's resume path, from
; Arm to the RTI). The pre-drawer: suspend it. What the NMI and the handler pushed stays on the stack (Idle
; copies the registers out at the first resume: $F8 = 2 until then); the main loop goes on below it, from the
; wait's branch, without returning from the interrupt. The resume path: the frame parked there is untouched (an
; NMI in the path pushes below it), so it stays parked ($F8 = $82) and the pass starts, as for a suspension.
Susp:   PLA                     ; (NmiOut's return address)
        PLA
        TSX
        LDA $0104,X             ; the handler's own copy of the flags (its PHP): D as the NMI found it
        AND #$08
        BEQ sab
        STX SS1
        LDA #$02
        STA $F8
sst:    LDY #$01
        STY $1A
        ASL $22                 ; $80 -> 0: the pre-drawer is not running
        JMP id8                 ; CLD (the game's frame runs with D clear below the suspended frame), then the wait
sab:    LDX SS1
        TXS
        BNE sst                 ; (always: SS1 is at least $E0)

;@chunk PDone
; The pre-draw is complete (A = the end marker): keep what it leaves, mark the room as ready, and go back to
; the main loop. If an NMI suspends this, it is finished at the next wait.
PDone:  LDX PDNT
        STA MK0,X
        JSR FX
        LDX PDNT
        LDA $F9
        STA TAG0,X
        JMP idz                 ; D off, then $22 and $F8 (in that order: once an NMI can no longer suspend
                                ;  this, it is not marked suspended again), then the wait (asm/flip_fixed.asm)

;@chunk Hit
; The room asked for was pre-drawn into the buffer FlipF has just switched to: leave everything as the drawer
; would (zero page, A = the end marker, X = $FF, Y = 0), then go on to the enemies and doors.
Hit:    LDA #$FF
        STA TAG0,X
        LDA #$00
        STA $F8
        LDA MK0,X
        PHA
        TXA
        BEQ hi1
        LDX #$11                ; FIN1
hi1:    LDA FIN0+3,X            ; the attribute pointer: the game's own stays if the room does not change it
        BEQ hi2
        STA $03
        LDA FIN0+2,X
        STA $02
hi2:    LDA FIN0,X
        STA $00
        LDA FIN0+1,X
        STA $01
        LDA FIN0+4,X
        STA $0E
        LDA FIN0+5,X
        STA $10
        LDA FIN0+6,X
        STA $11
        LDA FIN0+7,X
        STA $33
        LDA FIN0+8,X
        STA $34
        LDA FIN0+9,X
        STA $35
        LDA FIN0+10,X
        STA $36
        LDA FIN0+11,X
        STA $37
        LDA FIN0+12,X
        STA $38
        LDA FIN0+13,X
        STA $39
        LDA FIN0+14,X
        STA $3A
        LDA FIN0+15,X
        STA $67
        LDA FIN0+16,X
        STA $68
        LDY #$00
        JMP dt3

;@chunk NmiOutJ $C109
        JSR NmiOut              ; was LDY #$01 / STY $1A (asm/flip_fixed.asm)
        NOP

