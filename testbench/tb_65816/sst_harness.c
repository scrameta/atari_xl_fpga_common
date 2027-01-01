/*
 * Fast VHPIDIRECT harness for SingleStepTests/65816 in GHDL.
 * Streams JSON test files directly into the VHDL testbench and verifies
 * every bus cycle (addr, data, VDA/VPA/VPB/RWB/E/M/X/MLB) and final
 * architectural + RAM state.
 */

#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <ctype.h>
#include <dirent.h>

#define MAX_RAM_INIT  4096
#define MAX_RAM_FINAL 4096
#define MAX_CYCLES    16384
#define MAX_FILES     512

typedef struct {
	int32_t addr;   /* -1 for null (WAI/STP halt sentinel) */
	int32_t val;    /* -1 for null (inactive read bus) */
	char    pins[9]; /* 8 chars + NUL: dpvremxl */
} cycle_t;

typedef struct {
	uint32_t pc, s, p, a, x, y, dbr, d, pbr, e;
	uint32_t ram_addr[MAX_RAM_INIT];
	uint8_t  ram_val[MAX_RAM_INIT];
	int      ram_count;
} cpu_state_t;

typedef struct {
	char        name[64];
	cpu_state_t init;
	cpu_state_t fin;
	cycle_t     cycles[MAX_CYCLES];
	int         num_cycles;
} test_case_t;

/* Simple hash map for 24-bit sparse RAM (cleared per test via generation tag) */
#define HASH_SIZE 32768
#define HASH_MASK (HASH_SIZE - 1)
static uint32_t g_ram_key[HASH_SIZE];
static uint8_t  g_ram_val[HASH_SIZE];
static uint32_t g_ram_gen[HASH_SIZE];
static uint32_t g_gen = 0;

static void ram_reset(void) {
	g_gen++;
	if (g_gen == 0) {
		memset(g_ram_gen, 0, sizeof(g_ram_gen));
		g_gen = 1;
	}
}

static void ram_write(uint32_t addr, uint8_t val) {
	uint32_t h = (addr * 2654435761u) & HASH_MASK;
	while (g_ram_gen[h] == g_gen && g_ram_key[h] != addr) {
		h = (h + 1) & HASH_MASK;
	}
	g_ram_gen[h] = g_gen;
	g_ram_key[h] = addr;
	g_ram_val[h] = val;
}

static uint8_t ram_read(uint32_t addr) {
	uint32_t h = (addr * 2654435761u) & HASH_MASK;
	while (g_ram_gen[h] == g_gen) {
		if (g_ram_key[h] == addr) return g_ram_val[h];
		h = (h + 1) & HASH_MASK;
	}
	return 0x55;
}

/* File list & streaming state */
static char   g_dir[1024];
static char   g_files[MAX_FILES][64];
static int    g_num_files = 0;
static int    g_cur_file = -1;
static char  *g_buf = NULL;
static size_t g_buf_len = 0;
static size_t g_pos = 0;
static int    g_max_per_file = 100;
static int    g_verbose = 0;
static int    g_stop_on_fail = 0;
static int    g_max_errors_per_file = 3;

static int    g_file_tests = 0;
static int    g_file_fails = 0;
static int    g_total_tests = 0;
static int    g_total_fails = 0;
static int    g_files_passed = 0;
static int    g_files_failed = 0;
static int    g_test_failed = 0;

static test_case_t g_tc;

static int cmp_str(const void *a, const void *b) {
	return strcmp((const char *)a, (const char *)b);
}

/* Minimal fast JSON parser helpers */
static inline void skip_ws(void) {
	while (g_pos < g_buf_len) {
		unsigned char c = (unsigned char)g_buf[g_pos];
		if (c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == ',') {
			g_pos++;
		} else {
			break;
		}
	}
}

static int parse_string(char *out, int maxlen) {
	skip_ws();
	if (g_pos >= g_buf_len || g_buf[g_pos] != '"') return 0;
	g_pos++;
	int i = 0;
	while (g_pos < g_buf_len && g_buf[g_pos] != '"') {
		if (i < maxlen - 1) out[i++] = g_buf[g_pos];
		g_pos++;
	}
	out[i] = '\0';
	if (g_pos < g_buf_len && g_buf[g_pos] == '"') g_pos++;
	return 1;
}

static int parse_int_or_null(int32_t *out) {
	skip_ws();
	if (g_pos + 4 <= g_buf_len && strncmp(g_buf + g_pos, "null", 4) == 0) {
		g_pos += 4;
		*out = -1;
		return 1;
	}
	if (g_pos >= g_buf_len) return 0;
	int neg = 0;
	if (g_buf[g_pos] == '-') { neg = 1; g_pos++; }
	if (!isdigit((unsigned char)g_buf[g_pos])) return 0;
	int32_t v = 0;
	while (g_pos < g_buf_len && isdigit((unsigned char)g_buf[g_pos])) {
		v = v * 10 + (g_buf[g_pos++] - '0');
	}
	*out = neg ? -v : v;
	return 1;
}

static int expect_char(char ch) {
	skip_ws();
	if (g_pos < g_buf_len && g_buf[g_pos] == ch) {
		g_pos++;
		return 1;
	}
	return 0;
}

static int parse_state(cpu_state_t *st) {
	memset(st, 0, sizeof(*st));
	if (!expect_char('{')) return 0;
	while (g_pos < g_buf_len) {
		skip_ws();
		if (g_buf[g_pos] == '}') { g_pos++; return 1; }
		char key[32];
		if (!parse_string(key, sizeof(key))) return 0;
		if (!expect_char(':')) return 0;
		if (strcmp(key, "ram") == 0) {
			if (!expect_char('[')) return 0;
			while (g_pos < g_buf_len) {
				skip_ws();
				if (g_buf[g_pos] == ']') { g_pos++; break; }
				if (!expect_char('[')) return 0;
				int32_t a, v;
				if (!parse_int_or_null(&a)) return 0;
				if (!parse_int_or_null(&v)) return 0;
				if (!expect_char(']')) return 0;
				if (st->ram_count < MAX_RAM_INIT) {
					st->ram_addr[st->ram_count] = (uint32_t)a;
					st->ram_val[st->ram_count]  = (uint8_t)v;
					st->ram_count++;
				}
			}
		} else {
			int32_t v = 0;
			if (!parse_int_or_null(&v)) return 0;
			if      (strcmp(key, "pc")  == 0) st->pc  = (uint32_t)v;
			else if (strcmp(key, "s")   == 0) st->s   = (uint32_t)v;
			else if (strcmp(key, "p")   == 0) st->p   = (uint32_t)v;
			else if (strcmp(key, "a")   == 0) st->a   = (uint32_t)v;
			else if (strcmp(key, "x")   == 0) st->x   = (uint32_t)v;
			else if (strcmp(key, "y")   == 0) st->y   = (uint32_t)v;
			else if (strcmp(key, "dbr") == 0) st->dbr = (uint32_t)v;
			else if (strcmp(key, "d")   == 0) st->d   = (uint32_t)v;
			else if (strcmp(key, "pbr") == 0) st->pbr = (uint32_t)v;
			else if (strcmp(key, "e")   == 0) st->e   = (uint32_t)v;
		}
	}
	return 0;
}

static int parse_test_case(test_case_t *tc) {
	skip_ws();
	if (g_pos >= g_buf_len || g_buf[g_pos] == ']') return 0;
	if (!expect_char('{')) return 0;
	tc->num_cycles = 0;
	tc->name[0] = '\0';
	while (g_pos < g_buf_len) {
		skip_ws();
		if (g_buf[g_pos] == '}') { g_pos++; return 1; }
		char key[32];
		if (!parse_string(key, sizeof(key))) return 0;
		if (!expect_char(':')) return 0;
		if (strcmp(key, "name") == 0) {
			if (!parse_string(tc->name, sizeof(tc->name))) return 0;
		} else if (strcmp(key, "initial") == 0) {
			if (!parse_state(&tc->init)) return 0;
		} else if (strcmp(key, "final") == 0) {
			if (!parse_state(&tc->fin)) return 0;
		} else if (strcmp(key, "cycles") == 0) {
			if (!expect_char('[')) return 0;
			while (g_pos < g_buf_len) {
				skip_ws();
				if (g_buf[g_pos] == ']') { g_pos++; break; }
				if (!expect_char('[')) return 0;
				int32_t a, v;
				char pins[16];
				if (!parse_int_or_null(&a)) return 0;
				if (!parse_int_or_null(&v)) return 0;
				if (!parse_string(pins, sizeof(pins))) return 0;
				if (!expect_char(']')) return 0;
				if (tc->num_cycles < MAX_CYCLES) {
					tc->cycles[tc->num_cycles].addr = a;
					tc->cycles[tc->num_cycles].val  = v;
					memcpy(tc->cycles[tc->num_cycles].pins, pins, 8);
					tc->cycles[tc->num_cycles].pins[8] = '\0';
					tc->num_cycles++;
				}
			}
		}
	}
	return 0;
}

static void finish_current_file(void) {
	if (g_cur_file >= 0 && g_cur_file < g_num_files) {
		if (g_file_fails == 0) {
			g_files_passed++;
			if (g_verbose) {
				printf("PASS %s (%d tests)\n", g_files[g_cur_file], g_file_tests);
			}
		} else {
			g_files_failed++;
			printf("FAIL %s (%d/%d failed)\n", g_files[g_cur_file], g_file_fails, g_file_tests);
			fflush(stdout);
		}
	}
}

static int open_next_file(void) {
	finish_current_file();
	g_cur_file++;
	if (g_cur_file >= g_num_files) return 0;

	char path[1200];
	snprintf(path, sizeof(path), "%s/%s", g_dir, g_files[g_cur_file]);
	FILE *f = fopen(path, "rb");
	if (!f) {
		fprintf(stderr, "ERROR: cannot open %s\n", path);
		return 0;
	}
	fseek(f, 0, SEEK_END);
	long sz = ftell(f);
	fseek(f, 0, SEEK_SET);
	g_buf = (char *)realloc(g_buf, (size_t)sz + 1);
	if (!g_buf) { fclose(f); return 0; }
	g_buf_len = fread(g_buf, 1, (size_t)sz, f);
	g_buf[g_buf_len] = '\0';
	fclose(f);

	g_pos = 0;
	g_file_tests = 0;
	g_file_fails = 0;
	if (!expect_char('[')) return 0;
	return 1;
}

/* ============ VHPIDIRECT exported functions ============ */

int sst_init(void) {
	const char *dir = getenv("SST_DIR");
	if (!dir) dir = ".";
	strncpy(g_dir, dir, sizeof(g_dir) - 1);

	const char *max_s = getenv("SST_MAX");
	if (max_s) g_max_per_file = atoi(max_s);

	const char *verb = getenv("SST_VERBOSE");
	if (verb) g_verbose = atoi(verb);

	const char *stop = getenv("SST_STOP_ON_FAIL");
	if (stop) g_stop_on_fail = atoi(stop);

	const char *maxerr = getenv("SST_MAX_ERRORS");
	if (maxerr) g_max_errors_per_file = atoi(maxerr);

	const char *filter = getenv("SST_FILTER"); /* comma-separated prefixes e.g. "ea.,a9.n,00." */

	DIR *d = opendir(g_dir);
	if (!d) {
		fprintf(stderr, "ERROR: cannot open SST_DIR=%s\n", g_dir);
		return 0;
	}
	struct dirent *ent;
	g_num_files = 0;
	while ((ent = readdir(d)) != NULL) {
		size_t n = strlen(ent->d_name);
		if (n < 6 || strcmp(ent->d_name + n - 5, ".json") != 0) continue;
		if (filter && filter[0] != '\0') {
			int matched = 0;
			const char *p = filter;
			while (*p) {
				const char *comma = strchr(p, ',');
				size_t len = comma ? (size_t)(comma - p) : strlen(p);
				if (len > 0 && strncmp(ent->d_name, p, len) == 0) {
					matched = 1;
					break;
				}
				if (!comma) break;
				p = comma + 1;
			}
			if (!matched) continue;
		}
		if (g_num_files < MAX_FILES) {
			strncpy(g_files[g_num_files], ent->d_name, 63);
			g_files[g_num_files][63] = '\0';
			g_num_files++;
		}
	}
	closedir(d);
	qsort(g_files, (size_t)g_num_files, 64, cmp_str);
	g_cur_file = -1;
	printf("SST: loaded %d file(s) from %s (max %d tests/file)\n", g_num_files, g_dir, g_max_per_file);
	fflush(stdout);
	return g_num_files;
}

int sst_next_test(void) {
	if (g_stop_on_fail && g_total_fails > 0) return 0;

	while (1) {
		if (g_cur_file < 0 || (g_max_per_file > 0 && g_file_tests >= g_max_per_file)) {
			if (!open_next_file()) return 0;
		}
		if (parse_test_case(&g_tc)) {
			g_file_tests++;
			g_total_tests++;
			g_test_failed = 0;
			ram_reset();
			for (int i = 0; i < g_tc.init.ram_count; i++) {
				ram_write(g_tc.init.ram_addr[i], g_tc.init.ram_val[i]);
			}
			return 1;
		} else {
			if (!open_next_file()) return 0;
		}
	}
}

int sst_get_init(int idx) {
	switch (idx) {
		case 0: return (int)g_tc.init.pc;
		case 1: return (int)g_tc.init.s;
		case 2: return (int)g_tc.init.p;
		case 3: return (int)g_tc.init.a;
		case 4: return (int)g_tc.init.x;
		case 5: return (int)g_tc.init.y;
		case 6: return (int)g_tc.init.dbr;
		case 7: return (int)g_tc.init.d;
		case 8: return (int)g_tc.init.pbr;
		case 9: return (int)g_tc.init.e;
		case 10: return g_tc.num_cycles;
		default: return 0;
	}
}

int sst_bus_cycle(int cyc_idx, int addr, int q, int vda, int vpa, int vpb, int rwb, int e, int m, int x, int mlb, int wait_n, int stopped) {
	if (cyc_idx < 0 || cyc_idx >= g_tc.num_cycles) return 0x55;
	cycle_t *exp = &g_tc.cycles[cyc_idx];

	/* Handle WAI/STP halt sentinel cycle: [null, null, "--------"] */
	if (exp->addr < 0) {
		if (!(wait_n == 0 || stopped == 1)) {
			if (!g_test_failed) {
				g_test_failed = 1;
				g_file_fails++;
				g_total_fails++;
				if (g_file_fails <= g_max_errors_per_file) {
					printf("  [%s] %s cyc %d: expected WAI/STP halt sentinel, got wait_n=%d stopped=%d\n",
					       g_files[g_cur_file], g_tc.name, cyc_idx, wait_n, stopped);
				}
			}
		}
		return 0x55;
	}

	char got_pins[9];
	got_pins[0] = vda ? 'd' : '-';
	got_pins[1] = vpa ? 'p' : '-';
	got_pins[2] = vpb ? 'v' : '-';
	got_pins[3] = rwb ? 'r' : 'w';
	got_pins[4] = e   ? 'e' : '-';
	got_pins[5] = m   ? 'm' : '-';
	got_pins[6] = x   ? 'x' : '-';
	got_pins[7] = mlb ? 'l' : '-';
	got_pins[8] = '\0';

	int active_bus = (vda || vpa || vpb);
	int ret_data = 0x55;

	if (rwb) {
		if (active_bus) {
			ret_data = ram_read((uint32_t)addr);
		}
	} else {
		if (active_bus) {
			ram_write((uint32_t)addr, (uint8_t)q);
		}
	}

	int mismatch = 0;
	if (addr != exp->addr) mismatch = 1;
	if (strcmp(got_pins, exp->pins) != 0) mismatch = 1;
	if (!rwb && exp->val >= 0 && q != exp->val) mismatch = 1;
	if (rwb && active_bus && exp->val >= 0 && ret_data != exp->val) mismatch = 1;

	if (mismatch && !g_test_failed) {
		g_test_failed = 1;
		g_file_fails++;
		g_total_fails++;
		if (g_file_fails <= g_max_errors_per_file) {
			printf("  [%s] %s cyc %d/%d: GOT addr=%06x data=%02x pins=%s | EXP addr=%06x data=%d pins=%s (init pc=%04x s=%04x p=%02x a=%04x x=%04x y=%04x d=%04x dbr=%02x pbr=%02x e=%d)\n",
			       g_files[g_cur_file], g_tc.name, cyc_idx, g_tc.num_cycles,
			       addr, rwb ? ret_data : q, got_pins,
			       exp->addr, exp->val, exp->pins,
			       g_tc.init.pc, g_tc.init.s, g_tc.init.p, g_tc.init.a,
			       g_tc.init.x, g_tc.init.y, g_tc.init.d, g_tc.init.dbr,
			       g_tc.init.pbr, g_tc.init.e);
			fflush(stdout);
		}
	}
	return ret_data;
}

int sst_check_final(int pc, int s, int p, int a, int x, int y, int dbr, int d, int pbr, int e, int at_fetch, int wait_n, int stopped) {
	int is_halt_opc = (g_tc.num_cycles > 0 && g_tc.cycles[g_tc.num_cycles - 1].addr < 0);
	int ok = 1;

	if (!is_halt_opc && !at_fetch) ok = 0;
	if ((uint32_t)pc  != g_tc.fin.pc)  ok = 0;
	if ((uint32_t)s   != g_tc.fin.s)   ok = 0;
	if ((uint32_t)p   != g_tc.fin.p)   ok = 0;
	if ((uint32_t)a   != g_tc.fin.a)   ok = 0;
	if ((uint32_t)x   != g_tc.fin.x)   ok = 0;
	if ((uint32_t)y   != g_tc.fin.y)   ok = 0;
	if ((uint32_t)dbr != g_tc.fin.dbr) ok = 0;
	if ((uint32_t)d   != g_tc.fin.d)   ok = 0;
	if ((uint32_t)pbr != g_tc.fin.pbr) ok = 0;
	if ((uint32_t)e   != g_tc.fin.e)   ok = 0;

	int ram_bad_idx = -1;
	uint8_t ram_got = 0;
	for (int i = 0; i < g_tc.fin.ram_count; i++) {
		uint8_t v = ram_read(g_tc.fin.ram_addr[i]);
		if (v != g_tc.fin.ram_val[i]) {
			ok = 0;
			ram_bad_idx = i;
			ram_got = v;
			break;
		}
	}

	if (!ok && !g_test_failed) {
		g_test_failed = 1;
		g_file_fails++;
		g_total_fails++;
		if (g_file_fails <= g_max_errors_per_file) {
			printf("  [%s] %s FINAL MISMATCH (at_fetch=%d wait_n=%d stopped=%d):\n",
			       g_files[g_cur_file], g_tc.name, at_fetch, wait_n, stopped);
			printf("    GOT: pc=%04x s=%04x p=%02x a=%04x x=%04x y=%04x dbr=%02x d=%04x pbr=%02x e=%d\n",
			       pc, s, p, a, x, y, dbr, d, pbr, e);
			printf("    EXP: pc=%04x s=%04x p=%02x a=%04x x=%04x y=%04x dbr=%02x d=%04x pbr=%02x e=%d\n",
			       g_tc.fin.pc, g_tc.fin.s, g_tc.fin.p, g_tc.fin.a, g_tc.fin.x,
			       g_tc.fin.y, g_tc.fin.dbr, g_tc.fin.d, g_tc.fin.pbr, g_tc.fin.e);
			if (ram_bad_idx >= 0) {
				printf("    RAM[%06x]: GOT=%02x EXP=%02x\n",
				       g_tc.fin.ram_addr[ram_bad_idx], ram_got, g_tc.fin.ram_val[ram_bad_idx]);
			}
			fflush(stdout);
		}
	}
	return ok;
}

int sst_finish(void) {
	finish_current_file();
	printf("========================================\n");
	printf("SST SUMMARY: %d/%d files passed, %d/%d tests passed (%d failed)\n",
	       g_files_passed, g_files_passed + g_files_failed,
	       g_total_tests - g_total_fails, g_total_tests, g_total_fails);
	printf("========================================\n");
	fflush(stdout);
	free(g_buf);
	g_buf = NULL;
	return g_total_fails == 0 ? 0 : 1;
}
