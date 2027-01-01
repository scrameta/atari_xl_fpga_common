/*
 * Minimal Atari 800XL + 65C816 linear RAM harness (GHDL VHPIDIRECT)
 * for running Avery Lee's Acid800 standalone CPU tests (.xex) directly
 * on the VHDL cpu_65816 core.
 */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>

#define MEM_BANKS 16
static uint8_t  g_ram[MEM_BANKS * 65536];
static uint8_t  g_os_rom[16384]; /* $C000..$FFFF */

/* Minimal Atari hardware registers */
static uint8_t  g_portb = 0xFF;  /* bit 0: 1=OS ROM enabled, 0=RAM at $C000..$FFFF */
static uint8_t  g_ddrb  = 0xFF;
static uint8_t  g_pbctl = 0x3C;  /* bit 2: 1=PORTB, 0=DDRB */
static uint8_t  g_irqen = 0x00;
static uint8_t  g_nmien = 0x00;
static uint8_t  g_nmist = 0x00;
static uint8_t  g_dmactl = 0x00;

/* ANTIC timing (NTSC: 114 cycles/line, 262 lines/frame) */
static int      g_hpos = 0;
static int      g_scanline = 0;
static int      g_wsync_halt = 0;

/* Run status */
static uint64_t g_cycles = 0;
static int      g_done = 0;
static int      g_result = -1; /* 0=PASS, 1=SKIP, 0x80=FAIL */
static int      g_irq_n = 1;
static int      g_nmi_n = 1;
static int      g_rdy_in = 1;
static uint16_t g_run_addr = 0x2000;

static void install_os_stub(void) {
	memset(g_os_rom, 0xEA, sizeof(g_os_rom));

	/* Helper to write into OS ROM ($C000..$FFFF) */
	#define OS(addr, val) g_os_rom[(addr) - 0xC000] = (val)

	/* CIOV ($E456): LDY #$01; RTS */
	OS(0xE456, 0xA0); OS(0xE457, 0x01); OS(0xE458, 0x60);

	/* E: PUTBYTE stub ($F100): STA $D5FF; LDY #$01; RTS */
	OS(0xF100, 0x8D); OS(0xF101, 0xFF); OS(0xF102, 0xD5);
	OS(0xF103, 0xA0); OS(0xF104, 0x01); OS(0xF105, 0x60);

	/* Reset bootstrap ($F200): JMP run_addr */
	OS(0xF200, 0x4C);
	OS(0xF201, (uint8_t)(g_run_addr & 0xFF));
	OS(0xF202, (uint8_t)(g_run_addr >> 8));

	/* Emulation IRQ handler ($F300): JMP ($0216) (VIMIRQ) */
	OS(0xF300, 0x6C); OS(0xF301, 0x16); OS(0xF302, 0x02);

	/* Emulation NMI handler ($F310): BIT $D40F; BPL vbi; JMP ($0200); vbi: RTI */
	OS(0xF310, 0x2C); OS(0xF311, 0x0F); OS(0xF312, 0xD4);
	OS(0xF313, 0x10); OS(0xF314, 0x03);
	OS(0xF315, 0x6C); OS(0xF316, 0x00); OS(0xF317, 0x02);
	OS(0xF318, 0x40); /* RTI */

	/* Hardware vectors */
	OS(0xFFFA, 0x10); OS(0xFFFB, 0xF3); /* Emu NMI */
	OS(0xFFFC, 0x00); OS(0xFFFD, 0xF2); /* RESET */
	OS(0xFFFE, 0x00); OS(0xFFFF, 0xF3); /* Emu IRQ/BRK */

	#undef OS

	/* Minimal OS database in Bank 0 RAM */
	g_ram[0x0340] = 0x00; /* ICHID = 0 (open E:) */
	g_ram[0x0346] = 0xFF; /* ICPTL = $F100 - 1 = $F0FF */
	g_ram[0x0347] = 0xF0; /* ICPTH */
	g_ram[0x0216] = 0x18; /* default VIMIRQ -> $F318 (RTI) */
	g_ram[0x0217] = 0xF3;
	g_ram[0x0222] = 0x18; /* default VVBLKI -> $F318 (RTI) */
	g_ram[0x0223] = 0xF3;
	g_ram[0x0200] = 0x18; /* default VDSLST -> $F318 (RTI) */
	g_ram[0x0201] = 0xF3;
}

static int load_xex(const char *path) {
	FILE *f = fopen(path, "rb");
	if (!f) {
		fprintf(stderr, "ERROR: cannot open %s\n", path);
		return 0;
	}
	fseek(f, 0, SEEK_END);
	long sz = ftell(f);
	fseek(f, 0, SEEK_SET);
	uint8_t *buf = (uint8_t *)malloc((size_t)sz);
	if (!buf) { fclose(f); return 0; }
	if (fread(buf, 1, (size_t)sz, f) != (size_t)sz) {
		free(buf);
		fclose(f);
		return 0;
	}
	fclose(f);

	long pos = 0;
	while (pos + 2 <= sz) {
		if (buf[pos] == 0xFF && buf[pos + 1] == 0xFF) {
			pos += 2;
			continue;
		}
		if (pos + 4 > sz) break;
		uint16_t start = (uint16_t)(buf[pos] | (buf[pos + 1] << 8));
		uint16_t end   = (uint16_t)(buf[pos + 2] | (buf[pos + 3] << 8));
		pos += 4;
		int len = (int)end - (int)start + 1;
		if (len < 0 || pos + len > sz) break;
		memcpy(&g_ram[start], &buf[pos], (size_t)len);
		pos += len;
	}
	free(buf);

	g_run_addr = (uint16_t)(g_ram[0x02E0] | (g_ram[0x02E1] << 8));
	if (g_run_addr == 0) g_run_addr = 0x2000;
	return 1;
}

int acid_init(void) {
	const char *path = getenv("ACID_XEX");
	if (!path) {
		fprintf(stderr, "ERROR: ACID_XEX env var not set\n");
		return 0;
	}
	memset(g_ram, 0, sizeof(g_ram));
	g_portb = 0xFF;
	g_ddrb  = 0xFF;
	g_pbctl = 0x3C;
	g_irqen = 0x00;
	g_nmien = 0x00;
	g_nmist = 0x00;
	g_dmactl = 0x00;
	g_hpos = 0;
	g_scanline = 0;
	g_wsync_halt = 0;
	g_cycles = 0;
	g_done = 0;
	g_result = -1;
	g_irq_n = 1;
	g_nmi_n = 1;
	g_rdy_in = 1;

	if (!load_xex(path)) return 0;
	install_os_stub();

	printf("=== ACID800: %s (run=$%04X) ===\n", path, g_run_addr);
	fflush(stdout);
	return 1;
}

int acid_bus(int addr, int q, int rwb, int vda, int vpa, int y_reg, int stopped) {
	g_cycles++;

	/* Advance ANTIC scanline counters (114 cycles/line, 262 lines/frame) */
	g_hpos++;
	if (g_hpos >= 114) {
		g_hpos = 0;
		g_scanline++;
		if (g_scanline >= 262) g_scanline = 0;
	}

	/* Release WSYNC halt at hpos 105 */
	if (g_wsync_halt && g_hpos == 105) {
		g_wsync_halt = 0;
	}

	/* Model ANTIC's 9 DRAM refresh DMA cycles per scanline (hpos 25,29,33,37,41,45,49,53,57) */
	int is_refresh = (g_hpos >= 25 && g_hpos <= 57 && ((g_hpos - 25) % 4 == 0));
	g_rdy_in = (g_wsync_halt || is_refresh) ? 0 : 1;

	/* VBI NMI pulse at scanline 248, hpos 7 */
	if (g_scanline == 248 && g_hpos == 7) {
		g_nmist |= 0x40;
		if (g_nmien & 0x40) g_nmi_n = 0;
	} else {
		g_nmi_n = 1;
	}

	/* POKEY SEROC IRQ (bit 3 of IRQEN) */
	g_irq_n = (g_irqen & 0x08) ? 0 : 1;

	if (stopped) {
		printf("\nACID800: CPU hit STP unexpectedly!\n");
		g_result = 0x80;
		g_done = 1;
		return 0xEA;
	}

	/* Intercept Acid800 _testEnd ($001D93) on opcode fetch */
	if (g_rdy_in && vda && vpa && rwb && addr == 0x001D93) {
		g_result = y_reg & 0xFF;
		g_done = 1;
		return 0xEA;
	}

	if (!vda && !vpa) return 0xEA;
	if (!rwb && !g_rdy_in) return 0;

	uint8_t  bank = (uint8_t)((addr >> 16) & 0xFF);
	uint16_t ofs  = (uint16_t)(addr & 0xFFFF);

	/* Bank 0 hardware I/O ($D000..$D7FF) */
	if (bank == 0 && ofs >= 0xD000 && ofs <= 0xD7FF) {
		if (rwb) {
			/* Hardware reads */
			if ((ofs & 0xFF00) == 0xD000) return 0x0F; /* GTIA (PAL=NTSC, no collisions) */
			if ((ofs & 0xFF00) == 0xD200) {
				uint8_t r = (uint8_t)(ofs & 0x0F);
				if (r == 0x0E) { /* IRQST: bit 3 low when SEROC enabled */
					return (g_irqen & 0x08) ? 0xF7 : 0xFF;
				}
				if (r == 0x0F) return 0xFF; /* SKSTAT */
				return 0xFF;
			}
			if ((ofs & 0xFF00) == 0xD300) {
				uint8_t r = (uint8_t)(ofs & 0x03);
				if (r == 0x01) return (g_pbctl & 0x04) ? g_portb : g_ddrb;
				if (r == 0x03) return g_pbctl;
				return 0xFF;
			}
			if ((ofs & 0xFF00) == 0xD400) {
				uint8_t r = (uint8_t)(ofs & 0x0F);
				if (r == 0x0B) return (uint8_t)(g_scanline >> 1); /* VCOUNT */
				if (r == 0x0F) return g_nmist | 0x1F;             /* NMIST */
				return 0xFF;
			}
			return 0xFF;
		} else {
			/* Hardware writes */
			if (ofs == 0xD5FF) {
				uint8_t ch = (uint8_t)q;
				if (ch == 0x9B) putchar('\n');
				else if (ch >= 32 && ch < 127) putchar((char)ch);
				fflush(stdout);
				return 0;
			}
			if ((ofs & 0xFF00) == 0xD200) {
				uint8_t r = (uint8_t)(ofs & 0x0F);
				if (r == 0x0E) {
					g_irqen = (uint8_t)q;
					g_irq_n = (g_irqen & 0x08) ? 0 : 1;
				}
				return 0;
			}
			if ((ofs & 0xFF00) == 0xD300) {
				uint8_t r = (uint8_t)(ofs & 0x03);
				if (r == 0x01) {
					if (g_pbctl & 0x04) g_portb = (uint8_t)q;
					else g_ddrb = (uint8_t)q;
				}
				if (r == 0x03) g_pbctl = (uint8_t)q;
				return 0;
			}
			if ((ofs & 0xFF00) == 0xD400) {
				uint8_t r = (uint8_t)(ofs & 0x0F);
				if (r == 0x00) g_dmactl = (uint8_t)q;
				if (r == 0x0A) {
					/* WSYNC: halt CPU until hpos 105 */
					if (g_hpos < 105) {
						g_wsync_halt = 1;
						g_rdy_in = 0;
					}
				}
				if (r == 0x0E) g_nmien = (uint8_t)q;
				if (r == 0x0F) g_nmist = 0x00; /* NMIRES */
				return 0;
			}
			return 0;
		}
	}

	/* Bank 0 OS ROM at $C000..$FFFF when PORTB bit 0 = 1 */
	if (bank == 0 && ofs >= 0xC000 && (g_portb & 0x01)) {
		if (rwb) return g_os_rom[ofs - 0xC000];
		return 0; /* writes to ROM ignored */
	}

	/* Linear RAM (16 banks = 1 MB) */
	if (bank < MEM_BANKS) {
		uint32_t idx = ((uint32_t)bank << 16) | ofs;
		if (rwb) return g_ram[idx];
		g_ram[idx] = (uint8_t)q;
		return 0;
	}

	return 0xFF;
}

int acid_get_pin(int which) {
	if (which == 0) return g_irq_n;
	if (which == 1) return g_nmi_n;
	if (which == 2) return g_rdy_in;
	return 1;
}

int acid_is_done(void) {
	if (g_cycles > 20000000ULL) {
		printf("\nACID800: TIMEOUT after %llu cycles\n", (unsigned long long)g_cycles);
		g_result = 0x80;
		return 1;
	}
	return g_done;
}

int acid_finish(void) {
	const char *status = (g_result == 0) ? "PASS" : (g_result == 0x80 ? "FAIL" : "SKIP");
	printf("--- ACID800 RESULT: %s (code=0x%02X, cycles=%llu) ---\n",
	       status, g_result & 0xFF, (unsigned long long)g_cycles);
	fflush(stdout);
	return (g_result == 0) ? 0 : 1;
}
