; PROG: 1 every mode with players, scrolling and DLIs, 2 an interlaced field on NTSC, 3 DMACTL width 0 inside the picture
; ROM $C000-$FFFF
DMACTL=$D400
CHACTL=$D401
DLISTL=$D402
HSCROL=$D404
VSCROL=$D405
PMBASE=$D407
CHBASE=$D409
WSYNC=$D40A
VCOUNT=$D40B
NMIEN=$D40E
.org $C000
font: .repeat 128,i
 .byte i,(i*3)&255,255-i,$18|i,(i*7)&255,$3C,$66^i,i*2
.endrepeat
screen: .repeat 1024,i
 .byte <(i*13+(i>>8))
.endrepeat
pm: .repeat 2048,i
 .byte <(i*5+(i>>3)+1)
.endrepeat
.res $D800-*,0 ; the chips are at $D000-$D7FF
.if PROG=1
dl: .byte $70,$F0
 .byte $42,<screen,>screen,$82,$43,<screen,>screen,$C4,<screen,>screen,5,$46,<screen,>screen,$87
 .byte $58,<screen,>screen,$19,$9A,$1B,$5C,<screen,>screen,$1D,$9E,$1E,$1F,$1F
 .byte $20|$42,<screen,>screen,$22,$82,$52,<screen,>screen,$12,$0F,$0F,$8F,$41,<dl,>dl
.elseif PROG=2
dl: .byte $70,$70,$70
; 226 lines, so that hires goes on through the vertical sync
.repeat 3,i
 .byte $4F,<screen,>screen
 .repeat 79-i/2*14
 .byte $F
 .endrepeat
.endrepeat
 .byte $41,<dl,>dl
.else
dl: .byte $70,$70,$70,$4F,<screen,>screen
 .repeat 79
 .byte $F
 .endrepeat
 .byte $42,<screen,>screen,2,2,$E,$E,$E,$E,$18,$A,$4,$4,6,6,2,2
 .byte $41,<dl,>dl
.endif
start: sei
 cld
 ldx #$FF
 txs
 lda #0
 sta NMIEN
 sta $80
 sta $81
 ldx #$1E
clr: sta $D000,x
 dex
 bpl clr
 ldx #8
col: lda colours,x
 sta $D012,x
 dex
 bpl col
 lda #<dl
 sta DLISTL
 lda #>dl
 sta DLISTL+1
 lda #>font
 sta CHBASE
 lda #2
 sta CHACTL
 lda #5
 sta HSCROL
 lda #3
 sta VSCROL
.if PROG=1
 lda #>pm
 sta PMBASE
 lda #3
 sta $D01D
 lda #$50
 sta $D000
 lda #$78
 sta $D001
 lda #$A3
 sta $D002
 lda #$C0
 sta $D003
 lda #$60
 sta $D004
 lda #$1
 sta $D008
 lda #$24
 sta $D01B
w1: lda VCOUNT
 cmp #124
 bne w1
 lda #$3E
 sta DMACTL
 lda #$C0
 sta NMIEN
main: inc $82 ; the 6502 is never at the same place
 ldx $82
 bne main
 jmp main
.elseif PROG=2
.macro waitline n
.local w
w: lda VCOUNT
 cmp #n
 bne w
.endmacro
 waitline 4
frame: lda #$23
 sta DMACTL
 inc $80
 lda $80
 and #1
 beq even
; line 251 begins with the playfield on, which keeps the vertical sync away until the middle of the line
 waitline 125
 lda #$23     ; line 250. Wide, or GTIA sees the horizontal blank 14 colour clocks early and moves its sync
 sta DMACTL
 sta WSYNC
 ldx #9
d1: dex
 bne d1
 lda #$20
 sta DMACTL
 jmp done
even: waitline 124
 lda #$20
 sta DMACTL
done: waitline 2
 jmp frame
.else
 lda #>pm
 sta PMBASE
 lda #3
 sta $D01D
 lda #$60
 sta $D000
 lda #$90
 sta $D001
w3: lda VCOUNT
 cmp #124
 bne w3
 lda #$3E
 sta DMACTL
k0: lda VCOUNT
 cmp #40
 bne k0
 lda #$3C      ; width 0. Display list and players stay on
 sta WSYNC
 sta DMACTL
; a kernel without WSYNC: each turn is one line if only players, display list and refresh take cycles
 ldy #120
k: sty $D01A
 sty $D012
 nop
 ldx #9
k2: dex
 bne k2
 nop
 nop
 nop
 nop
 dey
 bne k
 lda VCOUNT
 sta $600
k4: lda VCOUNT
 cmp #112
 bne k4
 lda #$3E
 sta WSYNC
 sta DMACTL
 lda #0
 sta $D01A
 jmp k0
.endif
colours: .byte $38,$58,$98,$C8,$28,$CA,$94,$46,$00
nmi: bit $D40F
 bpl vbi
 pha
 txa
 pha
 ldx $81
 lda vals,x
 sta WSYNC
 sta $D01A
 sta $D017
 eor #$40
 sta $D000
 txa
 and #3
 sta $D01B
 inc $81
 pla
 tax
 pla
 rti
vbi: pha
 sta $D40F
 lda #0
 sta $81
 inc $80
 lda $80
 and #15
 sta HSCROL
 and #7
 sta VSCROL
 pla
 rti
vals: .byte $12,$34,$56,$78,$9A,$BC,$DE,$F0,$14,$36,$58,$7A,$9C,$BE,$D0,$F2
.res $FFFA-*,0
.word nmi,start,nmi
