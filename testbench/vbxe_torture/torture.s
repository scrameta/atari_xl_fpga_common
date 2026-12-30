; VBXE and PokeyMAX samples torture test. Everything runs at the same time and the program checks all of it:
;   1 four channels of samples: the bytes that play are read back ($D280-$D283)
;   2 ADPCM: a channel's decoded values must be the same each time
;   3 sample RAM: written and read by the 6502, and what the channels play is still there
;   4 VBXE's picture: only pixels of $20-$3F are allowed (and $A0-$BF, behind the text), others set the collision register ($D64A)
;   5 blitter: copies in several ways, each compared with XOR and the collision code ($D650)
;   6 MEMAC: VBXE's memory written and read by the 6502. ANTIC also has 10 lines of text there
;   7 RAM: $4000-$7FFF, and the four banks of a 130XE if they are there
; RAM tests check what they wrote a whole round earlier, so that it comes from the SDRAM and not from its cache.
; Keys 1 to 7 turn each off and on, S the sound, START clears the counters.
; ca65. For the simulation, -D SIM=1 makes a 16KB ROM at $C000 that runs without an OS (see run.sh)
.setcpu "6502"
.ifndef SIM
SIM = 0
.endif

TESTS = 7
SAMPLE = 0
ADPCM = 1
SRAM = 2
PICTURE = 3
BLITTER = 4
MEMAC = 5
RAM = 6

; hardware
COLPF1 = $D017
COLPF2 = $D018
COLBK = $D01A
CONSOL = $D01F
D_IRQEN = $D20E
KBCODE = $D209
SKSTAT = $D20F
S_DATA = $D280      ; what each channel plays now
S_ADDR = $D284      ; 6502's address in the sample RAM
S_INC = $D287       ; its data, and the next address
S_CHANNEL = $D288   ; 1 to 4: that of the registers up to S_VOLUME
S_START = $D289
S_LEN = $D28B
S_PERIOD = $D28D
S_VOLUME = $D28F
S_DMA = $D290
S_IRQEN = $D291
S_IRQ = $D292
S_MODE = $D293      ; bits 0-3: ADPCM, 4-7: 8 bits
V_CONTROL = $D640
V_XDL = $D641
V_CSEL = $D644
V_COLMASK = $D649
V_COLLISION = $D64A
V_BLIT = $D650
V_CODE = $D650
V_BUSY = $D653
V_PRIOR = $D655
V_MEMB = $D65D
V_MEMC = $D65E
V_MEMS = $D65F
PORTB = $D301
DMACTL = $D400
CHACTL = $D401
DLIST = $D402
CHBASE = $D409
FONT = $E000
WSYNC = $D40A
VCOUNT = $D40B
NMIEN = $D40E

; memory. The 6502 sees VBXE's memory at $8000-$8FFF, ANTIC at $4000-$7FFF
screen = $0800      ; 14 lines of 40
rnd = $0C00
capture = $0D00     ; ADPCM: the first time
passes = $0D40      ; 4 bytes for each test
errors = $0D60      ; 2 bytes
first = $0D80       ; 4 bytes, the first error: address, expected, got
enabled = $0DA0
dl = $0E00
window = $8000
ramtest = $4000

; the sample RAM
ramp0 = $1000       ; 0, 1, 2 ... for channels 1 and 2
ramp1 = $2000
tagged2 = $4000     ; with bits 7 and 6 = 01 and 10, for channels 3 and 4
tagged3 = $6000
adpcm_data = $8000
scratch = $A0       ; pages from here are written by the 6502

; how much of each. Less for the simulation, which is slow
.if SIM
PAGE = 40           ; bytes that are tested in each page, 0 is 256
RAMP_PAGES = 2
TAG_PAGES = 4
SCRATCH_PAGES = 3
VRAM_PAGES = 5
RAM_PAGES = 3
ROWS = 4            ; of 256 bytes, for the blitter
ADPCM_LEN = 30
ADPCM_PERIOD = 300
ADPCM_CHANGES = 12
PICTURE_FRAMES = 1  ; between the checks
.else
PAGE = 0
RAMP_PAGES = 16
TAG_PAGES = 32
SCRATCH_PAGES = 96
VRAM_PAGES = 256
RAM_PAGES = 64
ROWS = 64
ADPCM_LEN = 200
ADPCM_PERIOD = 500
ADPCM_CHANGES = 48
PICTURE_FRAMES = 4
.endif

; VBXE's memory
v_lists = $00000
v_xdl = $00400
v_font = $00800
v_ramp = $01000
v_text = $01400
v_map = $08000
v_picture = $10000
v_source = $20000
v_copy1 = $30000
v_copy2 = $38000
v_copy3 = $40001
v_flag = $48000
v_antic = $50000
v_cpu = $70         ; 4KB banks from here are written by the 6502

.zeropage
ptr:	.res 2
ptr2:	.res 2
clock:	.res 2      ; frames
seconds: .res 3     ; BCD: seconds, minutes, hours
subframe: .res 1
tmp:	.res 1
tmp2:	.res 1
hextmp:	.res 1
test:	.res 1
e_addr:	.res 2
e_want:	.res 1
e_got:	.res 1
pattern: .res 1     ; of a page
sindex:	.res 1      ; sample RAM: page, round
sround:	.res 1
strack:	.res 1      ; and of what is played: which channel, page
srow:	.res 1
vindex:	.res 1      ; MEMAC
vround:	.res 1
rindex:	.res 1      ; RAM
rround:	.res 1
rbank:	.res 1
sfilled: .res 1     ; 0 in the first round, which only writes
vfilled: .res 1
rfilled: .res 1
banks:	.res 1      ; of extended memory: 0 or 4
blit_list: .res 1
blit_time: .res 1
blit_fresh: .res 1
pic_time: .res 1
adpcm_have: .res 1
adpcm_bad: .res 1
adpcm_time: .res 1
phase:	.res 1
key:	.res 1
sound:	.res 1
row:	.res 1
portb_main: .res 1
play:	.res 1      ; the channels are on

.macro set addr, value
	lda #value
	sta addr
.endmacro
; screen codes + 1, as 0 is the end
.macro scr str, tail
	.repeat .strlen(str), i
	.byte .strat(str, i)-31
	.endrepeat
	.ifnblank tail
	.byte tail
	.endif
.endmacro
.macro setw addr, value
	set addr, <(value)
	set addr+1, >(value)
.endmacro

.if SIM=0
.segment "HEADER"
.import __CODE_RUN__, __HIGH_RUN__, __HIGH_SIZE__
.byte $FF, $FF
.word __CODE_RUN__, __HIGH_RUN__+__HIGH_SIZE__-1
.segment "TRAILER"
.byte $E0, $02, $E1, $02
.word start
.endif
.code
start:	sei
	cld
	set NMIEN, 0
	sta D_IRQEN
	sta DMACTL
	set SKSTAT, 3
	ldx #$FF
	txs
	inx
	txa
clear:	sta $80,x
	sta passes,x          ; to $0E3F
	inx
	bpl clear
	ldx #0
clear2:	sta passes,x
	sta screen,x
	sta screen+$100,x
	sta screen+$180,x
	inx
	bne clear2
	ldx #TESTS-1
	lda #1
on:	sta enabled,x
	dex
	bpl on
	sta sound
.if SIM
	set portb_main, $FF
.else
	lda PORTB
	ora #$10              ; the 6502 has the main memory
	sta PORTB
	sta portb_main
.endif
	jsr make_rnd
	jsr make_display
.if SIM=0
	setw $0222, vblank
.endif
	set NMIEN, $40
	jsr find_hardware
	bcc go
stop:	jmp stop
go:	jsr text
	.word screen+80
	scr "PREPARING. THE SCREEN GOES OFF SHORTLY", 0
	jsr find_banks
	jsr make_samples
	jsr adpcm_test        ; keeps what it plays, before VBXE does anything
	jsr adpcm_test        ; and must play the same again
	jsr make_vbxe
	jsr text
	.word screen+80
	scr "KEYS 1-7: TEST OFF OR ON  S: SOUND    ", 0
	jsr play_samples
	set V_CONTROL, 1
	jsr clear_picture
	set blit_time, 0
.if SIM
	set $0600, 1          ; the test bench goes to the speed to be tested
.endif

; the loop: a bit of each, so that all come in all combinations with the display
main:
.if SIM
	inc $0601
.endif
	jsr sample_test
	jsr picture_test
	jsr blitter_test
	jsr memac_test
	jsr sample_test
	jsr blitter_test
	jsr ram_test
	jsr sample_test
	jsr blitter_test
	jsr sram_test
	jsr show
	jsr keys
	inc phase
	lda phase
	and #7
	bne main
	lda enabled+ADPCM
	beq main
	jsr adpcm_test
	jsr play_samples
	jmp main

; ---- results
pass:	lda test              ; +1
.if SIM
	ora #$80              ; for the test bench
	sta $0603
	and #$7F
.endif
	asl
	asl
	tax
	inc passes,x
	bne pass2
	inc passes+1,x
	bne pass2
	inc passes+2,x
	bne pass2
	inc passes+3,x
pass2:	rts

fail:	txa                   ; with e_addr, e_want and e_got. Keeps X and Y
	pha
	tya
	pha
	lda test
	asl
	tax
	lda errors,x
	ora errors+1,x
	bne notfirst
	txa
	asl
	tay
	lda e_addr
	sta first,y
	lda e_addr+1
	sta first+1,y
	lda e_want
	sta first+2,y
	lda e_got
	sta first+3,y
notfirst: inc errors,x
	bne red
	inc errors+1,x
	bne red
	dec errors,x          ; stays at FFFF
	dec errors+1,x
red:	set COLPF2, $24
.if SIM
	lda test              ; for the test bench
	sta $0603
	lda e_addr
	sta $0604
	lda e_addr+1
	sta $0605
	lda e_want
	sta $0606
	lda e_got
	sta $0607
	inc $0602
.endif
	pla
	tay
	pla
	tax
	rts

; ---- 1: samples. Channels 1 and 2 count up slowly enough to see each step, 3 and 4 go as fast as they can
sample_test:
	set test, SAMPLE
	lda play
	beq nosample
	ldx #0
	jsr follow
	ldx #1
	jsr follow
	ldy #24
tags:	lda S_DATA+2
	tax
	and #$C0
	cmp #$40
	beq tag3
	lda #$40
	jsr badtag
	lda #2
	sta e_addr
	jsr fail
tag3:	lda S_DATA+3
	tax
	and #$C0
	cmp #$80
	beq tagok
	lda #$80
	jsr badtag
	set e_addr, 3
	jsr fail
tagok:	dey
	bne tags
	jmp pass
badtag:	sta e_want
	stx e_got
	set e_addr+1, 0
nosample: rts

; the value must go up by 0 to 3: 150 cycles a step, and ANTIC can take over 100 in a row
follow:	stx e_addr
	ldy #40
	lda S_DATA,x
	sta tmp
follow2: lda S_DATA,x
	sta tmp2
	sec
	sbc tmp
	cmp #4
	bcs followbad
	lda tmp2
	sta tmp
	dey
	bne follow2
	rts
followbad: lda tmp
	sta e_want
	lda tmp2
	sta e_got
	set e_addr+1, 0
	jmp fail

play_samples:
	set S_DMA, 0
	sta S_IRQEN
	sta play
	lda enabled+SAMPLE
	beq playnone
	ldx #0
	ldy #1
play2:	sty S_CHANNEL
	lda channels,x
	sta S_START
	lda channels+1,x
	sta S_START+1
	lda channels+2,x
	sta S_LEN
	lda channels+3,x
	sta S_LEN+1
	lda channels+4,x
	sta S_PERIOD
	lda channels+5,x
	sta S_PERIOD+1
	jsr volume
	txa
	clc
	adc #6
	tax
	iny
	cpy #5
	bne play2
	set S_MODE, $F0
	set S_DMA, $0F
	set play, 1
	jmp settle            ; until all have started
playnone: rts

settle:	ldx #6                ; at least 1000 cycles, at any speed of the 6502
settle1: lda VCOUNT
settle2: cmp VCOUNT
	beq settle2
	dex
	bne settle1
	rts
volume:	lda sound
	beq volume2
	lda #10
volume2: sta S_VOLUME
	rts

channels:
	.word ramp0, RAMP_PAGES*256, 150
	.word ramp1, RAMP_PAGES*256, 187
	.word tagged2, TAG_PAGES*256, 13
	.word tagged3, TAG_PAGES*256, 17

; ---- 2: ADPCM on channel 1. The values that it plays are kept the first time and compared after that
adpcm_test:
	set test, ADPCM
	lda #0
	sta play
	sta S_DMA
	sta adpcm_bad
	sta e_addr
	sta e_addr+1
	sta e_want
	sta e_got
	jsr settle
	set S_CHANNEL, 1
	setw S_START, adpcm_data
	setw S_LEN, ADPCM_LEN
	setw S_PERIOD, ADPCM_PERIOD
	set S_VOLUME, 0
	set S_MODE, $01
	set S_IRQEN, 1
	sta S_DMA
	jsr settle
	set S_IRQ, 0
	jsr frames            ; the next time that it starts again, from a known state
adpcm1:	lda S_IRQ
	and #1
	bne adpcm2
	jsr late
	bcc adpcm1
	jmp adpcm_late
adpcm2:	lda S_DATA
	sta tmp
	ldy #0
change:	jsr frames
change2: lda S_DATA
	cmp tmp
	bne changed
	jsr late
	bcc change2
adpcm_late: inc adpcm_bad
	jmp adpcm_end
frames:	lda clock
	sta adpcm_time
	rts
late:	lda clock             ; C: 20 frames later
	sec
	sbc adpcm_time
	cmp #20
	rts
changed: lda S_DATA           ; again: the first may have been in the middle of the change
	sta tmp
	ldx adpcm_have
	beq keep
	cmp capture,y
	beq same
	sta e_got
	lda capture,y
	sta e_want
	sty e_addr
	inc adpcm_bad
	jmp adpcm_end
keep:	sta capture,y
same:	iny
	cpy #ADPCM_CHANGES
	bne change
adpcm_end:
	set S_DMA, 0
	sta S_IRQEN
	lda adpcm_have
	bne compared
	inc adpcm_have
	lda adpcm_bad
	bne adpcm_failed      ; nothing plays
	rts
compared: lda adpcm_bad
	bne adpcm_failed
	jmp pass
adpcm_failed: jmp fail

; ---- 3: sample RAM. A page of the 6502's, then one of what the channels play
sram_test:
	lda enabled+SRAM
	bne sram2
	rts
sram2:	set test, SRAM
	lda sround
	ldx sindex
	jsr make_pattern
	lda sfilled
	beq sram4
	jsr sram_address
	ldy #0
sread:	jsr pattern_old
	sta e_want
	lda S_INC
	cmp e_want
	beq sread2
	jsr sram_bad
sread2:	iny
	cpy #PAGE
	bne sread
sram4:	jsr sram_address
	ldy #0
swrite:	jsr pattern_new
	sta S_INC
	iny
	cpy #PAGE
	bne swrite
	inc sindex
	lda sindex
	cmp #SCRATCH_PAGES
	bne sram5
	set sindex, 0
	inc sround
	set sfilled, 1
sram5:	ldx strack
	lda track_page,x
	clc
	adc srow
	sta S_ADDR+1
	set S_ADDR, 0
	tay
scheck:	ldx S_ADDR+1
	jsr sample_byte
	sta e_want
	lda S_INC
	cmp e_want
	beq scheck2
	sta e_got
	sty e_addr
	stx e_addr+1
	jsr fail
scheck2: iny
	cpy #PAGE
	bne scheck
	ldx strack
	inc srow
	lda srow
	cmp track_pages,x
	bne sram6
	set srow, 0
	inx
	txa
	and #3
	sta strack
sram6:	jmp pass

sram_bad: sta e_got
	sty e_addr
	lda sindex
	clc
	adc #scratch
	sta e_addr+1
	jmp fail
sram_address:
	lda sindex
	clc
	adc #scratch
	sta S_ADDR+1
	set S_ADDR, 0
	rts

track_page: .byte >ramp0, >ramp1, >tagged2, >tagged3
track_pages: .byte RAMP_PAGES, RAMP_PAGES, TAG_PAGES, TAG_PAGES

; a page has another pattern each round: rnd[Y+page*7+round*37] eor page
make_pattern:                 ; A: round, X: page
	stx tmp2
	sta tmp
	asl
	asl
	asl
	clc
	adc tmp
	asl
	asl
	clc
	adc tmp
	sec
	sbc tmp2
	asl tmp2
	asl tmp2
	asl tmp2
	clc
	adc tmp2
	sta pattern
	rts
pattern_new:                  ; for byte Y. Keeps Y
	tya
	clc
	adc pattern
	tax
	lda rnd,x
	rts
pattern_old:                  ; what the last round wrote
	tya
	clc
	adc pattern
	sec
	sbc #37
	tax
	lda rnd,x
	rts

sample_byte:                  ; the byte Y of page X, keeps both
	cpx #$40
	bcc isramp
	stx tmp
	tya
	eor tmp
	stx tmp2
	tax
	lda rnd,x
	and #$3F
	ldx tmp2
	cpx #$60
	bcs istag3
	ora #$40
	rts
istag3:	ora #$80
	rts
isramp:	tya
	rts

; ---- 4: the picture. Checked every few frames
picture_test:
	lda enabled+PICTURE
	beq nopicture
	lda clock
	sec
	sbc pic_time
	cmp #PICTURE_FRAMES
	bcc nopicture
	set test, PICTURE
	lda V_COLLISION
	beq picture_ok
	sta e_got
	set e_want, 0
	setw e_addr, V_COLLISION
	jsr fail
	jmp clear_picture
picture_ok: jsr pass
clear_picture:
	sta V_COLLISION
	lda clock
	sta pic_time
nopicture: rts

; ---- 5: blitter. When a list is done its collision code must be 0, then the next starts
blitter_test:
	lda enabled+BLITTER
	bne blit2
	rts
blit2:	set test, BLITTER
	lda V_BUSY
	beq blit_ready
	lda clock
	sec
	sbc blit_time
	cmp #200              ; 4 seconds
	bcc noblit
	set V_BUSY, 0         ; stop it
	set e_addr, <V_BUSY
	set e_addr+1, >V_BUSY
	set e_want, 0
	set e_got, 1
	jsr fail
	jmp blit_next
blit_ready:
	lda blit_fresh        ; nothing has run yet
	beq blit_next
	ldx blit_list
	lda V_CODE
	beq blit_ok
	sta e_got
	stx e_addr
	set e_addr+1, 0
	sta e_want
	jsr fail
	jmp blit_next
blit_ok: jsr pass
blit_next:
	ldx blit_list
	inx
	cpx #3
	bcc blit3
	ldx #0
blit3:	stx blit_list
	lda list_low,x
	sta V_BLIT
	lda #>v_lists
	sta V_BLIT+1
	set V_BLIT+2, ^v_lists
	set V_BUSY, 1
	sta blit_fresh
	lda clock
	sta blit_time
noblit:	rts

blit_wait: lda V_BUSY
	bne blit_wait
	rts
list_low: .byte <(list1-lists), <(list2-lists), <(list3-lists)

; ---- 6: MEMAC, a page at a time
memac_test:
	lda enabled+MEMAC
	bne memac2
	rts
memac2:	set test, MEMAC
	lda vindex
	lsr
	lsr
	lsr
	lsr
	ora #$80+v_cpu
	sta V_MEMS
	lda vindex
	and #15
	ora #>window
	sta ptr+1
	lda vround
	ldx vindex            ; an error shows the last 4 digits of the address in VBXE's memory
	stx e_addr+1
	ldy vfilled
	jsr page_test
	inc vindex
	lda vindex
	cmp #<VRAM_PAGES
	bne memac3
	set vindex, 0
	inc vround
	set vfilled, 1
memac3:	jmp pass

; checks what the last round wrote to the page at ptr+1, and writes the next. A: round, X: page
; for the pattern, Y: 0 the first time. e_addr+1 is the page to show in an error
page_test:
	jsr make_pattern
	set ptr, 0
	cpy #0
	beq pwrite0
	tay
pread:	jsr pattern_old
	cmp (ptr),y
	bne pbad
pnext:	iny
	cpy #PAGE
	bne pread
pwrite0: ldy #0
pwrite:	jsr pattern_new
	sta (ptr),y
	iny
	cpy #PAGE
	bne pwrite
	rts
pbad:	sta e_want
	lda (ptr),y           ; again: the same as the expected one means that it is right now
	sta e_got
	sty e_addr
	jsr fail
	jmp pnext

; ---- 7: RAM. Bank 0 is the main memory, 1 to 4 the 130XE's
ram_test:
	lda enabled+RAM
	bne ram2
	rts
ram2:	set test, RAM
	lda rindex
	ora #>ramtest
	sta ptr+1
.if SIM=0
	ldx rbank
	jsr use_bank
.endif
	lda ptr+1
	sta e_addr+1
	ldx rbank             ; the banks have other data
	lda bankdata,x
	clc
	adc rindex
	tax
	lda rround
	ldy rfilled
	jsr page_test
.if SIM=0
	ldx #0
	jsr use_bank
.endif
	inc rindex
	lda rindex
	cmp #RAM_PAGES
	bne ram3
	set rindex, 0
	dec rbank
	bpl ram3
	lda banks
	sta rbank
	inc rround
	set rfilled, 1
ram3:	jmp pass
bankdata: .byte 0, 51, 102, 153, 204
bankbits: .byte $1C, $00, $04, $08, $0C

find_banks:
	set banks, 0
.if SIM=0
	ldx #4
bank1:	jsr use_bank
	txa
	eor #$5A
	sta ramtest
	dex
	bpl bank1
	ldx #4
bank2:	jsr use_bank
	txa
	eor #$5A
	cmp ramtest
	bne nobanks
	dex
	bpl bank2
	set banks, 4
	sta rbank
nobanks: ldx #0
	jsr use_bank
.endif
	rts
.if SIM=0
use_bank: lda portb_main
	and #$E3
	ora bankbits,x
	sta PORTB
	rts
.endif

; ---- the screen: one line each time
show:	ldx row
	lda show_low,x
	sta ptr
	lda show_high,x
	sta ptr+1
	lda enabled,x
	beq show_off
	lda #'N'-32
	bne show1
show_off: lda #'F'-32
show1:	ldy #12
	sta (ptr),y
	txa
	asl
	asl
	sta tmp
	tax
	ldy #14
	lda passes+3,x
	jsr hex
	lda passes+2,x
	jsr hex
	lda passes+1,x
	jsr hex
	lda passes,x
	jsr hex
	lda row
	asl
	tax
	ldy #23
	lda errors+1,x
	jsr hex
	lda errors,x
	jsr hex
	lda errors,x
	ora errors+1,x
	beq show2
	ldx tmp
	ldy #28
	lda first+1,x
	jsr hex
	lda first,x
	jsr hex
	iny
	lda first+2,x
	jsr hex
	iny
	lda first+3,x
	jsr hex
show2:	inc row
	lda row
	cmp #TESTS
	bne show3
	set row, 0
	setw ptr, screen+40+31        ; the time
	ldy #0
	lda seconds+2
	jsr hex
	iny
	lda seconds+1
	jsr hex
	iny
	lda seconds
	jsr hex
show3:	rts

hex:	sta hextmp
	lsr
	lsr
	lsr
	lsr
	jsr digit
	lda hextmp
	and #15
digit:	cmp #10
	bcc digit2
	adc #6
digit2:	adc #16
	sta (ptr),y
	iny
	rts

text:	pla                   ; after the JSR: address, characters, 0
	sta ptr2
	pla
	sta ptr2+1
	jsr textnext
	sta ptr
	jsr textnext
	sta ptr+1
text1:	jsr textnext
	beq text2
	sec
	sbc #1
	ldy #0
	sta (ptr),y
	inc ptr
	bne text1
	inc ptr+1
	bne text1
text2:	lda ptr2+1
	pha
	lda ptr2
	pha
	rts
textnext: inc ptr2
	bne textnext2
	inc ptr2+1
textnext2: ldy #0
	lda (ptr2),y
	rts

; ---- keys
keys:
.if SIM=0
	lda CONSOL
	and #1
	bne keys2
	ldx #$5F
	lda #0
keys1:	sta passes,x          ; and errors and first
	dex
	bpl keys1
	sta seconds
	sta seconds+1
	sta seconds+2
	set COLPF2, $94
	jsr erase_errors
keys2:	lda SKSTAT
	and #4
	beq pressed
	set key, 0
	rts
pressed: lda key
	bne keys3
	inc key
	lda KBCODE
	and #$3F
	ldx #TESTS
keys4:	cmp codes,x
	beq found
	dex
	bpl keys4
keys3:	rts
found:	cpx #TESTS
	beq key_s
	lda enabled,x
	eor #1
	sta enabled,x
	cpx #SAMPLE
	bne notsample
	jmp play_samples
notsample: cpx #PICTURE
	bne notpicture
	sta V_CONTROL
	jmp clear_picture
notpicture: cpx #BLITTER
	bne keys3
	set V_BUSY, 0         ; stops it. The next result doesn't count
	set blit_fresh, 0
	jmp blit_wait
key_s:	lda sound
	eor #1
	sta sound
	jmp play_samples
codes:	.byte $1F, $1E, $1A, $18, $1D, $1B, $33, $3E
erase_errors:
	ldx #TESTS-1
erase1:	lda show_low,x
	sta ptr
	lda show_high,x
	sta ptr+1
	ldy #39
	lda #0
erase2:	sta (ptr),y
	dey
	cpy #27
	bne erase2
	dex
	bpl erase1
.endif
	rts

; ---- vertical blank. The OS, or the ROM of the simulation, has A, X and Y on the stack
vblank:	inc clock
	bne vblank2
	inc clock+1
vblank2: inc subframe
	lda $D014             ; PAL: these bits are 0
	and #$0E
	cmp #1
	lda subframe
	bcs ntsc
	cmp #50
	bcs second
	bcc vblank3
ntsc:	cmp #60
	bcc vblank3
second:	set subframe, 0
	sed
	ldx #0
second1: lda seconds,x
	clc
	adc #1
	sta seconds,x
	cmp #$60
	bne second2
	lda #0
	sta seconds,x
	inx
	cpx #3
	bne second1
second2: cld
vblank3: pla
	tay
	pla
	tax
	pla
	rti

; ---- the hardware
.segment "HIGH"
find_hardware:
	jsr text
	.word screen
	scr "VBXE + SAMPLES TORTURE TEST 1.3", 0
	lda V_CONTROL
	cmp #$10
	beq vbxe_ok
	jsr text
	.word screen+80
	scr "NO VBXE WITH THE FX CORE AT D640", 0
	sec
	rts
vbxe_ok: lda $D20C
	cmp #1
	bne nosamples
	set $D20C, $3F
	lda $D211
	sta tmp
	set $D20C, 0
	lda tmp
	and #$20
	bne samples_ok
nosamples: jsr text
	.word screen+80
	scr "NO POKEYMAX WITH SAMPLES", 0
	sec
	rts
samples_ok:
	set S_DMA, 0
	ldx #$50              ; is it 64KB?
	ldy #$A5
	jsr sample_poke
	ldx #$D0
	ldy #$5A
	jsr sample_poke
	set S_ADDR+1, $50
	set S_ADDR, 0
	lda S_INC
	cmp #$A5
	beq samples_64k
	jsr text
	.word screen+80
	scr "THE SAMPLE RAM MUST BE 64KB", 0
	sec
	rts
sample_poke: stx S_ADDR+1
	set S_ADDR, 0
	sty S_INC
	rts
samples_64k: jsr text
	.word screen+40
	scr "VBXE CORE", 0
	setw ptr, screen+50
	ldy #0
	lda V_XDL
	jsr hex
	jsr text
	.word screen+120
	scr "              ROUNDS   ERRS AT   OK GOT ", 0
	ldx #TESTS-1
names1:	stx tmp
	lda show_low,x
	sta ptr
	lda show_high,x
	sta ptr+1
	lda name_low,x
	sta ptr2
	lda name_high,x
	sta ptr2+1
	ldy #12
names2:	lda (ptr2),y
	sec
	sbc #1
	sta (ptr),y
	dey
	bpl names2
	dex
	bpl names1
	clc
	rts

; ---- what the tests need
make_rnd:                     ; 256 different bytes
	ldx #0
	lda #0
rnd1:	sta rnd,x
	sta tmp
	asl
	asl
	clc
	adc tmp               ; *5 + 57: all 256 come once
	clc
	adc #57
	inx
	bne rnd1
rnd2:	lda rnd,x             ; and less regular
	sta tmp
	lsr
	lsr
	lsr
	eor tmp
	sta rnd,x
	inx
	bne rnd2
	rts

make_samples:
	set S_DMA, 0
	sta S_IRQEN
	set S_ADDR, 0
	set strack, 3
samples1: ldx strack
	lda track_pages,x
	sta e_addr
	lda track_page,x
	sta S_ADDR+1
	set S_ADDR, 0
samples3: ldx S_ADDR+1
	ldy #0
samples2: jsr sample_byte
	sta S_INC
	iny
	bne samples2
	dec e_addr
	bne samples3
	dec strack
	bpl samples1
	set strack, 0
	set S_ADDR+1, >adpcm_data
	ldy #0
samples4: lda rnd,y
	sta S_INC
	iny
	bne samples4
	rts

make_vbxe:
	set V_CONTROL, 0
	set V_BUSY, 0
	set V_MEMC, $88       ; 4KB at $8000 for the 6502
	; bank 0: lists, XDL, font, ramp, text
	set V_MEMS, $80
	ldx #0
vbxe1:	lda lists,x
	sta window+v_lists,x
	lda lists+$100,x
	sta window+v_lists+$100,x
	lda xdl,x
	sta window+v_xdl,x
	lda FONT,x            ; the OS's font, and the same inverse
	sta window+v_font,x
	eor #$FF
	sta window+v_font+$400,x
	lda FONT+$100,x
	sta window+v_font+$100,x
	eor #$FF
	sta window+v_font+$500,x
	lda FONT+$200,x
	sta window+v_font+$200,x
	eor #$FF
	sta window+v_font+$600,x
	lda FONT+$300,x
	sta window+v_font+$300,x
	eor #$FF
	sta window+v_font+$700,x
	inx
	bne vbxe1
	set V_MEMS, $81
	ldx #0
vbxe2:	txa                   ; ramp of 512: $20-$3F
	and #$1F
	ora #$20
	sta window,x
	sta window+$100,x
	txa                   ; text: characters in order, and attributes $B0-$BF: $30-$3F on $B0-$BF
	lsr
	bcc vbxe4
	lsr
	and #$0F
	ora #$B0
vbxe4:	sta window+(v_text&$FFF),x
	sta window+(v_text&$FFF)+$100,x
	sta window+(v_text&$FFF)+$200,x
	sta window+(v_text&$FFF)+$300,x
	inx
	bne vbxe2
	ldx #0                ; the first line has words
	ldy #0
vbxe11:	lda overlay_text,y
	sec
	sbc #1
	sta window+(v_text&$FFF),x
	inx
	inx
	iny
	cpy #42
	bne vbxe11
	set V_MEMS, $88       ; the first cells of the map: PF0, PF1, PF2, attributes
	ldx #0
vbxe5:	lda #0
	sta window,x
	lda #$0C
	sta window+1,x
	txa
	asl
	and #$F0
	ora #$02
	sta window+2,x
	lda #$18
	sta window+3,x
	inx
	inx
	inx
	inx
	bne vbxe5
	set V_MEMS, $A0       ; source of the blitter: the first page. No 0 and not of $20-$3F
	ldx #0
vbxe6:	lda rnd,x
	ora #$41
	sta window,x
	inx
	bne vbxe6
	set V_MEMS, $D0       ; ANTIC's lines
	ldx #0
vbxe7:	txa
	and #$7F
	sta window,x
	sta window+$100,x
	inx
	bne vbxe7
	set V_BLIT, <(v_lists+(make_list-lists))
	set V_BLIT+1, >(v_lists+(make_list-lists))
	set V_BLIT+2, 0
	set V_BUSY, 1
	jsr blit_wait
	; palette 1: $20-$3F blue and green, $A0-$BF black, all others red
	set V_CSEL, 0
	set V_CSEL+1, 1
	tax
	ldx #0
vbxe8:	txa
	and #$E0
	cmp #$20
	beq vbxe9
	cmp #$A0
	beq vbxe12
	lda #$FF
vbxe12a: sta $D646
	lda #0
	sta $D647
	sta $D648
	beq vbxe10
vbxe12:	lda #0
	beq vbxe12a
vbxe9:	set $D646, 0
	txa
	and #$1F
	asl
	asl
	asl
	sta $D647
	eor #$FF
	sta $D648
vbxe10:	inx
	bne vbxe8
.ifdef WRONG_PIXEL            ; for the test bench: test 4 must see this
	set V_MEMS, $80+(v_picture>>12)
	set window+$700, $91
.endif
	setw V_XDL, v_xdl
	set V_XDL+2, ^v_xdl
	set V_PRIOR, $FF
	sta V_PRIOR+1
	sta V_PRIOR+2
	sta V_PRIOR+3
	set V_COLMASK, $DD    ; all but $20-$3F and $A0-$BF
	set V_MEMB, $54       ; ANTIC has $50000-$53FFF at $4000-$7FFF
	set $D654, 0
	rts

make_display:
	ldx #0
display1: lda antic,x
	sta dl,x
	inx
	cpx #antic_end-antic
	bne display1
	setw DLIST, dl
	set CHBASE, $E0
	set CHACTL, 2
	set COLPF1, $0E
	set COLPF2, $94
	set COLBK, 0
	lda #$22
.if SIM=0
display2: ldx VCOUNT
	cpx #124
	bne display2
.endif
	sta DMACTL
	rts

antic:	.byte $70, $70, $70
	.byte $42
	.word screen
	.byte 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2
	.byte $42
	.word $4000
	.byte 2, 2, 2, 2, 2, 2, 2, 2, 2
	.byte $41
	.word dl
antic_end:

show_low:
	.repeat TESTS, i
	.byte <(screen+160+i*40)
	.endrepeat
show_high:
	.repeat TESTS, i
	.byte >(screen+160+i*40)
	.endrepeat
overlay_text:
	scr "OVERLAY TEXT: THIS MUST BE EASY TO READ.  "
name0:	scr "1 SAMPLES  O "
name1:	scr "2 ADPCM    O "
name2:	scr "3 SAMP.RAM O "
name3:	scr "4 PICTURE  O "
name4:	scr "5 BLITTER  O "
name5:	scr "6 MEMAC    O "
name6:	scr "7 RAM      O "
name_low: .byte <name0, <name1, <name2, <name3, <name4, <name5, <name6
name_high: .byte >name0, >name1, >name2, >name3, >name4, >name5, >name6

; ---- blitter lists: source, step y, step x, destination, step y, step x, width, height, and, xor, collision mask, zoom, pattern, control
.macro bcb src, sy, sx, dst, dy, dx, w, h, am, xm, cm, zoom, pattern, ctrl
	.byte <(src), >(src), ^(src), <(sy), >(sy), <(sx), <(dst), >(dst), ^(dst), <(dy), >(dy), <(dx)
	.byte <(w-1), >(w-1), h-1, am, xm, cm, zoom, pattern, ctrl
.endmacro
next = 8
xorit = 5
lists:
list1:	bcb v_source, 256, 1, v_copy1, 256, 1, 256, ROWS*2, $FF, 0, 0, 0, 0, next             ; 32KB
	bcb v_source, 256, 1, v_copy1, 256, 1, 256, ROWS*2, $FF, 0, 0, 0, 0, next+xorit       ; now it must be 0
	bcb v_copy1, 256, 1, v_flag, 256, 1, 256, ROWS*2, $FF, 0, $FF, 0, 0, 1                ; anything else gives a collision
list2:	bcb v_source, 1, ROWS, v_copy2, 1, ROWS, 256, ROWS, $FF, 0, 0, 0, 0, next             ; 16KB in steps of 64
	bcb v_source, 256, 1, v_copy2, 256, 1, 256, ROWS, $FF, 0, 0, 0, 0, next+xorit
	bcb v_copy2, 256, 1, v_flag, 256, 1, 256, ROWS, $FF, 0, $FF, 0, 0, 1
list3:	bcb v_source+ROWS*256-1, -256, -1, v_copy3+ROWS*256-1, -256, -1, 256, ROWS, $FF, $5A, 0, 0, 0, next ; backwards, to an odd address
	bcb v_source, 256, 1, v_copy3, 256, 1, 256, ROWS, $FF, $5A, 0, 0, 0, next+xorit
	bcb v_copy3, 256, 1, v_flag, 256, 1, 256, ROWS, $FF, 0, $FF, 0, 0, 1
	.assert *-lists<=256, error, "the lists must start in a page"
; once: the picture, the rest of the map, the source, and what the collisions are with
make_list:
	bcb v_ramp, 1, 1, v_picture, 336, 1, 336, 160, $FF, 0, 0, 0, 0, next
	bcb v_map, 172, 1, v_map+172, 172, 1, 172, 63, $FF, 0, 0, 0, 0, next              ; each line from the last
	bcb v_source, 256, 1, v_source+256, 256, 1, 256, ROWS*2-1, $FF, $08, 0, 0, 0, next
	bcb 0, 0, 0, v_flag, 256, 1, 256, ROWS*2, 0, $E1, 0, 0, 0, 0
	.assert *-lists<=512, error, "too many lists"
	.res lists+512-*, 0

; ---- XDL
gmon = 2
mapon = 8
mapoff = 16
tmon = 1
rptl = 32
ovadr = 64
chbase = 256
mapadr = 512
mappar = 1024
ovatt = 2048
last = 32768
xdl:	.word gmon+mapoff+rptl+ovadr+ovatt             ; 136 lines, fetched but behind all
	.byte 135
	.faraddr v_picture
	.word 336
	.byte $12, 0
	.word gmon+mapon+rptl+ovadr+mapadr+mappar+ovatt ; 48 lines of 336 pixels, with a map for each line
	.byte 47
	.faraddr v_picture
	.word 336
	.faraddr v_map
	.word 172
	.byte 0, 0, 7, 0, $12, $FF
	.word last+tmon+mapoff+rptl+ovadr+chbase+ovatt        ; 3 lines of text
	.byte 23
	.faraddr v_text
	.word 168
	.byte v_font/2048, $12, $FF
	.res xdl+256-*, 0

.if SIM
.segment "FONT"
	.res 1024, $5A
.segment "VECTORS"
nmi:	pha                   ; as the OS does it
	txa
	pha
	tya
	pha
	jmp vblank
	.res 6
	.word nmi, start, start
.endif
