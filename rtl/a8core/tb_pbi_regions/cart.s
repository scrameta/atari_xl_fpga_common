; The cartridge of tb_pbi_regions, 8KB at $A000. The other banks have the same bytes xor bank*$11.
.setcpu "6502"
.org $A000
	.byte $5A,$C3
	.res $A100-*,$00
dlist:	.byte $70,$70,$70
	.byte $42,$00,$A2      ; text from the cartridge
	.byte $02,$02,$02,$02
	.byte $42,$00,$20      ; text from RAM
	.byte $02,$02,$02,$02
	.byte $4F,$00,$B0      ; graphics from the cartridge
	.byte $0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F,$0F
	.byte $41,<dlist,>dlist
	.res $A200-*,$00
	.repeat $B000-$A200,i
	.byte (i*7+i/40)&$FF
	.endrepeat
	; characters
	.repeat $400,i
	.byte (i*37+(i/8)*11)&$FF
	.endrepeat
	.res $BFFF-*,$00
	.byte $A5
