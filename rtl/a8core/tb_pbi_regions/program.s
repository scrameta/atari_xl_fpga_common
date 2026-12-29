; The 6502 program of tb_pbi_regions: ROM at $C000-$FFFF. Each test counts its errors in results+n.
; The bus has a cartridge at $A000 with 4 banks ($D500-$D503, $D508 switches it off) and a PBI device, bit 0 of $D1FF:
; ROM at $D800, and RAM at $D600. $D100 counts the writes to it. Something at $4000 takes RAM away with EXTSEL.
.setcpu "6502"
results = $0600
marker  = $0610
tmp = $80
count = $81

.macro check value, n
	.local ok
	cmp #value
	beq ok
	inc results+n
ok:
.endmacro

.org $C000
start:	sei
	cld
	ldx #$FF
	txs
	lda #0
	ldx #$1F
clear:	sta results,x
	dex
	bpl clear
	sta $D400
	sta $D40E
	sta $D1FF
	; RAM under the cartridge, and at $4000
	sta $D508
	lda #$77
	sta $A000
	sta $4000
	lda #$78
	sta $BFFF
	sta $D500

	; 0: banks. Read at once after the switch
	ldy #0
banks:	sta $D500
	lda $A000
	check $5A,0
	sta $D501
	lda $A000
	check $4B,0
	lda $BFFF
	check $B4,0
	sta $D503
	lda $A000
	check $69,0
	sta $D502
	lda $BFFF
	check $87,0
	; 1: off and on, RAM below it
	sta $D508
	lda $A000
	check $77,1
	lda $BFFF
	check $78,1
	sta $D500
	lda $A000
	check $5A,1
	lda $BFFF
	check $A5,1
	sta $D508
	lda $A000
	check $77,1
	sta $D500
	; 2: math pack and PBI device
	lda $D800
	check $11,2
	lda #1
	sta $D1FF
	lda $D800
	check $E1,2
	lda $DFFF
	check $1E,2
	lda #0
	sta $D1FF
	lda $D800
	check $11,2
	lda $DFFF
	check $22,2
	; 3: RAM at $D600, with read-modify-write
	sty $D620
	inc $D620
	inc $D620
	iny
	iny
	cpy $D620
	beq rmw
	inc results+3
rmw:	dey
	cpy #6
	beq banked
	jmp banks
banked:
	ldx #0
	ldy #0
ramt:	tya
	eor #$3C
	sta $D680,y
	iny
	cpy #64
	bne ramt
	ldy #0
ramr:	tya
	eor #$3C
	cmp $D680,y
	beq ramo
	inc results+3
ramo:	iny
	cpy #64
	bne ramr
	; 4: each write comes once
	lda $D100
	sta tmp
	ldy #25
wr:	sta $D100
	dey
	bne wr
	lda $D100
	sec
	sbc tmp
	check 25,4
	; 5: the stack while the device is selected, and another of its registers
	lda #1
	sta $D1FF
	lda #$99
	pha
	lda $D800
	check $E1,5
	pla
	check $99,5
	lda $D101
	check $C7,5
	lda #0
	sta $D1FF
	; values for the test bench
	lda $4000
	sta results+8
	lda $D640
	sta results+9
	lda $D013             ; TRIG3: the cartridge
	sta results+10
	lda $D740
	sta results+11

	; speed: 256*4 reads of the math pack, RAM, and the cartridge
	lda #1
	sta marker
	ldx #0
sp1:	lda $D800,x
	lda $D900,x
	lda $DA00,x
	lda $DB00,x
	inx
	bne sp1
	lda #2
	sta marker
sp2:	lda $3000,x
	lda $3100,x
	lda $8200,x
	lda $8300,x
	inx
	bne sp2
	lda #3
	sta marker
sp3:	lda $A000,x
	lda $A100,x
	lda $A200,x
	lda $A300,x
	inx
	bne sp3
	lda #4
	sta marker

	; the picture: from the cartridge and RAM, with players
	ldx #0
fill:	txa
	sta $2000,x
	eor #$5A
	sta $3000,x
	sta $3300,x
	eor #$C3
	sta $3400,x
	adc #$33
	sta $3500,x
	sta $3600,x
	eor #$81
	sta $3700,x
	inx
	bne fill
	ldx #30
gt:	txa
	asl
	asl
	asl
	sta $D000,x
	dex
	bpl gt
	lda #$14
	sta $D01B
	lda #$48
	ldx #7
pos:	sta $D000,x
	clc
	adc #$12
	dex
	bpl pos
	lda #0
	sta $D008
	sta $D009
	lda #3
	sta $D01D
	lda #$30
	sta $D407
	lda #$B0
	sta $D409
	lda #$02
	sta $D401
	lda #$00
	sta $D402
	lda #$A1
	sta $D403
	jsr vblank
	lda #$3E
	sta $D400
	; while it is shown: use everything. The picture must stay the same
	lda #3
	sta count
show:
busy:	lda $A000,x
	lda $D600
	lda $D800,x
	sta $D680
	sta $D1FF             ; the device, or not
	lda $D900,x
	sta $D500             ; and the cartridge has to be looked at again
	lda $A200,x
	lda $8000,x
	sta $D100
	inc $90
	inx
	txa
	and #15
	bne busy
	lda $D40B
	cmp #122
	bcc show
	lda #0
	sta $D1FF
	jsr vend
	inc marker
	dec count
	bne show
	lda #0
	sta $D1FF
	lda $A000
	check $5A,6
	lda $D800
	check $11,6
	lda #$EE
	sta results+15
end:	jmp end

vblank:	lda $D40B             ; wait for the start of line 248
	cmp #124
	bne vblank
	rts
vend:	lda $D40B
	cmp #5
	bcs vend
	rts
irq:	rti
	.res $D800-*,$FF
	.byte $11
	.res $DFFF-*,$33
	.byte $22
	.res $FFFA-*,$FF
	.word irq,start,irq
