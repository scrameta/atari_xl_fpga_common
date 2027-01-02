; Step 5 comprehensive 65816 + cpu_cache + 15MB SDRAM + Bank 0 coherency test ROM ($C000-$FFFF).
; Assembled with ca65 --cpu 65816 and linked at $C000.
;
; Result / control registers snooped by tb_65816_cache in Atari RAM ($0400-$040F):
;   $0400: $42 (65816 detected)
;   $0401: $A1 (15MB linear RAM test passed: $01, $7F, $80, $EF + no alias + $F0/$FF open bus)
;   $0402: $A2 (OS ROM read-only cache protection passed)
;   $0403: $A3 (PORTB 128KB extended RAM bank switch without clear passed)
;   $0404: DLI (NMI) counter (>= 2)
;   $0405: POKEY timer 1 IRQ counter (>= 2)
;   $0406: $A6 (Dynamic 32x -> 1x write -> 32x read coherency passed)
;   $0407: $A7 (ZPU DMA write invalidation passed)
;   $0408: Benchmark trigger/phase marker written by CPU (1=start Bank0 bench, 2=end Bank0 bench,
;          3=start Bank1 bench, 4=end Bank1 bench, 5=switch to 1x, 6=switch to 32x, 7=trigger DMA write)
;   $040F: $AA when ALL tests passed ($EE on any failure, with fail code in $040E)

.setcpu "65816"
.org $C000

DMACTL = $D400
DLISTL = $D402
DLISTH = $D403
WSYNC  = $D40A
NMIEN  = $D40E
NMIST  = $D40F
NMIRES = $D40F

AUDF1  = $D200
AUDC1  = $D201
AUDCTL = $D208
STIMER = $D209
IRQEN  = $D20E
SKCTL  = $D20F

PORTB  = $D301
COLBK  = $D01A

RES_CPU   = $0400
RES_LIN   = $0401
RES_ROM   = $0402
RES_BANK  = $0403
RES_DLI   = $0404
RES_IRQ   = $0405
RES_SW    = $0406
RES_DMA   = $0407
TB_PHASE  = $0408
RES_FAIL  = $040E
RES_DONE  = $040F

reset:
	sei
	cld
	ldx #$FF
	txs

	; Clear $0400-$040F
	lda #$00
	ldx #$0F
@clr:
	sta $0400,x
	dex
	bpl @clr

	; 1. Detect 65816 ($1A = INC A)
	lda #$41
	.byte $1A
	sta RES_CPU
	cmp #$42
	beq @t_linear
	lda #$01
	jmp fail

@t_linear:
	; 2. Test 15MB linear fast RAM across Bank 2 ($01-$7F) & Bank 1 ($80-$EF)
	;    plus $F0/$FF open bus (must return $FF and NOT overwrite $00:0000!)
	lda #$5A
	sta $0000                   ; Bank 0 sentinel at $00:0000
	lda #$11
	sta $010000                 ; Bank $01 start (SDRAM Bank 2)
	lda #$12
	sta $01000F                 ; Bank $01 end of cache line 0
	lda #$13
	sta $011234                 ; Bank $01 mid
	lda #$14
	sta $01FFFF                 ; Bank $01 top
	lda #$7F
	sta $7F0000                 ; Bank $7F start (SDRAM Bank 2)
	lda #$7E
	sta $7FFFFF                 ; Bank $7F top (end of SDRAM Bank 2)
	lda #$80
	sta $800000                 ; Bank $80 start (SDRAM Bank 1 @ +1MB)
	lda #$81
	sta $801234
	lda #$EF
	sta $EF0000                 ; Bank $EF start (SDRAM Bank 1)
	lda #$EE
	sta $EFFFFF                 ; Bank $EF top (end of SDRAM Bank 1)

	; Write to $F0:0000 and $FF:0000 (open bus) — must NOT corrupt $00:0000!
	lda #$99
	sta $F00000
	sta $FF0000

	; Verify all linear RAM bytes & Bank 0 sentinel & open bus reads
	lda $0000
	cmp #$5A
	beq @l1
	lda #$10
	jmp fail
@l1:
	lda $010000
	cmp #$11
	beq @l2
	lda #$11
	jmp fail
@l2:
	lda $01000F
	cmp #$12
	beq @l3
	lda #$12
	jmp fail
@l3:
	lda $011234
	cmp #$13
	beq @l4
	lda #$13
	jmp fail
@l4:
	lda $01FFFF
	cmp #$14
	beq @l5
	lda #$14
	jmp fail
@l5:
	lda $7F0000
	cmp #$7F
	beq @l6
	lda #$15
	jmp fail
@l6:
	lda $7FFFFF
	cmp #$7E
	beq @l7
	lda #$16
	jmp fail
@l7:
	lda $800000
	cmp #$80
	beq @l8
	lda #$17
	jmp fail
@l8:
	lda $801234
	cmp #$81
	beq @l9
	lda #$18
	jmp fail
@l9:
	lda $EF0000
	cmp #$EF
	beq @l10
	lda #$19
	jmp fail
@l10:
	lda $EFFFFF
	cmp #$EE
	beq @l11
	lda #$1A
	jmp fail
@l11:
	lda $F00000
	cmp #$FF
	beq @l12
	lda #$1B
	jmp fail
@l12:
	lda $FF0000
	cmp #$FF
	beq @l_ok
	lda #$1C
	jmp fail
@l_ok:
	lda #$A1
	sta RES_LIN

	; 3. OS ROM read-only cache protection: read $C000 (populates cache), write $C000, re-read!
	lda $C000
	tax
	eor #$FF
	sta $C000                   ; must go to SLOW and NOT corrupt cached ROM line!
	txa
	cmp $C000
	beq @rom_ok
	lda #$20
	jmp fail
@rom_ok:
	lda #$A2
	sta RES_ROM

	; 4. PORTB 128KB extended RAM banking (cached with unique tags, no clear needed)
	lda #$00
	sta $D303
	lda #$FF
	sta PORTB
	lda #$3C
	sta $D303
	lda #$FF
	sta PORTB
	lda #$55
	sta $4000
	lda #$E3
	sta PORTB
	lda #$C7
	sta $4000
	lda #$FF
	sta PORTB
	lda $4000
	cmp #$55
	beq @b1
	lda #$30
	jmp fail
@b1:
	lda #$E3
	sta PORTB
	lda $4000
	cmp #$C7
	beq @b2
	lda #$31
	jmp fail
@b2:
	lda #$FF
	sta PORTB
	lda #$A3
	sta RES_BANK

	; 5. Benchmark A: 256-iteration cached Bank 0 + ZP loop (expected ~1.0-1.1 clk/cpu_cyc at 32x)
	;    First warm the loop (1 pass), then signal TB_PHASE=1, run 256 iterations, signal TB_PHASE=2.
	;    Inner loop: 256 * (DEC zp [5] + BNE [3]) - 1 = 2047 CPU cycles!
	lda #$01
	sta $80
	; Warm up cache line containing @b0_loop and ZP $80
	lda #$02
	sta $80
@b0_warm:
	dec $80
	bne @b0_warm

	lda #$01
	sta TB_PHASE                ; start Bank 0 benchmark timer in TB
	; Read $D01F (uncached) to flush TB_PHASE write out of write buffer before timing starts
	lda $D01F
	lda #$00
	sta $80
@b0_loop:
	dec $80                     ; 5 CPU cycles (cached ZP RMW)
	bne @b0_loop                ; 3 CPU cycles (2 on last) -> 2047 CPU cycles total
	lda #$02
	sta TB_PHASE                ; stop Bank 0 benchmark timer in TB
	lda $D01F

	; 6. Benchmark B: 256-iteration cached linear SDRAM Bank $01 loop
	;    Read/sum 16 bytes repeatedly from $01:2000-$01:200F (256 iterations)
	lda #$00
	sta $012000
	lda $012000                 ; warm cache line $01:2000-$01:200F
	lda #$03
	sta TB_PHASE
	lda $D01F
	ldx #$00
@b1_loop:
	lda $012000                 ; 5 CPU cycles (long read hit in cpu_cache!)
	dex                         ; 2 CPU cycles (internal + fetch)
	bne @b1_loop                ; 3 CPU cycles -> ~2559 CPU cycles total
	lda #$04
	sta TB_PHASE
	lda $D01F

	; 7. Dynamic 32x -> 1x -> 32x coherency test!
	;    Write $11 to $0500 at 32x and read it back (caches line containing $0500).
	lda #$11
	sta $0500
	lda $0500
	cmp #$11
	beq @sw1
	lda #$40
	jmp fail
@sw1:
	lda #$05
	sta TB_PHASE                ; tell TB to switch THROTTLE to 1x!
	lda $D01F                   ; flush write buffer & sync
	nop
	nop
	; Now running at 1x (BYPASS_BANK0='1'): write $22 to $0500 (slow uncached write)
	lda #$22
	sta $0500
	lda #$06
	sta TB_PHASE                ; tell TB to switch THROTTLE back to 32x!
	lda $D01F
	nop
	nop
	; Now back at 32x: read $0500 — MUST see $22 (cache must have cleared via bank0_dirty_reg!)
	lda $0500
	cmp #$22
	beq @sw_ok
	lda #$41
	jmp fail
@sw_ok:
	lda #$A6
	sta RES_SW

	; 8. ZPU DMA write invalidation test (CLEAR_CACHE)
	lda #$33
	sta $0510
	lda $0510                   ; cache line containing $0510
	cmp #$33
	beq @dma1
	lda #$50
	jmp fail
@dma1:
	lda #$07
	sta TB_PHASE                ; tell TB to DMA-write $44 to $0510!
	lda $D01F                   ; flush write buffer so TB sees TB_PHASE=7
	; Give DMA a few cycles to complete its write
	ldx #$20
@dma_wait:
	dex
	bne @dma_wait
	lda $0510
	cmp #$44
	beq @dma_ok
	lda #$51
	jmp fail
@dma_ok:
	lda #$A7
	sta RES_DMA

	; 9. ANTIC DLI + WSYNC + POKEY Timer 1 IRQ at 32x cached!
	ldx #$07
@cpdl:
	lda dlist_rom,x
	sta $0600,x                 ; cached write-through -> ANTIC must read this DL from Atari RAM!
	dex
	bpl @cpdl

	lda #$00
	sta DLISTL
	lda #$06
	sta DLISTH
	lda #$00
	sta NMIRES
	lda #$C0
	sta NMIEN
	lda #$22
	sta DMACTL

	lda #$03
	sta SKCTL
	lda #$00
	sta AUDCTL
	lda #$10
	sta AUDF1
	lda #$00
	sta AUDC1
	sta STIMER
	lda #$01
	sta IRQEN
	cli

	ldx #$00
@wait_loop:
	sta WSYNC
	stx COLBK
	inx
	lda RES_DLI
	cmp #$02
	bcc @wait_loop
	lda RES_IRQ
	cmp #$02
	bcc @wait_loop

	sei
	lda #$00
	sta IRQEN
	sta NMIEN
	lda #$AA
	sta RES_DONE
@halt:
	jmp @halt

fail:
	sta RES_FAIL
	lda #$EE
	sta RES_DONE
@fail_halt:
	jmp @fail_halt

dlist_rom:
	.byte $70, $F0, $70, $F0, $70, $41, $00, $06

nmi_handler:
	pha
	bit NMIST
	bpl @vbi
	inc RES_DLI
@vbi:
	sta NMIRES
	pla
	rti

irq_handler:
	pha
	lda #$00
	sta IRQEN
	inc RES_IRQ
	lda #$01
	sta IRQEN
	pla
	rti

.res $FFFA - *, $EA
	.word nmi_handler
	.word reset
	.word irq_handler
