/*
 * Minimal SNES LoROM harness (GHDL VHPIDIRECT) for running gilyon/snes-tests
 * cputest-full.sfc / cputest-basic.sfc directly on the VHDL cpu_65816 core.
 */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>

static uint8_t  g_rom[512 * 1024];
static size_t   g_rom_size = 0;
static uint8_t  g_wram[128 * 1024];
static uint16_t g_vram[32768];
static uint16_t g_vaddr = 0;
static uint8_t  g_rdnmi_toggle = 0;
static int      g_key_phase = 0;
static int      g_fail_count = 0;
static int      g_done = 0;
static uint64_t g_cycles = 0;
static uint16_t g_last_test = 0xFFFF;

static void dump_tilemap_line(int row) {
	char line[33];
	int nonblank = 0;
	for (int col = 0; col < 32; col++) {
		uint8_t ch = (uint8_t)(g_vram[row * 32 + col] & 0xFF);
		if (ch >= 32 && ch < 127) {
			line[col] = (char)ch;
			if (ch != ' ') nonblank = 1;
		} else {
			line[col] = ' ';
		}
	}
	line[32] = '\0';
	if (nonblank) printf("  VRAM[%02d]: %s\n", row, line);
}

static void dump_screen(void) {
	for (int r = 0; r < 14; r++) dump_tilemap_line(r);
	fflush(stdout);
}

int snes_init(void) {
	const char *path = getenv("SNES_ROM");
	if (!path) {
		fprintf(stderr, "ERROR: SNES_ROM env var not set\n");
		return 0;
	}
	FILE *f = fopen(path, "rb");
	if (!f) {
		fprintf(stderr, "ERROR: cannot open %s\n", path);
		return 0;
	}
	g_rom_size = fread(g_rom, 1, sizeof(g_rom), f);
	fclose(f);
	memset(g_wram, 0, sizeof(g_wram));
	memset(g_vram, 0, sizeof(g_vram));
	g_vaddr = 0;
	g_rdnmi_toggle = 0;
	g_key_phase = 0;
	g_fail_count = 0;
	g_done = 0;
	g_cycles = 0;
	g_last_test = 0xFFFF;
	printf("SNES: loaded %s (%zu bytes)\n", path, g_rom_size);
	fflush(stdout);
	return 1;
}

int snes_bus(int addr, int q, int rwb, int vda, int vpa, int stopped) {
	g_cycles++;
	if (stopped) {
		uint16_t tnum = (uint16_t)(g_wram[0x10] | (g_wram[0x11] << 8));
		printf("SNES: CPU hit STP at cycle %llu (test_num=%04X, addr=%06X)!\n",
		       (unsigned long long)g_cycles, tnum, addr);
		dump_screen();
		g_fail_count++;
		g_done = 1;
		return 0;
	}

	if (!vda && !vpa) return 0xEA;

	uint8_t  bank = (uint8_t)((addr >> 16) & 0xFF);
	uint16_t ofs  = (uint16_t)(addr & 0xFFFF);

	if (rwb) {
		/* Bank 7E/7F WRAM */
		if (bank == 0x7E) return g_wram[ofs];
		if (bank == 0x7F) return g_wram[0x10000 + ofs];

		/* LoROM mirror low RAM & IO in banks 00..3F and 80..BF */
		if ((bank & 0x7F) <= 0x3F) {
			if (ofs < 0x2000) return g_wram[ofs];
			if (ofs == 0x4210) {
				g_rdnmi_toggle ^= 0x80;
				return g_rdnmi_toggle;
			}
			if (ofs == 0x4212) return 0x00;
			if (ofs == 0x4218) {
				/* wait_for_key in fail handler! Record failure and auto-press A to continue */
				if (g_key_phase == 0) {
					uint16_t tnum = (uint16_t)(g_wram[0x10] | (g_wram[0x11] << 8));
					g_fail_count++;
					printf("SNES TEST FAILED: test_num = 0x%04X (%u)\n", tnum, tnum);
					dump_screen();
					g_key_phase = 1;
					return 0x80; /* A pressed */
				} else {
					g_key_phase = 0;
					return 0x00; /* A released */
				}
			}
		}

		/* LoROM cartridge space ($8000..$FFFF, and $0000..$7FFF in banks 40..7D/C0..FF) */
		if (ofs >= 0x8000 || (bank & 0x7F) >= 0x40) {
			uint32_t rom_off = (((uint32_t)(bank & 0x7F)) << 15) | (ofs & 0x7FFF);
			if (g_rom_size > 0) rom_off %= (uint32_t)g_rom_size;
			return g_rom[rom_off];
		}
		return 0x00;
	} else {
		/* Write */
		if (bank == 0x7E) { g_wram[ofs] = (uint8_t)q; return 0; }
		if (bank == 0x7F) { g_wram[0x10000 + ofs] = (uint8_t)q; return 0; }
		if ((bank & 0x7F) <= 0x3F) {
			if (ofs < 0x2000) {
				g_wram[ofs] = (uint8_t)q;
				if (ofs == 0x11) {
					uint16_t tnum = (uint16_t)(g_wram[0x10] | (g_wram[0x11] << 8));
					g_last_test = tnum;
				}
				return 0;
			}
			if (ofs == 0x2116) { g_vaddr = (g_vaddr & 0xFF00) | (uint8_t)q; return 0; }
			if (ofs == 0x2117) { g_vaddr = (g_vaddr & 0x00FF) | ((uint16_t)(q & 0x7F) << 8); return 0; }
			if (ofs == 0x2118) {
				g_vram[g_vaddr & 0x7FFF] = (g_vram[g_vaddr & 0x7FFF] & 0xFF00) | (uint8_t)q;
				/* Check if "Success" has been written at $32..$38 */
				if ((g_vaddr & 0x7FFF) == 0x38 &&
				    (g_vram[0x32] & 0xFF) == 'S' &&
				    (g_vram[0x33] & 0xFF) == 'u' &&
				    (g_vram[0x38] & 0xFF) == 's') {
					g_done = 1;
				}
				/* Check "Invalid test order" at $A1 */
				if ((g_vaddr & 0x7FFF) == 0xA8 &&
				    (g_vram[0xA1] & 0xFF) == 'I' &&
				    (g_vram[0xA2] & 0xFF) == 'n') {
					printf("SNES: Invalid test order!\n");
					dump_screen();
					g_fail_count++;
					g_done = 1;
				}
				return 0;
			}
			if (ofs == 0x2119) {
				g_vram[g_vaddr & 0x7FFF] = (g_vram[g_vaddr & 0x7FFF] & 0x00FF) | ((uint16_t)(q & 0xFF) << 8);
				g_vaddr = (g_vaddr + 1) & 0x7FFF;
				return 0;
			}
			if (ofs == 0x420B && (q & 1)) {
				/* Clear tilemap on DMA0 clear */
				if (g_vaddr == 0) memset(g_vram, 0, 0x1000);
				return 0;
			}
		}
		return 0;
	}
}

int snes_is_done(void) {
	if (g_cycles > 50000000ULL) {
		printf("SNES: TIMEOUT after %llu cycles (last_test=0x%04X)\n",
		       (unsigned long long)g_cycles, g_last_test);
		dump_screen();
		g_fail_count++;
		return 1;
	}
	return g_done;
}

int snes_finish(void) {
	printf("========================================\n");
	printf("SNES CPUTEST FINISHED in %llu cycles (last_test=0x%04X, failures=%d)\n",
	       (unsigned long long)g_cycles, g_last_test, g_fail_count);
	dump_screen();
	printf("========================================\n");
	fflush(stdout);
	return g_fail_count;
}
