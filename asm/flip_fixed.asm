; The parts of the pre-drawing (asm/flip.asm) that run from power-on, before any code is copied to work RAM:
; the main loop's wait and the NMI hook. Fixed bank only.

;@chunk Idle
; The main loop's wait for the frame (JSR Idle at $C0CB, in place of TAY / LDA $1A). In play, with the frame
; not yet started, it starts or resumes the pre-drawer.
; The stack pointer is $FF at the wait. A suspended pre-drawer's frame stays on the stack and the main loop
; runs below it; otherwise the stack goes back to its top. Once it has set the stack, this ends at the wait
; loop's branch ($C0CE) rather than returning, as does the pre-drawer when it is suspended or finishes.
Idle:   LDA $1A
        BNE id9
        LDA $2D                 ; nothing left to do in this wait (the pass counter is as it was)
        CMP PL
        BEQ id9
        LDA $1D
        BNE id9
        LDA $1E
        CMP #$03
        BNE id9
        LDX #$FD
        LDA $F8
        CMP #$02
        BNE ir0
        JMP Irs                 ; suspended, its registers still in the handler's pushes (asm/flip.asm)
ir0:    CMP #$82
        BNE id0
irn:    LDX SS1                 ; back to the suspended pre-drawer's frame (an NMI from here stacks below it)
        TXS
        JSR Arm
        BNE id7                 ; the frame started first: not now
        LDY RY                  ; (an NMI from Arm's STA $22 to the RTI goes to Susp, which leaves the frame
        LDX RX                  ;  parked and starts the pass)
        LDA RA
        RTI                     ; the interrupt's P and return address: D set again in the jump back
id0:    TXS
        CMP #$00
        BEQ idp
        JSR Arm2
        BNE idz                 ; the frame started first: not now (and plan again, see Arm2)
ids:    JMP PStart              ; (D set: it can only be resumed into the task, never into a way out of Idle)
idp:    JSR Arm2
        BNE idz
        JSR Plan                ; (part of the task: an NMI suspends this too)
        BCC ids
        LDA $2D
        STA PL
idz:    LDA #$00                ; (also the end of PDone) $22 off before D: NmiOut takes D clear with $22 armed
        STA $22                 ;  for the resume path only
        CLD                     ; from here an NMI does not suspend this
        STA $F8                 ; not suspended any more, if an NMI came during the planning
id7:    LDA #$00
        STA $22
id8:    CLD                     ; the main loop runs with D clear (also the end of PDone)
        LDY #$00                ; as the wait loop's TAY / LDA $1A
        LDA $1A
        JMP $C0CE
; From here an NMI suspends the pre-drawer. Z = 0: the frame had already started. (The code that follows each
; call does not look at $F8 again: it may be resumed there, after the NMI has marked the task suspended.)
; Arm2: D set first (from here an NMI suspends the pre-drawer), then Arm's look at the frame flag. An NMI before
; the SED did not suspend anything and started the frame, which the look then sees. Suspended after the SED,
; this resumes into the look, and $1A can be 1 there too (an NMI in the resume path's handler ending): so a
; look that finds the frame started goes to idz, D off and $F8 = 0 (nothing suspended, plan again), before the
; main loop's stack goes over the frame that was parked here.
Arm2:   SED
Arm:    LDA #$80
        STA $22
        LDA $1A
        RTS
id9:    LDY #$00
        LDA $1A
        RTS

;@chunk NmiO
; The end of the NMI handler (JSR NmiOut at $C109, in place of LDY #$01 / STY $1A).
NmiOut: PHP                     ; D set: the NMI interrupted the pre-drawer (an interrupt keeps D;
        PLA                     ;  nothing else in the game sets it, and the NES has no decimal mode);
        AND #$08                ;  or $22 armed: Idle's resume path (Susp tells them apart)
        ORA $22
        BNE no2
        LDY #$01
        STY $1A
        RTS
no2:    JMP Susp
