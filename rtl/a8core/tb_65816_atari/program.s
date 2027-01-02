; Minimal 16KB OS ROM image ($C000-$FFFF) testing Atari boot on both 6502 and 65816.
; Assembled with ca65 --cpu 65816 and linked at $C000.
;
; Writes test signature to $0400-$0407:
;   $0400: $41 on NMOS 6502, $42 on 65816 (via $1A = INC A vs 1-byte iNOP)
;   $0401: $79 (low byte of 16-bit $1234 + $2345 = $3579 in native 65816 mode; $00 on 6502)
;   $0402: $35 (high byte of 16-bit sum; $00 on 6502)
;   $0403: $9E (16-bit stack/X/Y check in native mode; $00 on 6502)
;   $0404: DLI (NMI) counter (must be >= 2 after WSYNC + ANTIC display list)
;   $0405: POKEY timer 1 IRQ counter (must be >= 2)
;   $0406: PORTB extended bank test result ($C7 = pass)
;   $0407: $AA when all tests completed

.setcpu "65816"
.org $C000

DMACTL = $D400
DLISTL = $D402
DLISTH = $D403
WSYNC  = $D40A
VCOUNT = $D40B
NMIEN  = $D40E
NMIST  = $D40F
NMIRES = $D40F

AUDF1  = $D200
AUDC1  = $D201
AUDCTL = $D208
STIMER = $D209
IRQEN  = $D20E
IRQST  = $D20E
SKCTL  = $D20F

PORTB  = $D301
COLBK  = $D01A

RES_CPU  = $0400
RES_LO   = $0401
RES_HI   = $0402
RES_STK  = $0403
RES_DLI  = $0404
RES_IRQ  = $0405
RES_BANK = $0406
RES_DONE = $0407

reset:
	sei
	cld
	ldx #$FF
	txs

	; Clear result bytes
	lda #$00
	ldx #$07
@clr:
	sta $0400,x
	dex
	bpl @clr

	; 1. Detect 6502 vs 65816: $1A is INC A on 65816, 1-byte iNOP on NMOS 6502
	lda #$41
	.byte $1A
	sta RES_CPU
	cmp #$42
	bne @after_native

	; 2. 65816 native 16-bit mode test (CLC/XCE, 16-bit A/X/Y, stack, math)
	clc
	xce                     ; enter native mode (E=0)
	rep #$30                ; 16-bit A, X, Y
	.a16
	.i16
	lda #$1234
	clc
	adc #$2345              ; A = $3579
	sta RES_LO              ; $0401=$79, $0402=$35
	ldx #$4455
	phx
	ply
	cpy #$4455
	bne @stk_bad
	sep #$30                ; back to 8-bit A, X, Y
	.a8
	.i8
	lda #$9E
	sta RES_STK
	bra @back_emu
@stk_bad:
	sep #$30
	.a8
	.i8
@back_emu:
	sec
	xce                     ; return to emulation mode (E=1)

@after_native:
	; 3. Configure PIA PORTB as output (DDRB=$FF, PBCTL=$3C), then test 128KB PORTB banking
	lda #$00
	sta $D303               ; select DDRB at $D301
	lda #$FF
	sta PORTB               ; all PORTB pins output
	lda #$3C
	sta $D303               ; select output register at $D301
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
	bne @bank_done
	lda #$E3
	sta PORTB
	lda $4000
	sta RES_BANK            ; expect $C7
	lda #$FF
	sta PORTB
@bank_done:

	; 4. Set up minimal ANTIC display list in RAM ($0600) with DLI on blank lines
	ldx #$07
@cpdl:
	lda dlist_rom,x
	sta $0600,x
	dex
	bpl @cpdl

	lda #$00
	sta DLISTL
	lda #$06
	sta DLISTH
	lda #$00
	sta NMIRES
	lda #$C0                ; enable DLI + VBI NMI
	sta NMIEN
	lda #$22                ; normal playfield + DL DMA
	sta DMACTL

	; 5. Enable POKEY timer 1 IRQ (fast period so it fires quickly in sim)
	lda #$03
	sta SKCTL
	lda #$00
	sta AUDCTL
	lda #$10
	sta AUDF1
	lda #$00
	sta AUDC1
	sta STIMER
	lda #$01                ; timer 1 IRQ enable
	sta IRQEN
	cli

	; 6. Exercise WSYNC multiple times while waiting for >= 2 DLIs and >= 2 IRQs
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
	sta IRQEN               ; clear timer 1 IRQ
	inc RES_IRQ
	lda #$01
	sta IRQEN               ; re-enable timer 1 IRQ
	pla
	rti

; Native-mode vectors ($FFE4-$FFEF) + Emulation-mode vectors ($FFFA-$FFFF)
.res $FFFA - *, $EA
	.word nmi_handler       ; $FFFA NMI
	.word reset             ; $FFFC RESET
	.word irq_handler       ; $FFFE IRQ/BRK
