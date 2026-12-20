; Code in the area banks' unused blocks (never read by the game; see lib/stage2.py AREA_FREE), assembled per bank by
; lib/stage2.py area_code(): each bank gets the sections it lists, placed one after another from its block start, and
; its four 3-byte stubs at $AFF4 (in every area bank's unused bytes there):
;   $AFF4 mellow collision loop (scans.asm Ml)      -> MelC, or the original at $F03B
;   $AFF7 explosion-frame sprite loop (sprites.asm DrS) -> LSK, or LS
;   $AFFA / $AFFD sprite loops (sprites.asm Dr0)     -> L00K / L01K, or L00 / L01
; Sections: ;@mel (MelC), ;@fast (LSK, L00K, L01K), ;@umk (UmK, at $AF90: scans.asm's Um jumps there), ;@emk (EMK and
; the JMP over EnemyMove's entry at $8058).

;@mel
; CollisionDetection's mellow loop ($F03B-$F081), the same calls in the same order, except that a pair the inline test
; can reject skips $F149 (CollisionDetectionMellow_CheckWithObjectYSlot) and the reaction routine after it: both reaction
; routines ($F2B4, $F32A) begin with BCS to an RTS, so for a rejected pair they would only return.
; The test (Y = object slot; $07/$09/$0B = the mellow as $F19A left them) rejects only pairs $F149 rejects. $F1FA rejects
; when either axis is too far apart, Y tested first: an axis is plain (|difference| against the radius sum, 8-bit, the
; sums stored in $04/$05 as $F1D2 does) unless the two are on different nametables and that axis crosses the seam.
;   nametables: $0B = bit 0 of (mellow hi EOR $FF) from $F19A, $0A = bit 0 of ($030C,Y EOR $FF) made by $F149 now
;   same nametable: both axes plain; different, horizontal room ($49 & 2 <> 0): Y plain; different, vertical room: X plain
mcnj:   JMP mcn                 ; (in reach of the BEQs below)
MelC:   LDX #$18
mc1:    LDA $B0,X               ; mellow status
        BEQ mcnj
        CMP #$03
        BEQ mcnj
        .rom $F19A,10             ; GetMellowXSlotPosition ($F19A, $F17F) inline: $07/$09/$0B
        EOR $FF
        AND #$01
        STA $0B
        LDA $0300               ; IsSamusDead ($CE84) inline: status 7, 8 or $FF
        CMP #$07
        BEQ mcs
        CMP #$08
        BEQ mcs
        CMP #$FF
        BEQ mcs
        LDA $70                 ; Samus's invincibility timer
        BNE mcs
        LDY #$00
        LDA $030C,Y             ; (MelR inline) nametables: same <=> bit 0 of ($030C,Y EOR $FF EOR $0B) = 0
        EOR $FF
        EOR $0B
        LSR A
        BCC msy
        LDA $49
        AND #$02
        BEQ msx                 ; different, vertical room: X only
        LDA $0301,Y             ; different, horizontal room: Y only
        CLC
        ADC #$04
        STA $04
        LDA $07
        SEC
        SBC $030D,Y
        BCS msh
        EOR #$FF
        ADC #$01
msh:     CMP $04
        BCS mcs
        JMP msf
msy:     LDA $0301,Y             ; same nametable: Y, then X
        CLC
        ADC #$04
        STA $04
        LDA $07
        SEC
        SBC $030D,Y
        BCS ms1
        EOR #$FF
        ADC #$01
ms1:     CMP $04
        BCS mcs
msx:     LDA $0302,Y
        CLC
        ADC #$08
        STA $05
        LDA $09
        SEC
        SBC $030E,Y
        BCS ms2
        EOR #$FF
        ADC #$01
ms2:     CMP $05
        BCS mcs
msf:    .rom $F053,6
mcs:    LDY #$D0                ; Samus's projectiles $D0/$E0/$F0
mc2:    .rom $F05B,3
        BEQ mc3
        .rom $F060,14
        BNE mc3
mc4:
        LDA $030C,Y             ; (MelR inline) nametables: same <=> bit 0 of ($030C,Y EOR $FF EOR $0B) = 0
        EOR $FF
        EOR $0B
        LSR A
        BCC mpy
        LDA $49
        AND #$02
        BEQ mpx                 ; different, vertical room: X only
        LDA $0301,Y             ; different, horizontal room: Y only
        CLC
        ADC #$04
        STA $04
        LDA $07
        SEC
        SBC $030D,Y
        BCS mph
        EOR #$FF
        ADC #$01
mph:     CMP $04
        BCS mc3
        JMP mpf
mpy:     LDA $0301,Y             ; same nametable: Y, then X
        CLC
        ADC #$04
        STA $04
        LDA $07
        SEC
        SBC $030D,Y
        BCS mp1
        EOR #$FF
        ADC #$01
mp1:     CMP $04
        BCS mc3
mpx:     LDA $0302,Y
        CLC
        ADC #$08
        STA $05
        LDA $09
        SEC
        SBC $030E,Y
        BCS mp2
        EOR #$FF
        ADC #$01
mp2:     CMP $05
        BCS mc3
mpf:    JSR $F149
        JSR $F32A
mc3:    TYA                     ; Yplus16 ($F1EE)
        CLC
        ADC #$10
        TAY
        BNE mc2j
mcn:    TXA
        SEC
        SBC #$08
        TAX
        BPL mc1j
        JMP $F082               ; on to the door loop
mc2j:   JMP mc2
mc1j:   JMP mc1

;@fast
; LSK: sprites.asm's LS (the explosion-frame loop) with SpY/SpX inline. Entered as LS: X = OAM index, Y = 3, $00 frame,
; $02/$06 the y/x placement tables, $04 flips, $0A Ybase-1, $0B Xbase, $0F attributes. Writes what LS writes, in the same
; order: the OAM entries, $11 = each sprite's entry (SpY/SpX store it), $5B at the end; control bytes go to Ctl as in LS.
; Same flags at the end. An explosion placement byte ($8x) is worked out with the original's instructions (SpY/SpX):
; y: $E04B[$E049[(p AND $0E)/2] + c] + the y byte six entries on; x: +-(2c) (sign from bit 0) + the x byte six entries
; on; c = the explosion counter ($65 when Samus explodes ($55 <> 0), else $0406 of enemy slot $4B). Then the flip, as
; for a plain byte.
; (control bytes first, in reach of the loop's BCS)
kc:     CMP #$FF                ; end of frame
        BEQ ke
        JSR CTL_ADDR
        JMP LSK
ke:     STX $5B
        JMP $DF2D
LSK:    LDA ($00),Y
        CMP #$FC
        BCS kc
        STA $0201,X
        LDA $0F
        STA $0202,X
        STY $11
        LDA ($02),Y             ; --- y
        AND #$F0
        CMP #$80
        BEQ ye
        LDA ($02),Y
        BIT $04
        BMI yn
        CLC
ya:     ADC $0A
        STA $0200,X
        JMP xs
yn:     EOR #$FF
        SEC
        ADC #$F8
        CLC
        JMP ya
ye:     LDA ($02),Y
        .rom $DF7C,16             ; C = 0
        JMP ye2
ye1:    ADC $65
ye2:    .rom $DF91,5              ; as Sp6
        LDA $11
        CLC
        ADC #$06
        TAY
        PLA
        ADC ($02),Y
        LDY $11
        BIT $04
        BMI yn
        CLC
        JMP ya
xs:     LDA ($06),Y             ; --- x
        AND #$F0
        CMP #$80
        BEQ xe
        LDA ($06),Y
        BIT $04
        BVS xn
        CLC
xa:     ADC $0B
        STA $0203,X
        INY
        INX
        INX
        INX
        INX
        JMP LSK
xn:     EOR #$FF
        SEC
        ADC #$F8
        CLC
        JMP xa
xe:     LDA ($06),Y
        LSR A
        PHP
        .rom $DFB8,11
xe1:    ASL A
        PLP
        BCS xe2
        EOR #$FF
        ADC #$01
xe2:    PHA                     ; as Sp6
        LDA $11
        CLC
        ADC #$06
        TAY
        PLA
        ADC ($06),Y
        LDY $11
        BIT $04
        BVS xn
        CLC
        JMP xa

; L00K / L01K: sprites.asm's L00 / L01 with Ctl's $FD (new attribute byte) inline; other control bytes go to Ctl as
; before. Entered as L00 / L01 (X = OAM index, Y = entry, $00 frame, $02/$06 the y/x placement tables, $0A Ybase-1, $0B
; Xbase or Xbase-8, $0F attributes). The same writes in the same order; the $FD case is Ctl's own instructions.
; (control bytes first, in reach of the loops' BCS)
k0c:    CMP #$FD
        BNE k0o
        INY                     ; Ctl's $FD: new attribute byte
        LDA $6B
        BMI f0o
        LDA ($00),Y
        STA $05
        JMP f0a
f0o:   AND #$7F                ; object attributes override (as $E038)
        STA $05
        LDA ($00),Y
        AND #$C0
        ORA $05
        STA $05
f0a:   DEY
        .rom $DEFC,8              ; WriteSpriteRAM+$16
        STA $0F
        LDA #$02
        .rom $C2A9,5              ; frame bytes without a placement: move the frame pointer
        BCC L00K
        INC $01
        JMP L00K
k0o:    CMP #$FF                ; end of frame
        BEQ k0e
        JSR CTL_ADDR
        JMP L00K
k0e:    STX $5B
        JMP $DF2D
L00K:   LDA ($00),Y
        CMP #$FC
        BCS k0c
        STA $0201,X
        LDA ($02),Y
        ADC $0A
        STA $0200,X
        LDA ($06),Y
        CLC
        ADC $0B
        STA $0203,X
        LDA $0F
        STA $0202,X
        INY
        INX
        INX
        INX
        INX
        JMP L00K
k1c:    CMP #$FD
        BNE k1o
        INY                     ; Ctl's $FD: new attribute byte
        LDA $6B
        BMI f1o
        LDA ($00),Y
        STA $05
        JMP f1a
f1o:   AND #$7F                ; object attributes override (as $E038)
        STA $05
        LDA ($00),Y
        AND #$C0
        ORA $05
        STA $05
f1a:   DEY
        .rom $DEFC,8              ; WriteSpriteRAM+$16
        STA $0F
        LDA #$02
        .rom $C2A9,5              ; frame bytes without a placement: move the frame pointer
        BCC L01K
        INC $01
        JMP L01K
k1o:    CMP #$FF
        BEQ k1e
        JSR CTL_ADDR
        JMP L01K
k1e:    STX $5B
        JMP $DF2D
L01K:   LDA ($00),Y
        CMP #$FC
        BCS k1c
        STA $0201,X
        LDA ($02),Y
        ADC $0A
        STA $0200,X
        LDA $0B
        SEC
        SBC ($06),Y
        STA $0203,X
        LDA $0F
        STA $0202,X
        INY
        INX
        INX
        INX
        INX
        JMP L01K

;@umk
; UmK: UpdateAllMellows ($FC65), reached through scans.asm's Um. The same work, with UpdateMellow's JumpEngine dispatch
; ($FC98: status 0 ExitSub, 1 $FCA5, 2 $FCB1, 3 $FCBA) made directly; any other status goes through $FC98 as before.
; JumpEngine's scratch ($0C/$0D) and its X/Y save bytes ($69/$6A) are not written; the targets begin with JSR or LDA, so
; A and the flags it would hand them are not read.
UmK:    LDA $6BE4
        BEQ um9
        .rom $FC6A,10
        BNE umr
        .rom $FC76,11
um1:    PHA
        TAX
        LDA $B0,X
        BEQ um3                 ; 0: ExitSub
        CMP #$01
        BNE um2
        JSR $FCA5               ; 1: resting
        JMP um3
um2:    CMP #$02
        BNE um4
        JSR $FCB1               ; 2: active
        JMP um3
um4:    CMP #$03
        BNE um5
        JSR $FCBA               ; 3: explode
        JMP um3
um5:    .rom $FC83,3              ; anything else: as the original
um3:    .rom $FC86,12
        BPL um1
um9:    RTS
umr:    JMP $FA18               ; RemoveEnemy
UmkEnd:

;@emk
; EMK: EnemyMove ($8058, the area banks' shared code), reached by a JMP over its first instruction. The same loops; a
; pixel whose move is plain is made here (up, down and left also in batches; right one at a time), any other pixel goes to the original one-pixel routine and its follow-up
; (EnemyIfMoveFailed*), as before. Plain = not at a block boundary (no BG check) and not at the screen-edge values
; where the original checks the scroll and the nametable; the test is made before anything is written. A plain move
; does what the original's does: $00 = 1, the coordinate, $6B01 (by direction and bit 7 of $0405), C = 1, and leaves
; A, X ($4B) and Y as the original's success path and EnemyIfMoveFailed* (LDX $4B, BCS) leave them.
emr0:   RTS                     ; (in reach of the first branches)
EMK:    LDX $4B
        LDA $0405,X
        ASL A
        BMI emr0
        LDA $6AF4,X
        CMP #$02
        BNE emr0
        JSR $8244               ; EnemyGetDeltaY
        LDA $00
        BMI eu0
        JMP eu9                 ; (flags kept for eu9's BEQ)
eu0:
        JSR $C3D4               ; TwosComplement
        STA $66
eu1:    LDX $4B                 ; --- up. Count n plain pixels ($00, a scratch byte every move rewrites), move n-1 here
        LDA $66                 ; one pixel left: no batch
        CMP #$02
        BCS eu1gb
        JMP eu1p
eu1gb:
        .rom 1:$83F7,9            ; at once and the last one below, which checks it again and leaves A/X/Y/flags as the; original's last pixel. Plain while (y-k - rY) AND 7 <> 0, y-k <> 0 and y-k-1 <> rY.
        BEQ eusj                ; at a block boundary now: the original
        CMP $66
        BCC eb1
        LDA $66
eb1:    STA $00                 ; n = min(distance to the boundary, pixels left)
        LDY $0400,X
        BEQ eusj
        CPY $00
        BCS eb2
        STY $00                 ; n <= y
eb2:    TYA
        SEC
        SBC $6AF5,X
        BCC eb3                 ; y < rY or y = rY: the new values never meet rY
        BEQ eb3
        SBC #$01                ; y - rY - 1
        BEQ eu1p
        CMP $00
        BCS eb3
        STA $00
eb3:    DEC $00
        BEQ eu1p
        LDA $0400,X
        SEC
        SBC $00
        STA $0400,X
        LDA $0405,X
        BMI eb4
        LDA $6B01,X
        CLC
        ADC $00
        STA $6B01,X
eb4:    LDA $66
        SEC
        SBC $00
        STA $66
eu1p:   .rom 1:$83F7,9            ; one pixel
        BEQ eus
        LDY $0400,X
        BEQ eus
        DEY
        TYA
        CMP $6AF5,X
        BEQ eus
        STA $0400,X
        LDA #$01
        STA $00
        .rom 1:$8441,8
eu2:    SEC
        DEC $66
        BEQ lb1
        JMP eu1
lb1:
        BEQ eu9
eusj:
eus:    .rom 1:$8073,8            ; EnemyMoveOnePixelUp; EnemyIfMoveFailedUp
        BEQ lb2
        JMP eu1
lb2:
eu9:
        BNE lj101
        JMP ed9
lj101:
        STA $66
ed1:    LDX $4B                 ; --- down: as up. Plain while (y+k + rY) AND 7 <> 0, y+k <> $EF and y+k+1 + rY <> $EF.
        LDA $66                 ; one pixel left: no batch
        CMP #$02
        BCS ed1gb
        JMP ed1p
ed1gb:
        .rom 1:$844D,9
        BNE lj102
        JMP edsj
lj102:
        STA $00
        LDA #$08
        SEC
        SBC $00
        CMP $66
        BCC fb1
        LDA $66
fb1:    STA $00                 ; n = min(distance to the boundary, pixels left)
        LDA $0400,X
        CMP #$EF
        BCS ed1pj
        LDA #$EF
        SEC
        SBC $0400,X
        CMP $00
        BCS fb2
        STA $00                 ; n <= $EF - y
fb2:    LDA $0400,X
        CLC
        ADC $6AF5,X             ; s = y + rY
        EOR #$FF
        SEC
        ADC #$EF                ; $EF - s
        BEQ fb3
        SEC
        SBC #$01
        BEQ ed1pj
        CMP $00
        BCS fb3
        STA $00
fb3:    DEC $00
        BEQ ed1pj
        LDA $0400,X
        CLC
        ADC $00
        STA $0400,X
        LDA $0405,X
        BMI fb4
        LDA $6B01,X
        SEC
        SBC $00
        STA $6B01,X
fb4:    LDA $66
        SEC
        SBC $00
        STA $66
ed1pj:  JMP ed1p
ed1p:   .rom 1:$844D,9            ; one pixel
        BEQ eds
        LDY $0400,X
        CPY #$EF
        BEQ eds
        INY
        TYA
        CLC
        ADC $6AF5,X
        CMP #$EF
        BEQ eds
        TYA
        STA $0400,X
        LDA #$01
        STA $00
        .rom 1:$849D,8
ed2:    SEC
        DEC $66
        BEQ lb3
        JMP ed1
lb3:
        BNE lj1
        JMP ed9
lj1:
edsj:
eds:    .rom 1:$8081,8            ; EnemyMoveOnePixelDown; EnemyIfMoveFailedDown
        BEQ lb4
        JMP ed1
lb4:
ed9:    JSR $8318               ; EnemyGetDeltaX
        LDA $00
        BMI lj103
        JMP el9
lj103:
        JSR $C3D4
        STA $66
el1:    LDX $4B                 ; --- left: as up, on x / rX; $6B01 goes up when bit 7 of $0405 is set.
        LDA $66                 ; one pixel left: no batch
        CMP #$02
        BCS el1gb
        JMP el1p
el1gb:
        .rom 1:$84A9,9
        BEQ elsj2
        CMP $66
        BCC gb1
        LDA $66
gb1:    STA $00
        LDY $0401,X
        BEQ elsj2
        CPY $00
        BCS gb2
        STY $00
gb2:    TYA
        SEC
        SBC $6AF6,X
        BCC gb3
        BEQ gb3
        SBC #$01
        BEQ el1p
        CMP $00
        BCS gb3
        STA $00
gb3:    DEC $00
        BEQ el1p
        LDA $0401,X
        SEC
        SBC $00
        STA $0401,X
        LDA $0405,X
        BPL gb4
        LDA $6B01,X
        CLC
        ADC $00
        STA $6B01,X
gb4:    LDA $66
        SEC
        SBC $00
        STA $66
        JMP el1p
elsj2:  JMP els
el1p:   .rom 1:$84A9,9            ; one pixel
        BEQ els
        LDY $0401,X
        BEQ els
        DEY                     ; x-1 without touching V or C (Y ends as the original's: the old x)
        TYA
        INY
        CMP $6AF6,X
        BEQ els
        DEC $0401,X
        LDA #$01
        STA $00
        .rom 1:$84F4,8
el2:    SEC
        DEC $66
        BEQ lb5
        JMP el1
lb5:
        BEQ el9
elsj:
els:    .rom 1:$8097,8            ; EnemyMoveOnePixelLeft; EnemyIfMoveFailedLeft
        BEQ lb6
        JMP el1
lb6:
el9:    BEQ emr
        STA $66
er1:    .rom 1:$84FE,11           ; --- right: one pixel at a time. Plain while (x + rX) AND 7 <> 0, x <> $FF (no wrap); and x+1 + rX <> $FF.
        BEQ ers
        LDA $0401,X
        CMP #$FF
        BEQ ers
        CLC
        ADC #$01
        CLC
        ADC $6AF6,X             ; (V as the original's ADC of the new x)
        CMP #$FF
        BEQ ers
        INC $0401,X
        LDY #$01                ; $00 = 1, Y = 0 as the original leaves them
        STY $00
        DEY
        .rom 1:$8550,8
er2:    SEC
        DEC $66
        BNE er1
        BEQ emr
ers:    .rom 1:$80A5,8            ; EnemyMoveOnePixelRight; EnemyIfMoveFailedRight
        BNE er1
emr:    RTS

EmkEnd:
        .org $8058
        JMP EMK                 ; EnemyMove: was LDX $4B / LDA $0405,X

;@snd
; SEK: the sound engine's four chains (SoundEngine $B3CA-$B3D5: JSR $B31B, $B34B, $B33D, $BC36), with each
; chain step whose flags are 0 skipped instead of dispatched. A step with flags 0 only runs GetSoundRoutine ($B4BD)
; with A = 0 (it stores $064D = 0, $065C and the default pointer $E2/$E3, all rewritten by the next GetSoundRoutine
; before anything reads them, and the music steps after these always run it) and goes on to its table's default: the
; next step, or back to SoundEngine. A step with flags set goes to the original routine, which does all it did before.
; The music steps are skipped only together, and then their stores are made here, so everything they leave is the same.
; The one reader in between: the multi step runs FindMusicInitIndex ($BC53, reads $064D) and MusicInitIndexAdd8
; ($BC64) after its GetSoundRoutine, so a skipped multi step stores $064D = 0 and runs both.
SEK:    LDA $0680               ; noise init
        BEQ sk1
        JSR $B31B
        JMP sk2
sk1:    LDA $0688               ; noise continue
        BEQ sk2
        JSR $B322
sk2:    LDA $0684               ; multi init
        BEQ sk3
        JSR $B34B
        JMP sk6
sk3:    STA $064D               ; (A = 0) as its GetSoundRoutine; then FindMusicInitIndex ($065E = $FF: $064D is 0) and
        LDA #$07                ; MusicInitIndexAdd8 ($065E + 8)
        STA $065E
        LDA $068C               ; multi continue
        BEQ sk4
        JSR $B35C
        JMP sk6
sk4:    LDA $0681               ; SQ1 init (the multi continue step's default)
        BEQ sk5
        JSR $B329
        JMP sk6
sk5:    LDA $0689               ; SQ1 continue
        BEQ sk6
        JSR $B330
sk6:    LDA $0683               ; triangle init
        BEQ sk7
        JSR $B33D
        JMP sk8
sk7:    LDA $068B               ; triangle continue
        BEQ sk8
        JSR $B344
sk8:    LDA $065D               ; music loop (RunMusicLoopRoutine $BC36)
        BEQ sk9
        JMP $BC36
sk9:    LDA $0685               ; music init (RunMusicInitRoutine $BC3D, the loop step's default)
        BEQ sk10
        JMP $BC3D
sk10:   STA $064D               ; neither: what the two GetSoundRoutine / FindMusicInitIndex pairs leave (A = 0):
        STA $065C               ; $064D = 0, $065C = 0 (the table's byte), $E2/$E3 = ContinueMusic, $065E = $FF
        LDA #$4B
        STA $E2
        LDA #$BC
        STA $E3
        LDA #$FF
        STA $065E
        JMP $BC4B               ; ContinueMusic

SndEnd:
        .org $B3CA
        JSR SEK                 ; SoundEngine: was JSR $B31B / $B34B / $B33D / $BC36
        JMP $B3D6               ; on to ClearInitFlags

;@gdy
; GDY / GDX: EnemyGetDeltaY / EnemyGetDeltaX for Tourian, called straight from EnemyMove. Tourian's only moving enemies
; are Metroids, which use acceleration ($977B entry bit 6), so the originals always go LoadTableAt977B -> BPL -> JMP to
; the acceleration routine; these are the acceleration routines ($833F, $8395) without that detour, with the same
; results: the speeds, sub-pixels, $00 = delta, Y, and for GDX $01-$04 as the original leaves them.
GDY:    .rom 1:$833F,24           ; = $833F
gy1:    .rom 1:$8357,7
gy2:    .rom 1:$835E,24
gy4:    .rom 1:$8376,13
gy5:    .rom 1:$8383,18
GdyEnd:

;@gdx
GDX:    LDA #$00                ; = $8395. $00 = 0 is not stored: nothing reads it before the STA $00 below (the clamp
        .rom 1:$8399,29           ; stores the 0 directly)
gx1:    .rom 1:$83B6,7
        BPL gxp
        .rom 1:$83BF,14           ; negative speed: $04 / Y = |speed|, $00/$01 negated (NegateTemp00Temp01: 0 / $F2)
        LDA #$F2
        STA $01
        CPY #$0E                ; (the original: CMP $02 with $02 = 0 sets C, then Y - $0E)
        BCC gx5
        LDA #$00
        STA $0407,X
        LDA #$F2
        STA $0403,X
        BCS gx5
gxp:    CPY #$0E
        BCC gx5
        LDA #$00
        STA $0407,X
        LDA #$0E
        .rom 1:$83E0,3
gx5:    .rom 1:$83E3,18
GdxEnd:

;@emt
; EMT: EnemyMove for Tourian, in place of the original ($8058-$80AF). The same four loops, with GDY / GDX for the deltas
; and MVB to move a run of plain pixels at once; a pixel MVB declines goes through the original one-pixel routine and
; its follow-up (EnemyIfMoveFailed*), as before.
EMT:    LDX $4B
        LDA $0405,X
        ASL A
        BMI et9
        LDA $6AF4,X
        CMP #$02
        BNE et9
        JSR GDY
        LDA $00
        BPL et2
        JSR $C3D4               ; TwosComplement
        STA $66
et1:    LDY $4B                 ; --- up
        LDA #$00
        JSR MVB
        BCS et1n
        .rom 1:$8073,8            ; EnemyMoveOnePixelUp; EnemyIfMoveFailedUp
et1n:   BNE et1
et2:    BEQ et4
        STA $66
et3:    LDY $4B                 ; --- down
        LDA #$EF
        JSR MVB
        BCS et3n
        .rom 1:$8081,8            ; EnemyMoveOnePixelDown; EnemyIfMoveFailedDown
et3n:   BNE et3
et4:    JMP ETH
et9:    JMP MDQ
EmtEnd:

;@eth
ETH:    JSR GDX
        LDA $00
        BPL eh2
        JSR $C3D4
        STA $66
eh1:    LDY $4B                 ; --- left
        INY
        LDA #$00
        JSR MVB
        BCS eh1n
        .rom 1:$8097,8            ; EnemyMoveOnePixelLeft; EnemyIfMoveFailedLeft
eh1n:   BNE eh1
eh2:    BEQ eh9
        STA $66
eh3:    LDY $4B                 ; --- right
        INY
        LDA #$FF
        JSR MVB
        BCS eh3n
        .rom 1:$80A5,8            ; EnemyMoveOnePixelRight; EnemyIfMoveFailedRight
eh3n:   BNE eh3
eh9:    JMP MDQ
EthEnd:

;@mvb
; MVB: move a run of plain pixels. Y = the coordinate's index ($4B, or $4B+1 for x), A = 0 (up / left) or the screen
; edge (down: $EF, right: $FF), X = $4B. A pixel move is plain (the original's one-pixel routine does only: coordinate
; one step, $00 = 1, $6B01 one step, C = 1) when it starts off a block boundary and away from the screen-edge cases. In
; c' = distance toward the edge (up/left: c; down/right: edge - c) the original's tests for the k-th pixel of the run
; are: c'-k <> 0, c'-k-1 <> r, and (c'-k-r) AND 7 <> 0 (up/left) or (c'-k-r+1) AND 7 <> 0 (down/right). So pixels
; k = 0 .. n-1 are all plain for n = min(c', d, B, pixels left), d = c'-1-r and B = (d+1) AND 7 or (d+2) AND 7 (all
; unsigned; any of them 0: the first pixel is not plain). They are moved at once: the coordinate by n, $6B01 by n as
; each pixel would (up: +1 when bit 7 of $0405 is clear, down: -1 when clear, left: +1 when set, right: -1 when set),
; $66 by -n, $00 = 1. Returns C = 1 and Z from $66; or C = 0 (nothing written but $00) for one original pixel.
MVB:    STA $00                 ; the usual case: c' >= 8 and d >= 8, so n = min(B, pixels left), no stack minimums
        LDA $0400,Y
        BIT $00
        BPL mf1
        EOR #$FF
        SEC
        ADC $00                 ; edge - c
mf1:    CMP #$08
        BCC mve
        CLC
        SBC $6AF5,Y             ; d = c' - 1 - r
        CMP #$08
        BCC mve
        ADC #$00                ; d + 1 (C = 1)
        BIT $00
        BPL mf2
        CLC
        ADC #$01                ; down / right: d + 2
mf2:    AND #$07
        BEQ mfx                 ; B = 0: a block boundary
mf3:    CMP $66
        BCC mf4
        LDA $66                 ; n = min(B, pixels left)
mf4:    JMP mv5n
mfx:    TYA                     ; (as MVX, with c', d >= 8: through it means n = min(8, pixels left))
        PHA
        LDX $00
        BNE mf7                 ; down / right
        LSR A
        BCS mf5
        JSR OPU
        JMP mf6
mf5:    JSR OPL
        JMP mf6
mf7:    JSR OPB
mf6:    TAX
        PLA
        TAY
        TXA
        BNE mvs
        LDA #$08
        BNE mf3
mve:    LDA $00                 ; near an edge: the exact minimums (MVBE)
MVBE:   STA $00
        LDA $0400,Y
        BIT $00
        BPL mv1
        EOR #$FF
        SEC
        ADC $00                 ; edge - c
mv1:    CMP #$00                ; (Z from c'; BIT left Z from the direction)
        BEQ mvs                 ; c' = 0
        PHA                     ; c'
        CLC
        SBC $6AF5,Y             ; d = c' - 1 - r
        BEQ mvs1                ; d = 0
        PHA                     ; d
        CLC
        ADC #$01                ; d + 1
        BIT $00
        BPL mv2
        CLC
        ADC #$01                ; down / right: d + 2
mv2:    AND #$07
        BNE mv2b
        JMP MVX                 ; B = 0: a block boundary (up / left: maybe through it, MVX)
mv2b:
        TSX
        CMP $0101,X
        BCC mv3
        LDA $0101,X             ; min(B, d)
mv3:    CMP $0102,X
        BCC mv4
        LDA $0102,X             ; min(.., c')
mv4:    CMP $66
        BCC mv5
        LDA $66                 ; n = min(.., pixels left)
mv5:    INX
        INX
        TXS                     ; drop c' and d
mv5n:   TAX                     ; n
        EOR #$FF
        SEC
        ADC $66
        STA $66                 ; pixels left - n (C = 1)
        TXA
        BIT $00
        BMI mv6
        EOR #$FF
        ADC #$00                ; up / left: -n
mv6:    STA $00                 ; s = the coordinate's change
        CLC
        ADC $0400,Y
        STA $0400,Y
        JMP MVT
mvs2:   PLA
mvs1:   PLA
mvs:    CLC
        RTS
; MVX: MVB at a block boundary. The original's pixel there runs EnemyCheckMove* and, when every tile it tests is open,
; then does what a plain pixel does: so when OPU / OPL / OPD / OPR say open, the run goes through the boundary and on to
; the next one, 8 pixels (n = min(8, d, c', pixels left)); else that one pixel goes to the original.
MVX:    TYA
        PHA
        LDX $00
        BNE mx3                 ; down / right
        LSR A
        BCS mx1
        JSR OPU
        JMP mx2
mx1:    JSR OPL
        JMP mx2
mx3:    JSR OPB
mx2:    TAX                     ; 0: open
        PLA
        TAY
        TXA
        BNE mvs2
        LDA #$08
        JMP mv2b
; OPB: the open test for the edge MVB moves toward (Y = $4B or $4B+1, $00 = 0 up / left, else down / right): OPU, OPL,
; OPD or OPR. A = 0 open.
OPB:    TYA
        LSR A                   ; C = 1: x
        LDA $00
        BCS ob1
        BNE ob0
        JMP OPU
ob0:    JMP OPD
ob1:    BNE ob2
        JMP OPL
ob2:    JMP OPR
MvbEnd:

;@mvt
MVT:    LDX $4B
        TYA                     ; slot ($00-$50) + 1 for x
        ROR A
        ROR A                   ; bit 7 = 1 for x
        EOR $0405,X
        BMI mt6                 ; $6B01 moves when bit 7 of $0405 = (x ? 1 : 0)
        LDA $6B01,X
        SEC
        SBC $00
        STA $6B01,X
mt6:    LDA #$01
        STA $00
        LDA $66
        SEC
        RTS
MvtEnd:

;@hta
; HTA: CheckWithObjectYSlot ($F140) for a pair FastHit passes (X = enemy, Y = object, $07/$09/$0B the enemy's position
; from $F152), in Tourian: FastHit's exits to $F140 for a pair on one name table and, in a horizontal room, across the
; seam jump through the vector at $8D5E (here in bank 3, $F140 in the other area banks; a vertical room's seam pairs
; still go to $F140 from VFast), and SXT (Samus against frozen enemies across the seam) calls it. dy is plain there and
; dx = 256 * ($0B - $0A) + $09 - $08. It rejects early: |dy| against the y radius sum, then dx; C = 1 for a pair that is
; not a hit, as $F140 (whose scratch it does not all write: nothing reads it). A hit's results, as $F140 leaves them:
; $04/$05 = the radius sums, $06/$08/$0A = the object's position ($F186), $03 = $49 AND 2, $00 = $0F = |dx|,
; $11 = |dy|, $01 = 0, $10 = 4 + 2 (dy < 0) + 1 (dx < 0), A = |dx|, C = 0, N/Z from CMP $05, V = 0 (the last SBC
; $F140 runs, 0/1 - 0/1 - borrow or its negation's high byte, never overflows); X, Y kept. A radius sum over 255: $F140.
HTA:    LDA $6AF5,X
        CLC
        ADC $0301,Y
        BCS htf
        STA $04
        LDA #$04
        STA $10
        LDA $07
        SEC
        SBC $030D,Y
        BCS hh1
        EOR #$FF
        ADC #$01
        INC $10
        INC $10
hh1:    STA $11                 ; |dy|
        CMP $04
        BCS hmiss
        LDA $6AF6,X
        CLC
        ADC $0302,Y
        BCS htf
        STA $05
        .rom $F190,9
        LDA $09
        SEC
        SBC $030E,Y
        STA $00                 ; dx, low byte
        LDA $0B
        SBC $0A                 ; dx, high byte
        BEQ hh2
        CMP #$FF
        BNE hmiss               ; |dx| >= 256
        LDA #$00
        SEC
        SBC $00
        BEQ hmiss               ; dx = -256
        STA $00
        INC $10
hh2:    LDA $00
        CMP $05
        BCS hmiss
        STA $0F
        .rom $F186,10
        LDA $49
        AND #$02
        STA $03
        LDA #$00
        STA $01
        LDA $0F
        CMP $05
        CLV
        RTS
hmiss:  SEC
        RTS
htf:    JMP $F140
HtaEnd:

;@mdr
; MDR-MDE: the Metroids' sprite drawing in Tourian, in place of L00 (the no-flip sprite loop; the area stub at $AFFA
; comes here in bank 3). Frames EnFrame_Metroid0/1 ($A5D7 / $A5E4) are nine sprites on EnPlace2's 3x3 grid (dy, dx in
; $F4, $FC, $04), tiles first + 0, 1, 2, $10, $11, $12, $20, $21, $22 (lib/stage2.py checks the frame and placement
; bytes). L00 writes, for sprite k: y = dy + $0A, tile, attribute $0F, x = dx + $0B at $0200 + X + 4k; then X + 36 to
; $5B and JMP $DF2D with A = $FF, Y = $0C, C = Z = 1, N = 0, V from its last ADC (dx $04 + $0B). These write the same. Any other frame, or X > $DB
; (where L00's X would wrap), goes to L00.
MDR0:   LDA $01
        CMP #$A5
        BNE mdg
        LDA $00
        CMP #$D7
        BEQ md0
        CMP #$E4
        BNE mdg
md0:    CPX #$DC
        BCS mdg
        JMP MDA
mdg:    JMP L00_ADDR
MDB:    LDA $0A                 ; y: rows of three
        CLC
        ADC #$F4
        STA $0200,X
        STA $0204,X
        STA $0208,X
        CLC
        ADC #$08
        STA $020C,X
        STA $0210,X
        STA $0214,X
        CLC
        ADC #$08
        STA $0218,X
        STA $021C,X
        STA $0220,X
        JMP MDC
MDE:    TXA                     ; the end, as L00's
        CLC
        ADC #$24
        TAX
        STX $5B
        LDA #$04                ; V as L00's last ADC leaves it: the last sprite's x, dx $04 + $0B
        CLC
        ADC $0B
        LDY #$0C
        LDA #$FF
        CMP #$FF                ; (CMP keeps V)
        JMP $DF2D
MdrEnd:

;@mdt
MDT:    LDA $0F                 ; attributes
        STA $0202,X
        STA $0206,X
        STA $020A,X
        STA $020E,X
        STA $0212,X
        STA $0216,X
        STA $021A,X
        STA $021E,X
        STA $0222,X
        JMP MDB
MDC:    LDA $0B                 ; x: columns of three
        CLC
        ADC #$F4
        STA $0203,X
        STA $020F,X
        STA $021B,X
        CLC
        ADC #$08
        STA $0207,X
        STA $0213,X
        STA $021F,X
        CLC
        ADC #$08
        STA $020B,X
        STA $0217,X
        STA $0223,X
        JMP MDE
MdtEnd:

;@mda
MDA:    LDA ($00),Y             ; Y = 3: the first tile
        CLC
        STA $0201,X
        ADC #$01
        STA $0205,X
        ADC #$01
        STA $0209,X
        ADC #$0E
        STA $020D,X
        ADC #$01
        STA $0211,X
        ADC #$01
        STA $0215,X
        ADC #$0E
        STA $0219,X
        ADC #$01
        STA $021D,X
        ADC #$01
        STA $0221,X
        JMP MDT
MdaEnd:

;@mdf
; MDQ / MDF: EnemyMove's end (EMT and ETH come here instead of RTS) and, for a Metroid in Tourian, the rest of
; UpdateEnemy's $F416-$F42A and DrawEnemy ($DD8B) in one go. When EnemyMove was called from $F413 (its only caller; the
; return address is checked) for an enemy with status not 0 on animation 3 or 4 = EnFrame_Metroid0/1 ($A5D7 / $A5E4:
; header $32, radii $0C/$0C, nine tiles on placement 2's 3x3 grid; lib/stage2.py checks these, PalT[3], the
; placement offset and the bytes at $F410-$F42F), with $6B bit 4 clear: $F418-$F423 ($6B = $A3 for a flashing enemy),
; then what EnS, the header decode, EnR, Dr0 and MDR do for the frame, with the same results: $00-$0B, $0E-$11,
; $6AF5,X / $6AF6,X, $0405,X bit 1 (from $DFDF), the 36 OAM bytes, $5B, $6B = 0, the registers and flags at the RTS.
; The return address becomes $F42C, as JSR $DD8B would leave it (same stack bytes), so that RTS goes to $F42D.
; Anything else returns to $F416 as before (where $F418-$F423 do nothing more if $6B was set here).
mqr:    RTS
MDQ:    LDX $4B
        LDA $6AF7,X             ; animation 3 or 4 (Tourian's ($41) table at $A42C: the two Metroid frames)
        CMP #$05
        BCS mqr
        CMP #$03
        BCC mqr
        TSX                     ; called from $F413?
        LDA $0102,X
        CMP #$F4
        BNE mqr
        LDA $0101,X
        CMP #$15
        BNE mqr
        LDX $4B
        LDA $6AF4,X             ; $F425: status 0, no drawing
        BEQ mqr
        LDA $6AF7,X
        ASL A
        TAY
        INY
        LDA ($41),Y
        CMP #$A5
        BNE mqr
        DEY
        LDA ($41),Y
        CMP #$D7
        BEQ mq0
        CMP #$E4
        BNE mqr
mq0:    TAY
        .rom $F418,13             ; $F418-$F423
mq1:    LDA $6B
        AND #$10                ; horizontal flip: the generic path (L01)
        BNE mqr
        TSX                     ; return to $F42D, as from JSR $DD8B at $F42A
        LDA #$2C
        STA $0101,X
        LDX $4B
        STY $00
        LDA #$A5
        STA $01
        LDA $6B
        BPL mz2
        AND #$7F                ; object attributes override the frame's: ($6B & $7F) | (header $32 & $C0)
        BPL mz3                 ; (always)
mz2:    LDA #PALT3              ; PalT[header >> 4]
mz3:    STA $05
        LDA #$32                ; the header (flip bits: none)
        STA $04
        LDY #$04                ; placement 2's pointer
        .rom $DDD9,9
        STY $11                 ; place index * 2 + 1 = 5
        .rom $DDB0,15
        LDA #$0C                ; radius Y, radius X
        STA $6AF5,X
        STA $6AF6,X
        STA $09
        LDA #$00                ; ReduceYRadius: $0C - $10 < 0
        STA $08
        JSR $DFDF               ; on screen? X = 1/0, $10/$0E = screen Y/X
        LDY $4B
        LDA $0405,Y
        AND #$FD
        DEX
        BEQ mzn
        STA $0405,Y             ; off screen: as EnOff
        JMP $DF2D
mzn:    ORA #$02
        STA $0405,Y
        LDA #NE3                ; x placements = y placements + N
        CLC
        ADC $02
        STA $06
        LDA $03
        ADC #$00
        STA $07
        LDA $10
        ADC #$FF                ; Ybase-1 (C = 0)
        STA $0A
        LDA $0E
        STA $0B
        LDA $05                 ; (($6B << 2) & $40) ^ $05, $6B bit 4 clear
        STA $0F
        LDX $5B
        LDY #$03
        CPX #$DC                ; L00's X would wrap: L00
        BCC mzw
        JMP L00_ADDR
mzw:    LDA ($00),Y             ; tiles: first + 0, 1, 2, $10, $11, $12, $20, $21, $22
        CLC
        STA $0201,X
        ADC #$01
        STA $0205,X
        ADC #$01
        STA $0209,X
        ADC #$0E
        STA $020D,X
        ADC #$01
        STA $0211,X
        ADC #$01
        STA $0215,X
        ADC #$0E
        STA $0219,X
        ADC #$01
        STA $021D,X
        ADC #$01
        STA $0221,X
        LDA $0F                 ; attributes
        STA $0202,X
        STA $0206,X
        STA $020A,X
        STA $020E,X
        STA $0212,X
        STA $0216,X
        STA $021A,X
        STA $021E,X
        STA $0222,X
        LDA $0A                 ; y: rows of three
        CLC
        ADC #$F4
        STA $0200,X
        STA $0204,X
        STA $0208,X
        CLC
        ADC #$08
        STA $020C,X
        STA $0210,X
        STA $0214,X
        CLC
        ADC #$08
        STA $0218,X
        STA $021C,X
        STA $0220,X
        LDA $0B                 ; x: columns of three
        CLC
        ADC #$F4
        STA $0203,X
        STA $020F,X
        STA $021B,X
        CLC
        ADC #$08
        STA $0207,X
        STA $0213,X
        STA $021F,X
        CLC
        ADC #$08
        STA $020B,X
        STA $0217,X
        STA $0223,X
        JMP MDE                 ; X + 36 to $5B, registers and flags as L00's end, then $DF2D
MdfEnd:

;@fcu
; FCU / FCL: EnemyCheckMoveUp ($E770) / EnemyCheckMoveLeft ($E8F1) (EnemyMoveOnePixelUp/Left's JSRs, in the area banks
; that list them), when every tile they test is open. Every area's tile scan works the same here: tiles $A0 and up are open,
; below $70 solid (Brinstar's limit is $80, but $70-$9F go to the original anyway), and the scan's $95C0 hook is an RTS
; except in Tourian, where it acts only with $71 set, which these rule out. OPU / OPL do the test: A = 0 open, 1 solid, 2 the original must decide
; (MVB uses them too, to move through a block boundary). The originals test the tiles under the edge the enemy moves into:
; up, the row of y - rY - 8 across the columns of x - rX .. x + rX - 1; left, the column of x - rX - 8 across the rows of
; y - rY .. y + rY - 1; room RAM page $26 (name table bit 0 of $6AFB,X clear) or $27, + row * 32 + column. Tile $A0 or
; above, for an enemy (not Samus: $55 = 0) and no Samus projectile being updated ($71 = 0), is open; all open: C = 1.
; The first tile that is not open, if solid (below $70 in Tourian: $74 <> $10; not the door tile $4E): C = 0, as the
; original's solid-tile test returns with nothing else done.
; Anything else goes to the original from its start (it rewrites all it uses): a tile below $A0 (solid, blastable,
; door), a radius 0, an edge before the room's start, across the seam or at y $F0+. Their scratch ($0C-$11) is not the
; original's ($00-$0B): nothing reads either before writing it.
fuf:    LDA #$02                ; (here, in reach of every branch) the original must decide
        RTS
OPU:    LDA $55
        ORA $71
        BNE fuf
        LDX $4B
        LDA $6AF6,X
        BEQ fuf
        LDA $0400,X
        SEC
        SBC $6AF5,X
        BCC fuf
        SBC #$08
        BCC fuf
        CMP #$F0
        BCS fuf
fur:    STA $0E                 ; the row's y (OPD joins here)
        AND #$07
        BNE fuo                 ; not on a block boundary: the original finds nothing
        LDA $0401,X
        SEC
        SBC $6AF6,X
        BCC fuf
        STA $0F                 ; s = x - rX
        LSR A
        LSR A
        LSR A
        STA $11                 ; first column
        LDA $0401,X
        CLC
        ADC $6AF6,X
        BCC fu1
        BNE fuf                 ; past the room's right edge
        CLC                     ; exactly 256 (A = 0): x + rX - 1 = $FF
fu1:    SBC #$00                ; (C = 0: x + rX - 1)
        LSR A
        LSR A
        LSR A
        SEC
        SBC $11
        STA $10                 ; columns - 1
        LDA $6AF6,X             ; the original's count (EnemyCheckMove* via $E8CE): s = x - rX not on a boundary and
        CMP #$04                ; 2 rX < d (the distance to the next boundary, 8 - (s AND 7), at most 7: so rX < 4)
        BCS fuk                 ; counts one column more than the enemy covers: test that one too
        LDA $0F
        AND #$07
        BEQ fuk
        EOR #$FF
        CLC
        ADC #$09
        STA $0F                 ; d
        LDA $6AF6,X
        ASL A
        CMP $0F
        BCS fuk
        INC $10
        LDA $11
        CLC
        ADC $10
        CMP #$20
        BCS fuf                 ; (that column past the room's right edge: the original)
fuk:    LDA #$00
        STA $0D
        LDA $0E
        ASL A
        ROL $0D
        ASL A
        ROL $0D
        ORA $11
        STA $0C
        LDA $6AFB,X
        LSR A
        LDA $26
        BCC fu2
        LDA $27
fu2:    CLC
        ADC $0D
        STA $0D
        LDY #$00                ; columns left to right, as the original
fu3:    LDA ($0C),Y
        CMP #$A0
        BCC fu4
        INY
        DEC $10
        BPL fu3
fuo:    LDA #$00                ; open
        RTS
fu4:    CMP #$70                ; the first tile that is not open decides: solid (below $70, not the door tile $4E)
        BCS fug                 ; stops the enemy (C = 0, nothing else); $70-$9F and $4E: the original
        CMP #$4E
        BEQ fug
        LDA #$01                ; solid
        RTS
fug:    LDA #$02                ; the original must decide
        RTS
FcuEnd:

;@fcl
flf:    LDA #$02                ; (here, in reach of every branch) the original must decide
        RTS
fln:    LDA #$00                ; (in reach) open
        RTS
OPL:    LDA $55
        ORA $71
        BNE flf
        LDX $4B
        LDA $6AF5,X
        BEQ flf
        LDA $0401,X
        SEC
        SBC $6AF6,X
        BCC flf
        SBC #$08
        BCC flf
flr:    TAY                     ; (OPR joins here)
        AND #$07
        BNE fln                 ; not on a block boundary: the original finds nothing
        TYA
        LSR A
        LSR A
        LSR A
        STA $11                 ; the column
        LDA $0400,X
        SEC
        SBC $6AF5,X
        BCC flf
        STA $0E                 ; first row's y
        LDA $0400,X
        CLC
        ADC $6AF5,X
        BCS flf
        CMP #$F1
        BCS flf                 ; last row's y (sum - 1) at $F0 or more
        SBC #$00                ; (C = 0: sum - 1)
        LSR A
        LSR A
        LSR A
        STA $10
        LDA $0E
        LSR A
        LSR A
        LSR A
        STA $0F
        LDA $10
        SEC
        SBC $0F
        CMP #$07
        BCS flf
        STA $10                 ; rows - 1
        LDA $6AF5,X             ; the original's count, as OPU: s = y - rY not on a boundary and 2 rY < d (so rY < 4)
        CMP #$04                ; counts one row more than the enemy covers: test that one too
        BCS flk
        LDA $0E
        AND #$07
        BEQ flk
        EOR #$FF
        CLC
        ADC #$09
        STA $0D                 ; d
        LDA $6AF5,X
        ASL A
        CMP $0D
        BCS flk
        INC $10
        LDA $0F
        CLC
        ADC $10
        CMP #$1E
        BCC flk
        LDA #$02                ; (that row at y $F0 or more: the original)
        RTS
flk:
        LDA #$00
        STA $0D
        LDA $0E
        AND #$F8
        ASL A
        ROL $0D
        ASL A
        ROL $0D
        ORA $11
        STA $0C
        LDA $6AFB,X
        LSR A
        LDA $26
        BCC fl2
        LDA $27
fl2:    CLC
        ADC $0D
        STA $0D
        LDY #$00
fl3:    LDA ($0C),Y
        CMP #$A0
        BCC fl4
        TYA
        CLC
        ADC #$20
        TAY
        DEC $10
        BPL fl3
flo:    LDA #$00                ; open
        RTS
fl4:    CMP #$70                ; (as OPU)
        BCS flg
        CMP #$4E
        BEQ flg
        LDA #$01                ; solid
        RTS
flg:    LDA #$02
        RTS
FclEnd:

;@fcd
; FCD / FCR (OPD / OPR): EnemyCheckMoveDown ($E77B) / EnemyCheckMoveRight ($E8FC), as FCU / FCL with the other edge: down
; tests the row of y + rY across the columns of x - rX .. x + rX - 1, right the column of x + rX across the rows of
; y - rY .. y + rY - 1 (the originals' $02 / $03 = 0 - r). A row at $F0 or more, or a column past 255, is the original's
; (it goes on into the next name table there), as is everything FCU / FCL leave to it. OPD / OPR compute the row /
; column and go on in OPU / OPL.
OPD:    LDA $55
        ORA $71
        BNE fdf
        LDX $4B
        LDA $6AF6,X
        BEQ fdf
        LDA $0400,X
        CLC
        ADC $6AF5,X             ; the row of y + rY
        BCS fdf
        CMP #$F0
        BCS fdf
        JMP fur
fdf:    LDA #$02                ; the original must decide
        RTS
FcdEnd:

;@fcr
OPR:    LDA $55
        ORA $71
        BNE frf
        LDX $4B
        LDA $6AF5,X
        BEQ frf
        LDA $0401,X
        CLC
        ADC $6AF6,X             ; the column of x + rX
        BCS frf
        JMP flr
frf:    LDA #$02                ; the original must decide
        RTS
FcrEnd:


;@fcw
; FCU / FCL / FCD / FCR: EnemyCheckMoveUp / Left / Down / Right's answer from OPU / OPL / OPD / OPR (EnemyMoveOnePixel*'s
; JSRs): open C = 1, solid C = 0, anything else the original from its start.
FCU:    JSR OPU
        CMP #$01
        BCC fcwo
        BEQ fcws
        JMP $E770
FCL:    JSR OPL
        CMP #$01
        BCC fcwo
        BEQ fcws
        JMP $E8F1
FCD:    JSR OPD
        CMP #$01
        BCC fcwo
        BEQ fcws
        JMP $E77B
FCR:    JSR OPR
        CMP #$01
        BCC fcwo
        BEQ fcws
        JMP $E8FC
fcwo:   SEC
        RTS
fcws:   CLC
        RTS
FcwEnd:

        .org $8403
        JSR FCU                 ; EnemyMoveOnePixelUp: was JSR $E770
        .org $84B5
        JSR FCL                 ; EnemyMoveOnePixelLeft: was JSR $E8F1
        .org $8459
        JSR FCD                 ; EnemyMoveOnePixelDown: was JSR $E77B
        .org $850C
        JSR FCR                 ; EnemyMoveOnePixelRight: was JSR $E8FC

;@sxt
; SXT: Samus against a frozen enemy across the name-table seam (1.1's SfX, asm/frozen.asm), in Tourian: SfLoop jumps
; through the vector at $955E (SfX in the other area banks) with Y = 0. Horizontal room: $F186 / $F152 and HTA's exact
; test (for a hit $F1BF / $F1FA's results, else C = 1), then SfH (hit) or SfN; vertical room: SfX itself.
SXT:    LDA $49
        AND #$02
        BEQ sxv
        JSR $F152               ; (HTA writes $F186's $06/$08/$0A itself for a hit)
        JSR HTA
        BCS sxtn
        JMP SFH_ADDR
sxtn:   JMP SFN_ADDR
sxv:    JMP SFX_ADDR
SxtEnd:

;@cns
; Tourian's cannons (eight bytes a slot at $6BF4, 16 slots). The spawner ($9CE6, through the vector at $95B1) takes the
; first free slot from 0, so each cannon of a room steps again over every one placed before it. CNS starts at the
; slot the last one took (CNH): every slot below that one is in use, since slots are freed only by the area's room
; cleanup ($9C6F, through the vector at $95AE), and CNC sets CNH to 0 there. Clean ends with that cleanup for every
; room, before the room's objects are set up, so CNH is always set before CNS reads it, and it is a multiple of 8 up
; to $78. Same slot, same registers and flags as the original.
CNH = $682F                     ; (work RAM the original never uses, asm/room_drawer.asm)
CNC:    STY $02                 ; ($9C6F's own first store)
        LDA #$00
        STA CNH
        LDY ZN                  ; anything new in the item history?
        CPY $6886
        BNE cnz
        JMP $9C71
cnz:    JMP ZLN
CNS:    LDX CNH
cn1:    LDA $6BF4,X
        BEQ cn2
        TXA
        CLC
        ADC #$08
        TAX
        BPL cn1
        RTS                     ; all in use: X = $80 (the original's BMI to its RTS)
cn2:    STX CNH
        JMP $9CF6
CnsEnd:

        .org $95AE
        JMP CNC                 ; the area's room cleanup: was JMP $9C6F
        .org $95B1
        JMP CNS                 ; the cannon spawner: was JMP $9CE6

;@zln
; Is a Zebetite or Mother Brain dead? The original looks each one up in the item history ($EEB9, $EED7), and a live one is
; only known to be missing once the whole list has been read: up to 59 entries, twice in a room with two Zebetites.
; ZLN, at the room cleanup (CNC), reads the entries added since the last room and sets a flag in ZF for each of these six,
; so that ZLM / ZLZ only test a flag. The list only grows during play; what rebuilds it clears ZN and ZF (asm/scans.asm,
; ZV). Their entries are the only ones with a high byte of $38 or more: $38 Mother Brain, $3C-$4C the Zebetites, low byte 0.
; In: Y = ZN, not $6886. X is free here ($9C6F sets it before reading it).
ZN = ZV_ADDR
ZF = ZF_ADDR
ZFZ = ZFZ_ADDR                  ; ZF - $0E: indexed by an entry's high byte / 4
ZLN:    LDA $6888,Y
        CMP #$38
        BCS zl3
zl2:    INY
        INY
        CPY $6886
        BNE ZLN
        STY ZN
        JMP $9C71
zl3:    SBC #$38                ; (C = 1)
        LSR A
        LSR A
        TAX
        CPX #$06
        BCS zl2
        LDA $6887,Y
        BNE zl2
        INC ZF,X
        BNE zl2                 ; (always)
ZlnEnd:

;@zlk
; Mother Brain's and the Zebetites' set-up ($9D21 / $9D3D, through the vectors at $95B4 / $95B7) with the lookup their
; callers ($EEAE, $EECA) do next, from the flags: leaves through the caller's two ways on (dead / alive) with the same
; X, $06 and $07. A and Y are loaded before they are read on both ways.
ZLM:    JSR $9D21
        .rom $EEB1,8
        PLA
        PLA
        LDA ZF
        BEQ zk1
        JMP $EEBE
zk1:    JMP $EEC6
ZlkEnd:

;@zlz
ZLZ:    JSR $9D3D               ; X = the Zebetite's slot: 0, 8, 16, 24 or 32
        TXA
        LSR A
        ADC #$3C                ; (C = 0)
        STA $07
        LSR A
        LSR A
        TAY                     ; $0F-$13: ZF+1 to ZF+5
        LDA #$00
        STA $06
        PLA
        PLA
        LDA ZFZ,Y
        BEQ zk2
        JMP $EEDC
zk2:    JMP $EEC6
ZlzEnd:

        .org $95B4
        JMP ZLM                 ; was JMP $9D21
        .org $95B7
        JMP ZLZ                 ; was JMP $9D3D
