; The 6502 program of tb_vbxe_sdram: ROM at $C000-$FFFF. VBXE is at $D640.
; VRAM: $00000 blitter lists, $00400 XDL, $00800 seed, $10000-$1FFFF pseudo random data that is overlay, text, font and map,
; $30000 written by the 6502, $40000 and up written by the blitter
.setcpu "6502"
frame = $80     ; counted by the vertical blank test below
sum = $81
round = $82
results = $0600

.macro set addr, value
	lda #value
	sta addr
.endmacro
.macro blit list
	set $D650, <list
	set $D651, >list
	set $D652, 0
	set $D653, 1
.endmacro
.macro lines count            ; wait for count*2 lines
	.local loop, same
	ldx #count
loop:	lda $D40B
same:	cmp $D40B
	beq same
	dex
	bne loop
.endmacro

.org $C000
start:	sei
	cld
	ldx #$FF
	txs
	; palettes 0 and 1: all colours different
	set $D644, 0
	set $D645, 0
	jsr palette
	set $D645, 1
	jsr palette
	; lists, XDL and seed to VRAM through window A: $8000-$8FFF is VRAM $00000
	set $D65E, $88
	set $D65F, $80
	ldx #0
copy:	lda lists,x
	sta $8000,x
	lda lists+$100,x
	sta $8100,x
	lda xdl,x
	sta $8400,x
	lda start,x
	eor $C100,x
	adc $C080,x
	sta $8800,x
	eor $C200,x
	sta $8900,x
	inx
	bne copy
	set $D641, 0
	set $D642, 4
	set $D643, 0
	blit 0                ; 64KB of data
	; ANTIC: 24 lines of text, of which 8 come through MEMAC
	ldx #0
fill:	txa
	sta $2000,x
	eor #$5A
	sta $2100,x
	sta $2200,x
	sta $2300,x
	lda dlist,x
	sta $0700,x
	inx
	bne fill
	set $D409, $E0
	set $D402, $00
	set $D403, $07
	ldx #8
colour:	txa
	asl
	asl
	asl
	asl
	ora #$06
	sta $D012,x
	dex
	bpl colour
	set round, 0
	lines 100
	; window A: $8000-$BFFF is $18000-$1BFFF for ANTIC and the 6502. Window B: $4000-$7FFF is $30000-$33FFF for the 6502
	set $D65E, $8E
	set $D65F, $98
	set $D65D, $8C
	jsr vblank
	set $D400, $22
	set $D640, 1
	jsr vblank

	; first picture: a chain of blits in all modes, while the 6502 uses MEMAC
	blit 21
	ldy #0
first:	tya
	eor #$C3
	sta $6000,y
	lda $6000,y
	clc
	adc sum
	adc $8123,y
	sta sum
	inc $6000,x
	inx
	iny
	bne first
	inc round             ; 5 times: more than a frame at normal speed
	lda round
	cmp #5
	bne first
	set round, 0
	set results, $11
	lda sum
	sta results+1
	jsr vblank            ; more than a frame, for the rest of the chain
	jsr vblank
	lda $D653             ; 0: the blitter is ready
	sta results+5

	; second picture: written by the 6502, copied by the blitter, again and again
second:	ldy #63
write:	tya
	clc
	adc round
	eor $C200,y
	sta $4000,y
	dey
	bpl write
	blit 420
	lda round             ; the next copy goes to the next 64 bytes
	and #3
	tax
	lines 1
	ldy #63
read:	lda $4400,y           ; what the blitter wrote
	eor sum
	asl
	adc #0
	sta sum
	dey
	bpl read
	inc round
	lda round
	cmp #8
	bne second
	lda sum
	sta results+2
	lda $D653
	sta results+3
	lda $D650
	sta results+4
	set results+7, $EE
end:	jmp end

palette:
	ldx #0
pal:	txa
	sta $D646
	asl
	eor #$35
	sta $D647
	txa
	lsr
	eor $D40A             ; always 0
	adc #$11
	sta $D648
	inx
	bne pal
	rts

vblank:	lda $D40B             ; line 248
	cmp #124
	bne vblank
	lines 1
	rts

; blitter lists: source 3, step y 2, step x 1, destination 3, step y 2, step x 1, width-1 2, height-1 1,
; and, xor, collision mask, zoom, pattern, control
.macro bcb src, sy, sx, dst, dy, dx, w, h, am, xm, cm, zoom, pattern, ctrl
	.byte <(src), >(src), ^(src), <(sy), >(sy), <(sx), <(dst), >(dst), ^(dst), <(dy), >(dy), <(dx)
	.byte <(w-1), >(w-1), h-1, am, xm, cm, zoom, pattern, ctrl
.endmacro
next = 8
.res $C300-*, $EA
lists:
	bcb $00800, 1, 1, $10000, 256, 1, 256, 256, $FF, $5A, 0, 0, $80+62, 0
	; 21: the chain
	bcb $10000, 320, 1, $40000, 320, 1, 320, 40, $FF, $00, 0, 0, 0, next+0       ; copy
	bcb $13000, 320, 1, $40010, 320, 1, 300, 40, $FF, $00, $FF, 0, 0, next+1     ; transparent, with collision
	bcb $15000, 320, 1, $40003, 320, 1, 200, 20, $FF, $11, 0, 0, 0, next+2       ; add
	bcb $15100, 1, 32, $44000, 1, 64, 100, 20, $FF, $00, 0, 0, 0, next+0         ; wide steps
	bcb $16000, 320, 1, $42001, 320, 1, 200, 10, $F7, $00, 0, 0, 0, next+3       ; or
	bcb $16000, 320, 1, $42101, 320, 1, 200, 10, $FF, $F0, 0, 0, 0, next+4       ; and
	bcb $17000, 320, -1, $42000, 320, 2, 200, 20, $FF, $00, 0, 0, 0, next+5      ; xor, backwards
	bcb $17000, 320, 1, $40000, 320, 1, 200, 20, $FF, $00, $FF, 0, 0, next+6     ; nibbles
	bcb $18000, 40, 1, $48000, 320, 1, 40, 5, $FF, $00, 0, $33, 0, next+0        ; zoom
	bcb $00000, 0, 0, $4A000, 256, 1, 256, 30, $00, $77, 0, 0, 0, next+0         ; fill
	bcb $40000, 320, 1, $50000, 320, 1, 320, 30, $FF, $00, 0, 0, 0, 0            ; and copy what was made
	.res lists+420-*, 0
	bcb $30000, 0, 1, $30400, 0, 1, 64, 1, $FF, $00, 0, 0, 0, next               ; 420: second picture
	bcb $30400, 0, 1, $52000, 0, 1, 64, 1, $FF, $00, $FF, 0, 0, 5
	.res $C500-*, 0

; XDL
tmon = 1
gmon = 2
ovoff = 4
mapon = 8
mapoff = 16
rptl = 32
ovadr = 64
ovscrl = 128
chbase = 256
mapadr = 512
mappar = 1024
ovatt = 2048
hires = 4096
lores = 8192
last = 32768
xdl:	.word ovoff+mapoff+rptl
	.byte 9
	.word gmon+mapon+rptl+ovadr+ovscrl+chbase+mapadr+mappar+ovatt       ; 320 pixels, with a map
	.byte 47
	.faraddr $11001
	.word 320
	.byte 0, 0, $20
	.faraddr $14000
	.word 172
	.byte 0, 0, 7, 7, $11, $FF
	.word gmon+hires+rptl+ovadr+mappar+ovatt                              ; 640 pixels, wide, a map each line
	.byte 31
	.faraddr $12345
	.word 336
	.byte 3, 0, 7, 0, $12, $FF
	.word gmon+lores+rptl+ovadr+mappar+ovatt                              ; 160 pixels
	.byte 15
	.faraddr $15678
	.word 160
	.byte 0, 2, 15, 5, $11, $FF
	.word tmon+rptl+ovadr+ovscrl+ovatt                                    ; text, scrolled
	.byte 39
	.faraddr $18000
	.word 160
	.byte 3, 2, $11, $FF
	.word tmon+mapon+rptl+ovadr+ovscrl+chbase+ovatt                       ; text, wide
	.byte 47
	.faraddr $1A03F
	.word 170
	.byte 6, 0, $21, $12, $FF
	.word gmon+mapoff+ovadr+ovatt                                         ; an XDL entry for each line
	.faraddr $13000
	.word 320
	.byte $11, $FF
	.word gmon+ovadr
	.faraddr $13400
	.word 320
	.word gmon+ovadr
	.faraddr $13803
	.word 320
	.word last+gmon+rptl+ovadr
	.byte 11
	.faraddr $1C000
	.word 320
	.res xdl+$100-*, 0

dlist:	.byte $70, $70, $70
	.byte $42, $00, $20, 2, 2, 2, 2, 2, 2, 2
	.byte $42, $00, $80, 2, 2, 2, 2, 2, 2, 2
	.byte $42, $40, $21, 2, 2, 2, 2, 2, 2, 2
	.byte $41, $00, $07
	.res dlist+$100-*, 0
; the font of ANTIC's text is what is at $E000
.res $E000-*, $EA
	.repeat 1024, i
	.byte <(i*37+i/8)
	.endrepeat
.res $FFFA-*, 0
	.word start, start, start
