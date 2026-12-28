; colour-timing: colour register and PRIOR bit 5 write timing, seen on GTIA LUM3
; Listing of what build.py produces. The xex was built by build.py, not from this file.
        org $2000
start   sei
        cld
        lda #0
        sta $d40e       ; NMIEN
        sta $d20e       ; IRQEN
wait    lda $d40b       ; VCOUNT
        cmp #124
        bne wait
        lda #0
        sta $d400       ; DMACTL: no display DMA, so only refresh steals cycles
        sta $d01d       ; GRACTL
        sta $d00f       ; GRAFP2
        sta $d010       ; GRAFP3
        sta $d011       ; GRAFM
        sta $d012       ; COLPM0 = black
        ldx #3
clr     sta $d000,x     ; HPOSP0-3
        dex
        bpl clr
        lda #0
        sta $d004       ; HPOSM0-3
        sta $d005
        sta $d006
        sta $d007
        lda #$88
        sta $d000       ; players 0 and 1 on top of each other
        sta $d001
        lda #1
        sta $d008       ; double width, 16 colour clocks
        sta $d009
        lda #$ff
        sta $d00d       ; solid
        sta $d00e
        lda #$0e
        sta $d013       ; COLPM1 = white
        sta $d01a       ; COLBK = white
loop    sta $d40a       ; WSYNC
        lda #$21
        sta $d01b       ; PRIOR: mode 8, bit 5 on, so players mix to white
        lda #$01
        ldx #$c1
        ldy #$0e
        :26 nop
        stx $d01a       ; COLBK to luma 0          first fall
        sta $d01b       ; bit 5 off, player 0 only second fall
        sty $d01a       ; COLBK back to white, hidden behind the players
        stx $d01b       ; mode 11, black border    third fall
        jmp loop
