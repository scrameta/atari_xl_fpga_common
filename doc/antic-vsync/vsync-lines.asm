; vsync-lines: finds the lines in which ANTIC sends vertical sync, without a scope. See README.md.
;
; Build: ca65 vsync-lines.asm -o vsync-lines.o && ld65 -C vsync-lines.cfg -o vsync-lines.xex vsync-lines.o
;
; When the last display list instruction is a hires one, ANTIC keeps the picture on in the vertical blank for as long as
; DMACTL has a playfield width. GTIA then gets AN=111 instead of 01x in the blank lines, and 101 instead of 001 in the
; vertical sync lines. In GTIA mode 10 these are COLPF3 and COLPF1, so a player's collisions tell one from the other.
; Each frame does this in one line only, so at most one of the three sync lines is lost and the TV stays in step.

.ifndef PASSES
PASSES = 8              ; frames for each line
.endif
ROWS   = 14             ; lines tested

HPOSP0 = $D000
P0PF   = $D004          ; read
SIZEP0 = $D008
GRAFP0 = $D00D
COLPM0 = $D012
COLPF1 = $D017
COLPF2 = $D018
COLPF3 = $D019
COLBK  = $D01A
PRIOR  = $D01B
GRACTL = $D01D
HITCLR = $D01E
CONSOL = $D01F
IRQEN  = $D20E
DMACTL = $D400
CHACTL = $D401
DLISTL = $D402
DLISTH = $D403
CHBASE = $D409
WSYNC  = $D40A
VCOUNT = $D40B
NMIEN  = $D40E

screen = $4000
blank  = $4400          ; an empty line of mode F

ptr    = $80
src    = $82
row    = $84
pass   = $85
maxv   = $86
first  = $87            ; low byte of the first line tested (they are all 200 to 299)
line   = $88
count  = $89
nsync  = $8A
bad    = $8B
sync1  = $8C            ; row of the first sync line
tmp    = $8D
anyb   = $90            ; ROWS bytes: collisions seen in any pass
allb   = $A0            ; ROWS bytes: collisions seen in every pass

; text in screen codes, ended by $FF
.macro text str
    .repeat .strlen(str), i
        .byte .strat(str, i) - 32
    .endrepeat
    .byte $FF
.endmacro
.macro print address, r, c
    ldx #<(screen + 40*(r) + (c))
    ldy #>(screen + 40*(r) + (c))
    stx ptr
    sty ptr+1
    ldx #<(address)
    ldy #>(address)
    jsr puts
.endmacro

.segment "HEADER"
    .word $FFFF, start, last-1
.segment "TRAILER"
    .word $02E0, $02E1, start

.code
start:
    sei
    cld
    lda #0
    sta NMIEN
    sta IRQEN
    sta DMACTL
    sta GRACTL
    sta COLPM0
    sta COLPF3
    sta COLBK
    jsr normal
    lda #$94
    sta COLPF2
    lda #2
    sta CHACTL
    lda #$E0
    sta CHBASE
    lda #$78
    sta HPOSP0          ; 32 colour clocks in the middle of the line
    lda #3
    sta SIZEP0

    ldx #0              ; clear the screen
    txa
clear:
    sta screen,x
    sta screen+$100,x
    sta screen+$200,x
    sta screen+$300,x
    sta blank,x
    inx
    bne clear

    ; 262 or 312 lines: VCOUNT goes to 130 or 155
    sta maxv
    ldy #40             ; some 6 frames
most:
    lda VCOUNT
    cmp maxv
    bcc less
    sta maxv
less:
    inx
    bne most
    dey
    bne most
    print t_title, 0, 1
    lda maxv
    cmp #140
    bcs pal
    lda #<248
    sta first
    print t_ntsc, 2, 1
    jmp known
pal:
    lda #<272
    sta first
    print t_pal, 2, 1
known:
    print t_testing, 4, 1

    ldx #ROWS-1
init:
    lda #0
    sta anyb,x
    lda #$FF
    sta allb,x
    dex
    bpl init

    ; the measurement
    lda #PASSES
    sta pass
passes:
    lda #0
    sta row
rows:
    jsr measure
    inc row
    lda row
    cmp #ROWS
    bne rows
    dec pass
    bne passes

    ; the report
    print t_lines, 4, 1
    lda #0
    sta row
    sta nsync
    sta bad
    lda #<(screen+40*6+1)
    sta ptr
    lda #>(screen+40*6+1)
    sta ptr+1
report:
    ldx #<t_line
    ldy #>t_line
    jsr puts
    lda row
    clc
    adc first
    ldy #5
    jsr number
    ldx row
    ldy #19
    lda anyb,x
    jsr hex
    ldy #22
    lda allb,x
    jsr hex
    ldx row
    lda anyb,x
    cmp allb,x
    bne strange
    cmp #2
    beq sync
    cmp #8
    bne strange
    ldx #<t_blank
    ldy #>t_blank
    bne show            ; always
strange:
    inc bad
    ldx #<t_strange
    ldy #>t_strange
    bne show
sync:
    lda nsync
    bne more
    stx sync1
more:
    txa                 ; the sync lines must follow each other
    sec
    sbc nsync
    cmp sync1
    beq joined
    inc bad
joined:
    inc nsync
    ldx #<t_sync
    ldy #>t_sync
show:
    lda #9
    jsr puts_at
    lda ptr
    clc
    adc #40
    sta ptr
    bcc same
    inc ptr+1
same:
    inc row
    lda row
    cmp #ROWS
    bne report

    lda bad
    bne unclear
    lda nsync
    beq unclear
    print t_result, 21, 1
    lda sync1
    clc
    adc first
    ldy #26
    jsr number
    lda sync1
    clc
    adc first
    clc
    adc nsync
    sec
    sbc #1
    ldy #33
    jsr number
    jmp ask
unclear:
    print t_unclear, 21, 1
ask:
    print t_photo, 23, 1
    print t_again, 24, 1

    ; from here on the picture is an ordinary one
vb: lda VCOUNT
    cmp #124
    bne vb
    lda #<list
    sta DLISTL
    lda #>list
    sta DLISTH
    lda #$22
    sta DMACTL
done:
    lda CONSOL
    lsr a
    bcs done
    jmp start

; One frame, with the playfield on in one line of the vertical blank
measure:
    lda row
    clc
    adc first
    sec
    sbc #<247           ; lines from 247 to the tested one
    sta count

    ; the top of the frame
top:
    lda VCOUNT
    cmp #2
    bne top
    lda #<testlist
    sta DLISTL
    lda #>testlist
    sta DLISTH
    lda #$22
    sta DMACTL

bottom:                 ; lines 242 to 246 are empty: get GTIA ready
    lda VCOUNT
    cmp #121
    bne bottom
    lda #$80
    sta PRIOR           ; mode 10
    lda #0
    sta COLPF1
    lda #$FF
    sta GRAFP0
l246:
    lda VCOUNT
    cmp #123
    bne l246
    ldy count
    sta WSYNC           ; goes on at the end of 246
    sta WSYNC           ; and of 247, the hires line
    lda #0
    sta DMACTL
    dey
    beq on
skip:
    sta WSYNC
    dey
    bne skip
on: nop                 ; to the start of the tested line, left of the picture
    nop
    nop
    nop
    lda #$23            ; the whole width, else GTIA's line counter is moved
    sta DMACTL
    sta HITCLR
    sta WSYNC           ; goes on right of the picture
    ldx P0PF
    lda #0
    nop
    sta DMACTL
    txa
    and #$0F
    sta tmp
    ldx row
    ora anyb,x
    sta anyb,x
    lda tmp
    and allb,x
    sta allb,x

normal:                 ; GTIA as the text needs it
    lda #0
    sta PRIOR
    sta GRAFP0
    lda #$0E
    sta COLPF1
    rts

; Text at x/y to ptr, or to ptr+a
puts:
    lda #0
puts_at:
    stx src
    sty src+1
    clc
    adc ptr
    sta dest+1
    lda ptr+1
    adc #0
    sta dest+2
    ldy #0
char:
    lda (src),y
    cmp #$FF
    beq end
dest:
    sta screen,y        ; the address is filled in above
    iny
    bne char
end:
    rts

; a = low byte of a line from 200 to 299 (256 and up have wrapped), to ptr+y
number:
    sec
    sbc #200            ; right for both, modulo 256
    ldx #'0'-32-1
    pha
    lda #'2'-32
    sta (ptr),y
    iny
    pla
    sec
tens:
    inx
    sbc #10
    bcs tens
    adc #10+'0'-32
    pha
    txa
    sta (ptr),y
    iny
    pla
    sta (ptr),y
    rts

; a = 0 to 15, to ptr+y
hex:
    ora #'0'-32
    cmp #'9'-32+1
    bcc digit
    adc #6
digit:
    sta (ptr),y
    rts

t_title:   text "ANTIC VERTICAL SYNC LINES  1.0"
t_ntsc:    text "THIS ANTIC IS NTSC, 262 LINES"
t_pal:     text "THIS ANTIC IS PAL, 312 LINES"
t_testing: text "TESTING. THE PICTURE MAY SHAKE"
t_lines:   text "WHAT ANTIC SENDS IN EACH LINE:"
t_line:    text "LINE"
t_blank:   text "BLANK"
t_sync:    text "SYNC <--"
t_strange: text "???"
t_result:  text "VERTICAL SYNC IS IN LINES     TO"
t_unclear: text "NO CLEAR RESULT. A PHOTO STILL HELPS"
t_photo:   text "PLEASE SEND A PHOTO OF THIS SCREEN"
t_again:   text "START: TEST AGAIN"

.segment "LISTS"        ; a display list can't cross 1K
testlist:               ; 8 to 31 blank, 25 lines of text, blank, and 247 is a hires line and the last instruction
    .byte $70, $70, $70, $42, <screen, >screen
    .res 24, $02
    .byte $70, $60, $4F, <blank, >blank
list:
    .byte $70, $70, $70, $42, <screen, >screen
    .res 24, $02
    .byte $41, <list, >list
last:
