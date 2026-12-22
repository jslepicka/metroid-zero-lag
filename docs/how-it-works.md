# How Metroid: Zero Lag works

*Describes version 1.1. Back to the [README](../README.md) · [What changed in each version](../CHANGELOG.md)*

This page describes how Metroid: Zero Lag removes the game's slowdown on the original cartridge hardware, in the same 128K of program ROM, without changing gameplay. It covers the current version. Sections added in 1.1 are marked: <picture><source media="(prefers-color-scheme: dark)" srcset="../images/new-in-1.1-dark.svg"><img src="../images/new-in-1.1-light.svg" alt="New in 1.1"></picture>

**Contents:** [The frame budget](#the-frame-budget) · [The cartridge](#the-cartridge-unchanged) · [Measurement](#measurement) · [Where the time went](#where-the-time-went) · [What changed](#what-changed) · [ROM and RAM space](#rom-and-ram-space) · [Equivalence testing](#equivalence-testing) · [Results](#results) · [Rejected approaches](#rejected-approaches) · [Building](#building-from-source)

| | Original | Now | |
|---|---:|---:|---|
| Lag frames in 5.3 hours of recorded play | 33,147 | **0** | Same inputs, same 1,036,955 game steps |
| A busy game step, with its interrupt | 32,432 | **19,726** | CPU cycles; a frame holds 29,780.5 |
| A game step that enters a new room | 74,499 | **18,201** | CPU cycles of game logic |
| Interrupt handler, every frame | 4,861 | **2,235** | CPU cycles taken from each frame before game logic |

## The frame budget

The NES CPU gets 29,780.5 cycles per frame. Each frame begins with the vertical-blank interrupt (the NMI). Metroid's NMI handler sends the sprite list and any background changes to the PPU, sets the scroll, reads the controllers and plays the music. The game's main loop then gets the rest of the frame: it moves Samus and every enemy, checks collisions, builds the sprite list for the next frame, and waits.

If the main loop is still working when the next NMI arrives, the handler sees that the game hasn't finished. It still sends the sprite list and plays the music, but it skips the background, scroll and controller updates and returns to the unfinished main loop. The screen doesn't advance and the game falls one frame behind. This is a **lag frame**, and a run of them is the slowdown players see.

**How a frame overflows** · Each row shows two frames

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/01-frame-overflow-dark.svg">
  <img src="../images/01-frame-overflow-light.svg" alt="When the main loop finishes before the next NMI, each frame is new. When it runs past the NMI, that NMI finds the game unfinished, skips the screen update, and the frame is lost." width="100%">
</picture>

*In the original, the NMI handler takes about 4,900 cycles, leaving about 24,900 for the main loop. The busy steps measured below needed 27,600 cycles of game logic on average, and a step that enters a room needed about 74,500, two and a half frames.*

## The cartridge, unchanged

The work keeps Metroid's own board: 128K of program ROM in eight 16K banks, an MMC1 mapper that switches one bank into `$8000-$BFFF` while bank 7 stays fixed at `$C000-$FFFF`, 8K of work RAM at `$6000`, and RAM for graphics. During play the current area's bank is switched in (banks 1 to 5: Brinstar, Norfair, Tourian, Kraid's lair, Ridley's hideout). Bank 0 holds the title code and bank 6 holds graphics.

The fixed bank, where all the code that runs everywhere has to live, was already full. All new code had to fit in space reclaimed elsewhere in the same ROM and RAM. See [ROM and RAM space](#rom-and-ram-space).

## Measurement

Comparing the two by playing them is unreliable, because a faster game reacts to input at different moments and soon plays out differently. So the original and the new game start from the same saved moment and receive the same controller input at each step of the game's own loop, not at each video frame. The faster one then plays exactly the same game in fewer frames. Lag frames are counted when the NMI finds the game unfinished.

The runs used here are of two kinds:

- **Recorded play.** Sixteen recordings of a person playing, 5.3 hours in all, including three complete games. The buttons the game read at each step are replayed into every version.
- **Scripted play.** Hundreds of runs driven by simple bots and random button presses, many with deaths and resets, starting from rooms all over the map.

The scripted runs start each room with the area and scrolling direction the real game uses there. Some of the test routes published with 1.0 didn't, so this page no longer uses those routes for its results. Two lag counts from them remain, marked as coming from *1.0's test routes*. Cycle counts are for version 1.1 unless they are marked as 1.0's.

Locations are Metroid's own map coordinates in hex, column then row: Ridley's hideout `0E,19` is the room in map column `$0E`, row `$19`.

## Where the time went

The slowdown has two causes. In rooms with many enemies, drawing sprites, updating enemies and checking every enemy against every shot takes more than one frame. At every room entry, the game draws the whole new room into a buffer in a single step, which takes about 52,000 cycles on its own.

<p>
<img src="../images/ridley.png" width="32%" alt="Ridley&#x27;s hideout, room 0E,1A: Samus jumping in a vertical shaft, firing three ice-beam shots upward, with six enemies on the pillars around her.">
<img src="../images/kraid.png" width="32%" alt="Kraid&#x27;s lair, room 08,1D: Kraid on the bridge with three spikes flying from his belly and two arcing overhead, while Samus fires three ice-beam shots upward by the door.">
<img src="../images/motherbrain.png" width="32%" alt="Mother Brain&#x27;s chamber, 02,0B: Mother Brain in her tank at left, Samus on a platform, three Rinka rings flying at her and two cannon shots from the ceiling cannons.">
</p>

- Ridley's hideout `0E,1A`: 6 enemies, 3 shots, 46 hardware sprites
- Kraid's lair `08,1D`: Kraid and his 5 spikes (each its own enemy), 3 shots, 45 hardware sprites
- Mother Brain's chamber `02,0B`: 3 Rinkas, 2 cannon shots, 44 hardware sprites

*Busy moments captured in the original. In the approach to Mother Brain (screens `04,0B` and `03,0B`), the original loses 44% and 39% of its frames to slowdown.*

**One busy game step, before and after** · Average cycles over 8,846 game steps that ran over budget in the original, compared with the same steps now

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/02-busy-frame-cycles-dark.svg">
  <img src="../images/02-busy-frame-cycles-light.svg" alt="Stacked bars. Original: 32,432 cycles, more than one frame of 29,780.5. Now: 19,726 cycles, less than one frame." width="100%">
</picture>

<details>
<summary>Show the numbers</summary>

| Part of the frame | Original | Now |
| --- | ---: | ---: |
| NMI handler | 4,861 | 2,235 |
| Enemies: logic, movement, drawing | 10,814 | 7,294 |
| Samus | 4,147 | 2,870 |
| Enemies against shots and Samus | 4,131 | 2,238 |
| Shots and bombs | 1,560 | 1,218 |
| Status bar | 981 | 606 |
| Everything else (doors, pickups, explosions, clearing sprites…) | 5,938 | 3,265 |
| **Total** | **32,432** | **19,726** |

Each row is everything called from one entry in the main loop's list of routines, including the drawing it does. From 11 scripted runs of 3,000 steps across all five areas.

</details>

## What changed

The main optimizations, in the order this page covers them:

| | What it does | Where it helps |
|---|---|---|
| [Music engine](#the-music-engine-ten-times-a-frame) | Skips sound channels with no pending request | Every frame |
| [Sprite drawing](#drawing-sprites-with-one-index) | Reads all of a sprite's data with one index register | Every frame |
| [Collision checks](#collision-checks-that-reject-early) | Rejects distant pairs before the full test | Rooms with several enemies |
| [Room drawing](#room-drawing) | Draws a room in 22,832 cycles instead of 51,801 | Room entry |
| [Predictive room drawing](#predictive-room-drawing) | Draws the next room during idle time | Room entry |
| [Area-specific code](#area-specific-code) | Specialized enemy movement, drawing and wall checks | Kraid's lair, Tourian, Ridley's hideout |
| [Compressed graphics](#1-compressed-graphics) | Frees ROM space for new code | Required by the area-specific code |

The game makes every decision it made before and reaches the same result each time. The time is saved by using fewer instructions, returning early when a result is already determined, omitting stores that are overwritten before they are read, and rearranging tables for direct indexing.

The code comparisons below are excerpts, with labels added. Cycle counts are for the common case and come from the 6502's instruction timings; the totals in the results are measured.

### The music engine, ten times a frame

The sound engine runs inside the NMI handler, so its cost comes out of every frame, lag frames included. One small routine at `$B4BD`, part of the sound code that banks 0 to 5 all carry, runs once for each group of sound channels, about ten times a frame. Each time, it copies five bytes describing that group from a table, then looks through the group's request byte for a sound effect or song waiting to start. Almost always, nothing is waiting.

The original copies the bytes through a pointer in a loop, then finds the first request bit by shifting the request byte in memory, one bit at a time, eight times when there is none, and puts the byte back afterward. The rewrite reads the five bytes directly, and when the request byte is zero, which is the usual case, it returns at once with the registers and flags exactly as the original left them. Only when something is waiting does it scan, and then in a register instead of in memory.

**Original, `$B4BD`** · about 270 cycles per call

```asm
        STA $064D       ; request bits
        STX $E4         ; pointer to this group's
        LDY #$B2        ;  5-byte table entry
        STY $E5
        LDY #$00
copy:   LDA ($E4),Y     ; 4 bytes through the pointer
        STA $00E0,Y
        INY
        TYA
        CMP #$04
        BNE copy        ; 19 cycles x 4
        LDA ($E4),Y
        STA $065C
        LDY #$00
        LDA $064D
        PHA
scan:   ASL $064D       ; shift the byte in memory
        BCS found
        INY
        INY
        TYA
        CMP #$10
        BNE scan        ; 19 cycles x 8 when idle
        PLA
        STA $064D       ; put the byte back
        RTS             ; $B4EE
```

**Version 1.0, same address** · 69 cycles per call

```asm
        STA $064D
        STX $E4         ; ($E4/$E5 left as the
        LDA #$B2        ;  original leaves them)
        STA $E5
        LDA $B200,X     ; the 5 bytes, read directly
        STA $E0
        LDA $B201,X
        STA $E1
        LDA $B202,X
        STA $E2
        LDA $B203,X
        STA $E3
        LDA $B204,X
        STA $065C
        LDY #$00
        LDA $064D
        BEQ none        ; nothing waiting: done
        BNE scan
none:   LDY #$10        ; Y, A and flags exactly
        LDA #$00        ;  as the original's exit
        SEC
        RTS
scan:   PHA             ; rare: scan in a register,
sl:     ASL A           ;  tail at $BFA0 in the
        BCS found       ;  bank's spare bytes
        INY
        INY
        BNE sl
```

The sound tables use the old routine's final `RTS` at `$B4EE` as a do-nothing handler, so the new layout keeps an `RTS` at exactly that address. In 1.0 the rarely used "request found" tail moved into spare bytes at the end of the bank. The shorter 1.1 routine, described next, leaves room for it right after that `RTS`.

> In 1.0 the routine fell from **268 to 74 cycles per call**, 2,673 to 727 cycles a frame.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/new-in-1.1-dark.svg"><img src="../images/new-in-1.1-light.svg" alt="New in 1.1"></picture>

When no request is pending, two of the five copied bytes are never read, so 1.1 doesn't copy them. A call with no request takes 40 cycles.

Most calls are also skipped. The engine processes its channels in order: noise, the two square-wave channels, triangle, then music. The original calls the routine above for each one. The new code tests the request byte first and skips the call when it is zero.

```asm
SEK:    LDA $0680       ; a noise effect starting?
        BEQ sk1
        JSR $B31B       ; yes: the original's code
        JMP sk2
sk1:    LDA $0688       ; one still playing?
        BEQ sk2
        JSR $B322
sk2:    LDA $0684       ; the next channel...
```

The skipped calls would also have written several RAM locations. Those that are read before being overwritten are stored directly.

> Skipping the calls saves another **520 to 560 cycles a frame**, in every area.

### Reading the controllers

The NMI handler also reads both controllers every frame, eight buttons each, one bit per read of `$4016` or `$4017`. Metroid accepts a button from either bit 0 (the controller port) or bit 1 (the Famicom's expansion port), so each read is ORed down to one bit. The original keeps the result byte in A, so for every button it parks A on the stack, works on the new bit, and pulls A back. The rewrite builds the result in a zero-page byte instead, which the original overwrites a few instructions later anyway, and gets the OR of the two bits from a single compare.

**Original, `$C228`** · 28 cycles a button

```asm
        LDY #$08
bit:    PHA             ; park the result
        LDA $4016,X     ; read one button
        STA $00
        LSR A
        ORA $00         ; bit 0 OR bit 1
        LSR A           ; into the carry
        PLA             ; get the result back
        ROL A           ; shift the button in
        DEY
        BNE bit
```

**Now** · 18 cycles a button

```asm
        LDY #$08
bit:    LDA $4016,X     ; read one button
        AND #$03
        CMP #$01        ; carry = bit 0 OR bit 1
        ROL $00         ; shift it into $00
        DEY
        BNE bit
        LDA $00         ; result in A, as before
```

> Controller reading fell from **611 to 461 cycles a frame**. With the sound changes, the NMI handler fell from **4,861 to 2,235 cycles**: about 2,600 more cycles for the main loop in every frame. In the busy steps above, that alone almost covers the average overrun.

### Drawing sprites with one index

Samus and the enemies are built from 8×8 hardware sprites. Each animation frame is a short stream of bytes: mostly tile numbers, one per sprite, with a few control bytes mixed in. A separate placement table gives each sprite's (y, x) offset from the object's position, stored as interleaved pairs. To draw a frame, the game walks the two side by side and writes four bytes per sprite into the sprite list: y, tile, attributes, x.

**Samus is eight sprites** · From a busy frame in Ridley's hideout, enlarged 8×, with each hardware sprite outlined

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/03-samus-sprites-dark.svg">
  <img src="../images/03-samus-sprites-light.svg" alt="A close-up of Samus with eight 8 by 8 pixel sprite boxes outlined. Beside it, the frame data lists eight tile numbers, and the placement table lists a y and x offset for each." width="100%">
</picture>

*A frame of Samus running is 8 sprites; a busy frame has around 45 on screen, and the game rebuilds the whole list every frame.*

The 6502 has one register, Y, for indirect indexed loads such as `LDA ($00),Y`. In the original, the tile stream and the placement table advance at different rates, one byte and two bytes per sprite. So neither index can stay in Y. Both live in zero page, and every sprite reloads Y twice from them and increments them in memory three times. On top of that, each placement byte goes through a subroutine that tests for explosion data and for flipping, checks whose answers never change within a frame, and the attribute byte is recomputed for every sprite though it changes only at a control byte.

The build re-lays each bank's placement tables: all the y offsets first, then all the x offsets, with the frame pointers adjusted to match. Now one index reaches the tile, the y offset and the x offset of the same sprite, and stays in Y the whole time. The flip and explosion tests are made once per frame, by choosing one of four loops: no flip, horizontal flip, vertical flip, explosion. The attribute byte and the "minus one" the PPU needs for the y coordinate are worked out once per frame too.

**Original, per sprite, `$DEE6`** · about 164 cycles

```asm
write:  LDY $0F         ; placement index
        JSR YDisplacement ; explosion? flip? 28
        ADC $10
        STA $0200,X     ; sprite y
        DEC $0200,X     ; the PPU's y - 1
        INC $0F
        LDY $11         ; frame index
        LDA ($00),Y
        STA $0201,X     ; tile
        LDA $6B         ; attribute, every sprite
        ASL A
        ASL A
        AND #$40
        EOR $05
        STA $0202,X
        INC $11
        LDY $0F
        JSR XDisplacement ; same tests again: 29
        ADC $0E
        STA $0203,X     ; sprite x
        INC $0F
        INX
        INX
        INX
        INX
        LDY $11
        LDA ($00),Y     ; next frame byte
        CMP #$FC        ; tile or control byte?
        BCC write
```

**Now, no-flip loop** · 63 cycles

```asm
L00:    LDA ($00),Y     ; tile      (frame stream)
        CMP #$FC
        BCS control
        STA $0201,X
        LDA ($02),Y     ; y offset  (y block)
        ADC $0A         ; screen y - 1, per frame
        STA $0200,X
        LDA ($06),Y     ; x offset  (x block)
        CLC
        ADC $0B         ; screen x
        STA $0203,X
        LDA $0F         ; attribute, per frame
        STA $0202,X
        INY             ; one index for all three
        INX
        INX
        INX
        INX
        JMP L00
```

**Tables re-laid at build time** · Same bytes, new order, so one index reaches everything a loop needs

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/04-placement-tables-dark.svg">
  <img src="../images/04-placement-tables-light.svg" alt="Sprite placement tables change from interleaved y and x pairs to a block of y offsets followed by a block of x offsets. Metatile definitions change from four bytes per metatile to four separate tables." width="100%">
</picture>

*Both changes reorder the player's own ROM data when the patched ROM is built. Watching every memory read in the original confirmed that only the sprite and room-drawing code read these tables.*

> Per sprite, about 164 cycles became 63. Sprite work in the busy steps fell from **10,491 to 5,541 cycles**; the rest is per-object setup, such as finding the frame and deciding whether the object is on screen.

### Collision checks that reject early

**Enemies against shots and Samus.** Every frame the game tests each of up to six enemies against each of Samus's three shot slots and against Samus herself: up to 24 pairs. Each object has a half-height and half-width (its radii). Two objects touch when the vertical distance between their centers is less than the sum of their vertical radii, and the same holds horizontally.

**The test, and where the time went** · Left: the geometry. Right: cycles for one pair, measured

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/05-collision-test-dark.svg">
  <img src="../images/05-collision-test-light.svg" alt="Two boxes with their radii. The pair misses if the vertical distance is at least the sum of the vertical radii, or the horizontal distance at least the sum of the horizontal radii. Per pair, the original takes 213 cycles to reject a pair far apart vertically, 270 for one far apart horizontally and 304 for a touching pair; now 50, 69 and 382." width="100%">
</picture>

The original runs its full test, `$F140`, for every pair. That routine calls three more subroutines to add the radii and fetch the second object's position, then works out both distances as 16-bit values, handling the case where the two objects are on different background name tables, before it compares anything. The new quick test computes the vertical distance with 8-bit arithmetic and rejects at once if it is too large, then does the same horizontally. It can only answer "miss" when the full test would also answer "miss". When the pair is close, it hands over to the original full test, so the hit handling that follows sees exactly the values it always did.

**Original: every pair** · 213 to 304 cycles

```asm
        JSR $F140       ; for each enemy x object

F140:   JSR $F1BF       ; radius sums, through
                        ;  2 more routines
        JSR $F186       ; the object's y, x,
                        ;  name table
        JMP $F1FA       ; full test:
F1FA:   LDA #$02
        STA $10
        AND $49         ; room scrolls which way?
        STA $03
        LDA $07
        SEC
        SBC $06         ; y distance, then
        STA $00         ;  16-bit sign and
        ...             ;  name-table cases
        CMP $04         ; against the radius sum
        BCS miss
        ...             ; then all of it for x
```

**Now: the quick test first** · about 50 cycles for a vertical miss

```asm
        LDA $030C,Y     ; same name table?
        EOR $6AFB,X
        LSR A
        BCS seam        ; no: exact seam tests
        LDA $07         ; |y distance|
        SEC
        SBC $030D,Y
        BCS +
        EOR #$FF
        ADC #$01
        SEC
+       SBC $0301,Y     ; less one radius
        BCC near        ; already inside it
        CMP $6AF5,X     ; against the other
        BCS miss        ; too far apart
near:                   ;
        ...             ; the same for x
        JMP $F140       ; close: the full test
miss:   RTS             ; carry set, as $F140
```

The loop around the test changed too. For each enemy, the original re-examined each shot's status (is it a bullet in flight, a missile, an exploding bomb?) and re-checked whether Samus could be hit at all (not invincible after a hit, not dying). The new loop answers those once per frame, before the enemy loop, keeps three shot flags and a Samus flag, and recomputes the Samus flag after any hit, since a hit can change it.

> In the busy steps, about 8 pairs a step reach a test. The pair tests fell from **1,697 to 598 cycles a step** (about 215 to 76 per pair), and the rest of the enemy-hit routine, loop included, from **2,428 to 1,634**.

**One frame's pairs, before and after** · Six enemy slots against three shot slots and Samus

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/06-collision-pairs-dark.svg">
  <img src="../images/06-collision-pairs-light.svg" alt="Before: for every enemy, every shot&#x27;s status and Samus&#x27;s state are checked again, and every live pair runs the full test. After: shot and Samus status are checked once per frame; each live pair runs the quick test, and only close pairs run the full test." width="100%">
</picture>

*The two "close" cells are illustrative; in a typical busy frame only a handful of pairs out of 24 are close enough to need the full test.*

#### Pairs across the screen seam

The background is two name tables, the PPU's two screens of tiles. A room that scrolls vertically stacks them; one that scrolls horizontally puts them side by side. Each object records which name table it is on, and positions are 8-bit within it. When two objects are on different name tables, a plain 8-bit subtraction gives the wrong distance, which is why the original's full test works in 16 bits and, in vertical rooms, corrects for the 240-line height of a name table (y wraps at 256, but the screen is only 240 lines tall). The quick test handles these pairs with exact versions of its own: in a horizontal room the vertical test is unaffected and the horizontal distance gets its high byte from the name tables; in a vertical room, the vertical distance gets the 16-line correction.

These pairs are common in vertical shafts, where enemies sit on both name tables at once. Sending them to the full test instead cost 10 extra lag frames on 1.0's test routes.

**Two objects on different name tables, vertical room** · Positions are 0 to 239 within each name table

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/07-seam-dark.svg">
  <img src="../images/07-seam-light.svg" alt="A vertical room stacks two name tables. An enemy at y 230 on the upper table and a shot at y 6 on the lower table are 16 lines apart, but their 8-bit y values differ by 224." width="100%">
</picture>

**Standing on frozen enemies.** Samus can stand on enemies frozen by the ice beam, so every frame the game tests her against all six enemy slots. The new code first checks whether any enemy is frozen at all, a single compare against each slot's status, and returns at once if none is. For frozen ones it uses the same kind of quick rejection before the original test. In the busy steps the test runs about 1.7 times a step, and together those calls fell from **589 to 223 cycles** a step.

**Walls and floors.** To test an object against the background, the game checks a line of tiles along one edge, for instance the tiles under Samus's feet. For every tile, the original rebuilt the room-buffer address from the pixel coordinates, then called the area's tile hook and the solid-tile test as subroutines. Consecutive tiles along an edge are neighbors in the buffer: 1 byte apart along a row, 32 bytes apart down a column. The new loop builds the address for the first tile and then just adds 1 or 32, rebuilding it only where the original's coordinate step wraps around the screen. The tile hook does something only in Tourian, and only while one of Samus's shots is being checked, so it is called only then; in the other areas it is a bare `RTS`. The solid test is inline.

**Original, per tile, `$E7DE`** · address rebuilt every tile

```asm
tile:   JSR $E96A       ; address from x and y:
                        ;  shifts, ORs, 63 cycles
        LDY #$00
        LDA ($04),Y     ; the tile
        CMP #$4E        ; door?
        BEQ door
        JSR $95C0       ; area hook (RTS but Tourian)
        JSR $D651       ; solid?
        BCC solid
        ...
        DEX
        BEQ done
        JSR $E98E       ; next x or y (+8)
        JMP tile
```

**Now, next tile** · address stepped

```asm
nb8:    LDA $06         ; stepping down?
        BEQ across
        CLC             ; y += 8
        ADC $02
        STA $02
        CMP #$F0        ; past the screen?
        BCC +
        JMP wrap        ; rare: the original's way
+       LDA $04         ; address += 32
        ADC #$20
        STA $04
        ...
across: ...             ; x += 8, address += 1
        LDY $71         ; one of Samus's shots,
        BEQ +
        LDY $23
        CPY #$03        ;  in Tourian? the hook
        ...
+       ...             ; solid test inline
```

> In the busy steps, Samus's own wall and floor checks fell from **397 to 335 cycles** a step. They gain less than the other checks because most of them read only one or two tiles before deciding. Enemies in three areas have faster checks of their own, described under [Area-specific code](#area-specific-code).

### Room drawing

When Samus goes through a door or scrolls into the next room, the game draws that room into a 1K buffer in work RAM, which is later copied to the PPU a column or row at a time as the screen scrolls. A room is described in ROM as a list of **structures**: floors, walls, pillars, pipes, runs of blocks. Each entry gives a position, a structure number and a palette. A structure is a few rows of **metatiles**, and a metatile is a 2×2 block of 8×8 tiles, 16 pixels square. Enemies, doors and items come after the structure list and are handled separately.

The original does it in two passes. First it fills the whole buffer: 960 name-table bytes set to the blank tile `$FF` and 64 attribute bytes set to the room's palette. Then, for each structure, for each row, for each metatile, it writes four tiles, and if the structure's palette differs from the room's, updates the attribute byte that covers the metatile.

**Ridley's hideout, room $15, as the drawer builds it** · Drawn from its room buffer: 15 rows of metatiles, 16 metatiles across

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/08-room-15-drawer-dark.svg">
  <img src="../images/08-room-15-drawer-light.svg" alt="Room 15 of Ridley&#x27;s hideout: a ceiling of bricks in the top two metatile rows, lava in the bottom two rows, and pillars standing on the floor. A 32 by 32 pixel attribute block and a single metatile are outlined." width="100%">
</picture>

#### Metatiles: split tables and a shorter inner loop

Per metatile, the original checks that the pointer hasn't reached the attribute table, fetches the metatile number, multiplies it by four to find its entry in the metatile table, copies four tiles through two pointers and a position table, calls the attribute routine, calls a helper to add 2 to the pointer, and tests for the end of the screen line. About 210 cycles, of which only four loads and four stores are the actual drawing.

The new drawer moves everything that doesn't change within a row out of the loop. The build splits the metatile table into four tables, one per corner, so the metatile number itself indexes all four. The loop runs from RAM so it can patch its own instructions: the four stores use absolute,X addressing with X as the position within a 256-byte page, and their page byte is patched once per row; the structure byte is read through a patched address; and the row is clipped at the edge of the screen once, before the loop, by computing where it stops.

**Original, per metatile, `$EF2B`** · about 210 cycles

```asm
meta:   LDA $01 ...     ; reached the attribute
                        ;  table? (12 cycles)
        INC $10
        LDY $10
        LDA ($35),Y     ; metatile number
        ASL A
        ASL A           ; x 4: its table entry
        STA $11
        LDX #$03
tile:   LDY $11
        LDA ($3F),Y     ; tile from the table
        INC $11
        LDY TilePos,X   ; $21 $20 $01 $00
        STA ($00),Y     ; into the room buffer
        DEX
        BPL tile        ; 28 cycles x 4
        JSR UpdateAttrib ; palette check
        LDY #$02
        JSR AddYToPtr00 ; pointer += 2
        LDA $00
        AND #$1F        ; end of the line?
        BNE +
        ...
+       DEC $0E
        BNE meta
```

**Now, in RAM** · 58 cycles

```asm
Mt:     LDY $xxxx       ; metatile number
        INC Mt+1        ;  (address patched per
        BNE +           ;   row, stepped here)
        INC Mt+2
+       LDA TL,Y        ; four tables,
        STA $6000,X     ;  one index
        LDA TR,Y
        STA $6001,X     ; page byte patched
        LDA BL,Y        ;  once per row
        STA $6020,X
        LDA BR,Y
        STA $6021,X
        INX
        INX
        CPX #end        ; row end, clipped
        BNE Mt          ;  before the loop
        JMP RowEnd      ; or RowEndA: attributes
```

> Metatile work per room fell from **25,497 to 7,502 cycles** on average, over all 193 rooms.

#### Attributes once per row

Each attribute byte covers a 2×2 block of metatiles, 2 bits per metatile. When a structure's palette differs from the room's, the original updates the byte after every metatile: read it, clear that metatile's two bits, set the new ones, write it back. A row of metatiles always covers the top or the bottom half of each attribute block it crosses, so two neighboring metatiles in the row share a byte. The new drawer does the row's attribute bytes in one pass after its tiles, and combines each such pair into one read-modify-write. The result is identical because

```
(b AND M0 OR S0) AND M1 OR S1 = b AND (M0 AND M1) OR (S0 AND M1 OR S1)
```

For a pair, M0 AND M1 is `$F0` or `$0F`, a constant, and the combined palette bits are worked out once per structure.

> Attribute work per room fell from **7,063 to 1,804 cycles** on average.

**One attribute byte, two metatiles in a row** · Top-half pair shown; the bottom half uses bits 4-7

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/09-attribute-pairs-dark.svg">
  <img src="../images/09-attribute-pairs-light.svg" alt="An attribute byte covers four metatiles, two bits each. A row of metatiles covers two of them. The original reads and writes the byte once per metatile; now once per pair." width="100%">
</picture>

#### Skipping rows that structures overwrite

The original fills 1,024 bytes per room at 11 cycles each. In most rooms, some rows are covered completely by structures, so their fill is overwritten. These are usually the floor and the ceiling: of the 858 rows that are fully covered across all 193 rooms, 797 are at the top or bottom of their room.

The new fill is a loop that stores to all 15 rows, plus the attribute table, for each of 64 positions, with the rows in the order 0, 14, 1, 13, 2, 12 and so on, from the outside in. The rows a room covers at the top and bottom then come first in the loop, and the fill skips them by entering the loop partway through. The entry point comes from a table built when the ROM is built, by drawing every room and noting which rows its structures fill: one byte per room.

**Original fill, `$F01C`** · 11 cycles a byte, 1,024 bytes

```asm
fill:   STA ($00),Y     ; $FF into the buffer
        DEY
        BNE fill        ; 256 bytes, then
        DEC $01         ;  the next page
        INX
        BNE fill
        ...             ; then 64 attribute bytes,
                        ;  same loop shape
```

**Now, buffer at `$6000`** · about 6 cycles a byte, fewer bytes

```asm
FA0:    STA $6000,Y     ; row 0   } room $15
        STA $6380,Y     ; row 14  } enters
        STA $6040,Y     ; row 1   } below
        STA $6340,Y     ; row 13  } these
        STA $6080,Y     ; row 2  <- entry
        STA $6300,Y     ; row 12
        ...             ; rows 3, 11 ... 7
        LDA PV
        STA $63C0,Y     ; attribute byte
        LDA #$FF
FAI:    INY
        CPY #$40        ; 64 positions
        BNE FA0         ; target patched per room
```

**The fill, outside in, on room $15** · Rows 0, 1, 13 and 14 are covered completely by the ceiling and the lava, so the loop is entered at its fifth store

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/10-room-fill-order-dark.svg">
  <img src="../images/10-room-fill-order-light.svg" alt="Room 15 with its 15 metatile rows marked. The top two and bottom two rows are covered by structures and skipped by the fill. The other rows are filled in the order 2, 12, 3, 11 and so on." width="100%">
</picture>

*Blue rows are covered completely by structures. Each pass of the loop stores one byte to every row it runs, 64 passes in all, so entering at the 5th store removes 4 rows from every pass: 256 fewer stores for this room. Seven rooms are covered completely; for those only the attribute table is filled. The table can't go stale: the drawing depends only on the room number, the buffer, the area and its data, which was checked by drawing every room from randomized memory.*

> The fill per room fell from **12,080 to 5,361 cycles** on average, including pointing the stores at the buffer being drawn.

#### End state

The original leaves values in a handful of zero-page bytes when it finishes, such as the buffer pointer and the last metatile's index. Rather than keeping them up to date for every row, the new drawer works out what the original would have left, once, at the end. Every room draws the same 1K image and leaves the same zero page and registers as the original. Nothing in the game reads those leftover values, but reproducing them costs little and keeps every comparison exact.

> In 1.0, drawing a room averaged **22,262 cycles instead of 51,801**. That left one lag frame per room entry instead of two or three. In 1.1 it averages 22,832, slightly more because the buffer can now be in either of two places. The next section describes how this work is moved out of the room-entry step.

**Drawing one room, by phase** · Average cycles over all 193 rooms

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/11-room-draw-phases-dark.svg">
  <img src="../images/11-room-draw-phases-light.svg" alt="Stacked bars. Original: 51,801 cycles per room. Now: 22,832 cycles. Row setup grew while every other phase shrank." width="100%">
</picture>

<details>
<summary>Show the numbers</summary>

| Phase | Original | Now |
| --- | ---: | ---: |
| Fill (name table and attributes) | 12,080 | 5,361 |
| Metatiles (incl. pointer helpers) | 25,497 | 7,502 |
| Attributes | 7,063 | 1,804 |
| Row setup | 3,857 | 5,628 |
| Structures and setup | 3,304 | 2,538 |
| **Total** | **51,801** | **22,832** |

</details>

*Row setup is the one phase that grew. Clipping the row, setting the store page and pointing the loop at the structure bytes now happen once per row, which is what lets the per-metatile loop be so short.*

### Predictive room drawing

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/new-in-1.1-dark.svg"><img src="../images/new-in-1.1-light.svg" alt="New in 1.1"></picture>

A room takes about 22,800 cycles to draw, which doesn't fit in one frame together with a normal game step. Most game steps finish before the end of the frame, and the original then loops until the next interrupt. Version 1.1 uses that idle time to draw the next room in advance.

**Drawing during idle time** · Three consecutive frames before a room entry

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/13-pre-draw-dark.svg">
  <img src="../images/13-pre-draw-light.svg" alt="The game finishes its step and starts drawing the next room. The next interrupt pauses the drawing, and it resumes after the following game step. When Samus enters the room, the game switches to the finished buffer." width="100%">
</picture>

#### Two buffers for each screen

The original keeps one 1K room buffer for each of its two background screens, at `$6000` and `$6400`. Each screen now has a second one, at `$7800` and `$7C00`. The room in use stays in one buffer while the next room is drawn in the other. Entering the room only changes which buffer is current, so nothing is copied:

```asm
        LDA $26,X       ; the current buffer's page
        EOR #$18        ; $60 <-> $78, $64 <-> $7C
        STA $26,X
```

All code that used a fixed buffer address now reads the current one. This includes shots, bombs, scrolling, doors, the statue bridge, regrowing blocks and Mother Brain's explosion.

#### Predicting the room

The next room is chosen from the game state:

- **In a horizontal corridor**, the side of the screen Samus is on, because the screen only scrolls when she is outside the middle band. Inside it, her direction of movement, or the direction she faces if she isn't moving.
- **In a vertical shaft**, the last scroll direction. With one room on screen, the rooms above and below share one spare buffer. The room below is chosen if she is in the lower half of the screen's middle band or falling at 2 pixels per step or faster, otherwise the room above. This leaves time to redraw if a bomb or an enemy throws her upward.
- **Going through a door**, the room on the door's side.

If a spare buffer and idle time remain, the room in the opposite direction is drawn too. If the prediction is wrong, the room is drawn on entry, as in 1.0.

#### Suspending and resuming

The interrupt can occur at any instruction of the drawer. When it does, the drawer's registers and return address stay on the stack, and the next game step runs immediately, using the stack below them. When that step finishes, the drawer resumes at the same instruction. The drawer needs no time checks, and a game step is never delayed by it.

The interrupt handler must determine whether it interrupted the drawer or the game. The drawer sets the 6502's decimal flag while it runs. The NES's CPU has no decimal mode, so the flag has no other effect, and the original game never sets it:

```asm
NmiOut: PHP             ; end of the interrupt handler
        PLA
        AND #$08        ; decimal flag set, or the
        ORA $22         ;  drawer being resumed?
        BNE suspend     ; yes: suspend the drawer
        LDY #$01        ; no: signal the main loop
        STY $1A         ;  that a frame has started
        RTS
```

The drawer writes only to the spare buffers and its own variables, so a wrong or unfinished prediction affects timing, not gameplay.

> In 5.3 hours of recorded play, **2,905 of 2,919 rooms were complete** on entry. The other 14 were the first rooms loaded at a start, a continue or an elevator arrival, and caused no lag frames. A game step that enters a room fell from **74,499 to 18,201 cycles**.

### Area-specific code

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/new-in-1.1-dark.svg"><img src="../images/new-in-1.1-light.svg" alt="New in 1.1"></picture>

After the changes above, the remaining lag was in a few rooms in Kraid's lair, in Ridley's hideout with five or six enemies on screen, and in Tourian with Metroids latched onto Samus. The enemy routines are the same code in all five area banks and handle every enemy type. Using the space freed in each bank, 1.1 replaces the most expensive ones with versions specific to that area's enemies.

- **Metroid movement.** The original moves an enemy one pixel at a time and repeats its checks at every pixel. Background collisions can only occur at block boundaries, so the new code computes the number of pixels to the next boundary and moves that distance in one step. At a boundary it tests the tiles ahead and continues if they are open.
- **Metroid drawing.** Both Metroid animation frames are nine sprites in the same 3×3 grid. A dedicated routine writes the nine sprites directly instead of interpreting the frame data.
- **Bomb explosions in Tourian.** The build compiles the explosion's animation frame into a sequence of stores: 421 cycles instead of 1,060.
- **Enemy wall checks** in Kraid's lair, Tourian and Ridley's hideout read the row or column of tiles ahead in one loop, in all four directions. If every tile is open, or one is solid, the result is returned. Doors, destructible blocks and screen edges go to the original code.
- **Ridley's and Kraid's enemies** use faster sprite loops. Ridley's enemies also use the multi-pixel movement.
- **Tourian room setup.** The original searches for a free cannon slot from slot 0 for every cannon. The new search starts at the last slot allocated. To test whether a Zebetite or Mother Brain is dead, the original scans the whole item history, up to 59 entries, for each one. The new code scans only the entries added since the last room and keeps the result as flags.

| Average game step | Original | Now |
|---|---:|---:|
| Brinstar | 20,746 | 12,689 |
| Norfair | 16,146 | 10,278 |
| Kraid's lair | 21,430 | 14,254 |
| Tourian | 25,363 | 15,860 |
| Ridley's hideout | 22,483 | 14,107 |

*CPU cycles of game logic, without the interrupt handler, in the 11 scripted runs. In the original, Tourian's average step exceeds the time available.*

### The rest of the frame

- **Name-table updates** (`$E5C2`): when the screen scrolls, the game queues a column or row of tiles for the PPU, one subroutine call per byte. The new code copies all but the last byte in a tight loop, then lets the original loop handle the last one, so every exit is unchanged. An update takes 1,027 cycles on average instead of 2,420; in the busy steps, **186 → 80 cycles a step**.
- **Clearing unused sprites** (`$CB66`): the original hides each unused sprite slot in a loop. Now the game jumps into an unrolled run of 64 stores in work RAM, at the point that clears exactly the unused slots. **651 → 136 cycles a step**.
- **The status bar** (`$E0C7`): the energy and missile display's sprites are copied by an unrolled run of immediate loads and stores instead of a table loop. The whole status-bar routine: **981 → 606 cycles a step**.
- **Choosing handlers**: the game's generic dispatcher finds its jump table through the return address on the stack. For enemies and projectiles, it is replaced by a jump whose target is patched directly, and dispatches that would only return are skipped. The generic dispatcher now runs about 8 times a step instead of 20: **1,221 → 780 cycles a step** for dispatching.
- **Blasted blocks**: the loop over blocks that Samus has shot away runs from work RAM and skips empty slots without calling anything. Version 1.1 first tests all thirteen slots together and skips the loop when they are all empty. **633 → 144 cycles a step**.

*Cycles a step are averages over the 8,846 busy game steps.*

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/new-in-1.1-dark.svg"><img src="../images/new-in-1.1-light.svg" alt="New in 1.1"></picture>

- **Empty object slots**: the loops for explosions, enemy shots, pickups, pipes and doors called a routine for every slot, including empty ones. They now test the slot first.
- **Random numbers** (`$C000`): the original adds 5 to one byte and 19 to another, five times in a loop. It now adds 25 and 95 once, with the same result.
- **Leaving a room**: removing the old room's enemies, shots and doors took about 1,500 cycles. With the subroutine calls inlined it takes about 1,100.
- **Collected items** (`$EE4A`): each item and red door in a new room is looked up in the list of everything Samus has collected. The search takes 13 cycles an entry instead of 17.

## ROM and RAM space

The original ROM has almost no unused space. The fixed bank is full of code, the five area banks hold level data and their own code, and work RAM holds the room buffers, the world map and the game's state. The new code uses space from nine sources.

### 1. Compressed graphics

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/new-in-1.1-dark.svg"><img src="../images/new-in-1.1-light.svg" alt="New in 1.1"></picture>

Metroid's tiles are stored uncompressed. Run-length encoding shrinks them: three or more equal bytes in a row become a count and a value, and everything else is stored as it is. The decoder is 83 bytes and writes directly to the PPU, so it needs no RAM buffer.

| Byte | Meaning |
|---|---|
| `$00-$7F` | The next 1 to 128 bytes, as they are |
| `$80-$FD` | The next byte, repeated 3 to 128 times |
| `$FE` | Continue at another address |
| `$FF` | End |

```asm
rd5:    SBC #$7D        ; a run: how many
        TAX
        LDA ($01),Y     ; of what
        INY
        BNE rd6
        INC $02
rd6:    STA $2007       ; write to the PPU
        DEX
        BNE rd6
        BEQ rd0         ; next byte of the stream
```

It is applied to 21,090 bytes of graphics in six banks and saves about 4,200 bytes. Each bank that holds compressed graphics has its own copy of the decoder.

Space in an area's bank can hold code that runs only in that area. Tourian's bank also stored sprite tiles for Kraid's lair and Ridley's hideout. Those tiles are now compressed into the space freed in bank 6, which frees 1,810 bytes in Tourian's bank. The `$FE` code lets one compressed block span several separate free ranges.

The copy loop for uncompressed blocks was also rewritten to handle both cases, and is faster than the original. The build decodes every list of graphics the game can load and compares it with the original's tiles, byte for byte.

> The area banks hold **about 5,700 bytes** of new code in the space from this source and the next.

### 2. Unreachable data and code

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/new-in-1.1-dark.svg"><img src="../images/new-in-1.1-light.svg" alt="New in 1.1"></picture>

Each area's bank has a stretch between its tables and its sound code that nothing uses: 1,091 bytes in Kraid's bank and 1,298 in Ridley's, but only 12 in Brinstar's. That was checked by confirming that no level data points there, and by watching every read in play.

Some shared code is unreachable in one area. The enemy movement routines, present in all five area banks, implement two movement types. Tourian's only moving enemies are Metroids, which use one of them, so the code for the other is unused in Tourian's bank.

### 3. Code that only runs outside play

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/new-in-1.1-dark.svg"><img src="../images/new-in-1.1-light.svg" alt="New in 1.1"></picture>

Some routines in the fixed bank run only at power-on, on the title screen or when a game starts. They were moved to bank 0, which holds the title code. The routine that loads lists of graphics was moved to bank 6.

### 4. Code that no longer runs

The original versions of replaced routines in the fixed bank are no longer needed. Together with the space from source 3, that makes 36 separate pieces, 2,571 bytes in all. They include the graphics loader's 203-byte table (`$C6E0`), 265 bytes of code that called the loader once per block (`$C5D7`) and became short lists in bank 6, and routines for a saved-game feature, left over from the disk version, that the cartridge game never calls.

### 5. Bank 6, the graphics bank

Bank 6 is switched in only while graphics are being loaded. Besides its graphics it had five gaps, which the disassembly also marks as garbage: 3.3K at `$8AA0`, `$98A0`, `$99C0`, `$B4B0` and `$B8C0`. They now hold the graphics table and load lists, the per-area room-fill tables, and an image of all the code that runs from RAM, together with the loader that copies it.

### 6. Work RAM the game leaves unused

Several stretches of the 8K work RAM are never used by the original, the largest at `$6C74-$6DFF`, `$6F20-$6FFF` and `$7400-$77EF`. Version 1.1 adds `$69B4-$6AF3` and a few smaller ones for code, and the 2K at `$7800-$7FFF` for the two spare room buffers. Code that patches itself has to live in RAM, because ROM cannot be written. How "never used" was established is described under "Equivalence testing".

### 7. The title screen's sprite memory

`$6E00-$6F1F` holds the stars and sprites of the title screen and is unused during play. During play it holds the room drawer's structure loop and attribute pass.

### 8. The bottom of the stack page

Metroid keeps a few variables at `$0100-$010F`, and its stack grows down from `$01FF`. `$0110-$01BB`, at the bottom of the page, holds the room drawer's row setup and metatile loop.

A static analysis follows every call path, including the new area code, the interrupt handler and a suspended drawer. The stack can never go below `$01C2`.

### 9. Padding at the end of every bank

Each switchable bank ends with a small reset stub and the interrupt vectors, with unused bytes around them. Small read-only pieces live there, written identically into all seven switchable banks so they are present whichever bank is mapped.

Whenever a set of graphics is loaded, the loader in bank 6 copies the RAM code into place, which happens before any of it is needed: at power-on, at the start of a game and on entering each area. Pieces bound for the title sprite memory or the stack page are copied only in play mode, so the title screen keeps its data. The loader also copies the current area's room-fill table and tags it with that area's bank number; if the tag ever fails to match, the room drawer simply fills every row.

Fitting more than 130 pieces of code into all these places is a packing problem with rules: some pieces must sit in the fixed bank, self-patching pieces must sit in RAM, and the play-mode-only regions can hold only room-drawing code. In the fixed bank, 37 of the 2,571 bytes stay unused, in 12 gaps of 8 bytes or fewer.

**Where the new code lives** · CPU address space during play, not to scale; the two strips are to scale within their banks

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/12-memory-map-dark.svg">
  <img src="../images/12-memory-map-light.svg" alt="Memory map. New code sits in page 1 of RAM, in unused and title-only work RAM, in place in the sound code of banks 0 to 5, in the area banks, in each bank&#x27;s padding and in 36 freed pieces of the fixed bank. Two spare room buffers sit at the top of work RAM. Bank 6 stores the RAM code and tables, which a loader copies into work RAM and page 1 whenever graphics load." width="100%">
</picture>

*Orange marks new code and buffers. In the fixed bank the freed pieces are scattered where the replaced routines used to be; in bank 6 the five reclaimed blocks are shown at their addresses.*

## Equivalence testing

Every replaced routine must produce the same value in every memory location and register that the game later reads. Optimized tests return early only when the result is guaranteed to match the original's; all other cases run the original code. Bugs in the original are preserved.

This is tested by running the original and the patched ROM with the same controller input at each game step and comparing memory after every step. The compared memory includes object positions, states and health, the random number state, the room buffers, the world map and the item history.

### Runs compared

| | Runs | Game steps compared | Steps with a gameplay difference |
|---|---:|---:|---:|
| Recorded play, 5.3 hours | 16 | 1,036,955 | **0** |
| Scripted play, with deaths and resets | 252 | 2,959,500 | **0** |

The sequence of enemy deaths, item drops and room loads was also compared.

**Video output.** The frame displayed after each game step was also compared pixel by pixel, at the full 256×240 resolution. No frame during play differed, except one at each scripted reset, where the reset cuts the frame off at a slightly different line. Lag frames in the original are not compared, because the patched game has no corresponding frame.

**Map coverage.** These runs cover 497 of the game's 511 map cells, which is every room Samus can enter. The other 14 are solid or closed off.

### Excluded from the comparison

The comparison covers CPU RAM and cartridge work RAM, except:

- **The play-time clock.** It counts video frames, not game steps, so it advances further in the original, which takes more frames to run the same steps. Passwords encode the clock, so they differ too.
- **Sound and timing bytes**, which also advance once per frame. Sound is compared separately, below.
- **The stack, and a few scratch bytes** that the game writes before it reads them.
- **RAM that holds new code**, and the background drawing's own bytes.

### Known differences

- **The title screen** says ZERO LAG, with PATCH 1.1 beside the copyright.
- **Frame count.** The same game steps take fewer frames, so the play-time clock and the passwords that encode it show less time. On the password screen, the characters that encode the clock and the checksum differ.
- **First frame of a game.** On the first frame of a new game or continue, the original's picture is drawn 10 lines too low. The patched game's is 8 lines too low.


### Routine-level tests

Replaced routines are also tested individually. The original and new versions are called with the same memory and register state, and the resulting memory and registers are compared.

- **Every room.** All 193 rooms were drawn into all four room buffers and compared with the original: the same 1K image, the zero-page values the original leaves, the registers and the exit point. Each was also drawn 12 times with all other RAM randomized, which shows the drawer reads nothing but the room number, the buffer, the current bank and the area's pointers.
- **Collisions.** For enemies against shots and Samus, and for Samus against frozen enemies, each axis was swept over every pair of positions and every radius sum, in all 16 combinations of room direction, name tables and scroll register: 537 million cases each. Another billion cases each had every input random at once. Both were run with Tourian's own hit code and with the code used everywhere else, 6.1 billion cases in all.
- **Enemy wall checks.** Every position, every radius and all four directions were checked to read exactly the tiles the original reads. Then about 200,000 calls were compared on random tiles.
- **Moving and drawing Metroids.** Over 100,000 random cases, with everything written to the sprite list compared.
- **Tourian's room entry.** 20,000 random rooms of cannons, and 36,000 Zebetite and Mother Brain lookups with item lists that grow between rooms.
- **Sound.** Every write to the sound chip, and the sound engine's memory, compared frame by frame over 200,000 frames of random sound requests in each of the five areas.
- **Suspending the drawer.** The interrupt was timed to occur at 249 of the 253 instructions in the code that predicts, starts, suspends and resumes the drawing, about 66,000 times in all, and the game compared with the original after every step. The other 4 instructions were never reached in those runs.
- **Bomb jumps.** Samus was thrown upward more than 11,000 times, at every height between the two scroll lines, in all 111 shaft rooms. No room was late.
- **Reclaimed memory.** Every store instruction in the original that could reach the reclaimed RAM was found by scanning all 128K, and its index or pointer was traced. The original was also run with random values written over all of that memory at every step. Play and video output were unchanged over 1.8 million steps.
- **Power-on state.** Games were started with RAM set to all ones, all zeros and random values.

### Bugs found by testing

These were found in development builds and fixed before release:

- **Collisions across the screen seam.** The early-out test could reject an enemy and a shot that overlapped on opposite sides of the seam.
- **Regrowing blocks.** A destroyed block that regrew while a room was loading was written to the inactive buffer, so it appeared on screen but had no collision.
- **Enemy wall checks.** For enemies with a radius under 4 pixels, the original sometimes tests one tile beyond the enemy's edge. The first version of the new check omitted that tile.
- **Room prediction during bomb jumps.** When Samus began to fall near the top of the screen, the room above was discarded in favor of the one below. A second bomb could then throw her upward before the room above was redrawn, causing one lag frame.

## Results

**Recorded play.** Sixteen recordings, 5.3 hours, the same buttons given to each version:

| Area | Original lag frames | 1.0 | Now |
| --- | ---: | ---: | ---: |
| Brinstar | 12,278 | 1,495 | **0** |
| Norfair | 5,821 | 492 | **0** |
| Kraid's lair | 2,054 | 295 | **0** |
| Tourian | 8,033 | 252 | **0** |
| Ridley's hideout | 4,961 | 316 | **0** |
| **All** | **33,147** | **2,850** | **0** |

The recordings enter more than 2,900 rooms. Almost all of 1.0's lag frames are the single frame it drops at each room entry. The original drops two or three per entry, and slows down in busy rooms as well.

**Scripted play.** Over 2,959,500 game steps of bots and random buttons, about 19 hours' worth, the original has 365,814 lag frames. The patched game has no lag frames.

**Mother Brain.** A scripted fight from the corridor outside her chamber until she is destroyed takes 9,601 frames in the original, 2,302 of them lag frames. Now it takes 7,299 with none.

**Longest game step.** In the 11 profiled runs, the longest step took 110,626 cycles of game logic in the original and 25,926 in the patched game. With the interrupt handler, the latter fits in one frame.

*These results cover the tested runs and don't prove that lag is impossible. To report slowdown, [open an issue](https://github.com/jslepicka/metroid-zero-lag/issues).*

## Rejected approaches

- **Drawing rooms a column at a time.** Drawing each column only as it scrolls into view spreads the cost over many frames, but every column has to walk through every structure in the room again. On this cartridge, with no room for per-room lookup tables, it was slower than drawing the room once.
- **Dropping the seam tests to make room.** Removing either quick test for pairs across the screen seam, the one in the enemy-hit loop for vertical rooms or the one in the frozen-enemy test, freed space but cost 10 and 4 extra lag frames on 1.0's test routes, so both stayed.
- **Fast wall checks everywhere.** Brinstar's bank is about 60 bytes short of fitting them and Norfair's about 200. These areas have the most unused time per frame, so they keep the original checks.
- **A larger cartridge or later mapper.** This would simplify the space constraints. It was ruled out because the goal is to run on the original board.

## Building from source

The patches are made by `build.py` from your own copy of the game. It needs Python 3 and nothing else.

```bash
python build.py "Metroid (USA).nes"
```

This writes `Metroid (USA) - Zero Lag 1.1.nes`, keeping your file's header. The script checks the input (ROM CRC32 `70080810`) and writes nothing unless the result matches the release (ROM CRC32 `2F0CA721`); add `--allow-mismatch` after changing the sources. `--bps DIR` also writes both release patches into `DIR`.

| Path | Contents |
|---|---|
| `build.py` | Checks the input, runs the build, writes the ROM and, with `--bps`, the patches |
| `asm/` | The new 6502 code. `flip.asm` is the background drawing, `area.asm` the code for single areas |
| `lib/stage1.py`, `lib/stage2.py` | Assemble the code, place it in the free space, and rearrange the game's tables |
| `lib/layout.py` | Where each piece of code goes; `--repack` searches for a new layout after a source change |
| `lib/title.py` | ZERO LAG and the version on the title screen |
| `lib/bps.py` | Writes patches that copy every byte of the game from your ROM instead of storing it, including the tiles inside the compressed graphics |
| `lib/asm6502.py`, `lib/roomdraw.py`, `lib/frames.py` | A small 6502 assembler, the game's room drawing in Python, and a reader for its sprite frames |
| `tools/check_sources.py` | Lists any source lines that reproduce bytes of the original game |

No part of the game is in these files. Where the new code keeps instructions of the original, the source says `.rom $ADDR,n`, and the assembler copies those bytes from your ROM. Tables the build moves or rearranges are read from your ROM too.

---

Cycle counts are NTSC CPU cycles. Lag frames are frames in which the NMI found the main loop unfinished. Lag frames and comparisons were measured in the Mesen emulator, cycle breakdowns in a small 6502 emulator written for this project. The original is Metroid (USA), ROM CRC32 `70080810`. Screenshots are from the original ROM.

Addresses are CPU addresses as seen during play; bank numbers count from 0.
