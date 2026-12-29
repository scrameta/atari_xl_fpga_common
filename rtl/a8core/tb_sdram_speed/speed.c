/* A mix of typical 6502 code, to measure how fast the 6502 runs from SDRAM. Compiled with cc65:
   makehex.sh makes speed.hex. */
#include <string.h>
#include <stdlib.h>
#define MARK (*(volatile unsigned char*)0x0600)
#define RESULT ((volatile unsigned int*)0x0602)
static unsigned char flags[2500];
static unsigned char screen[2500], picture[2500];
static unsigned int table[128];
static char text[] = "the quick brown fox jumps over the lazy dog";
static unsigned seed = 1;

static unsigned rnd(void) { seed = seed * 13 + 17; return seed; }

static unsigned sieve(void) {
	unsigned i, k, n = 0;
	memset(flags, 1, sizeof flags);
	for (i = 17; i < 24; ++i) /* a part of it, so the simulation isn't too long */
		if (flags[i]) { ++n; for (k = i + i; k < sizeof flags; k += i) flags[k] = 0; }
	return n;
}
static void sort(void) {
	unsigned char i, j; unsigned t;
	for (i = 0; i < 16; ++i) table[i] = rnd();
	for (i = 1; i < 16; ++i) {
		t = table[i];
		for (j = i; j && table[j-1] > t; --j) table[j] = table[j-1];
		table[j] = t;
	}
}
static unsigned words(void) {
	unsigned char *p = (unsigned char*)text; unsigned h = 0;
	while (*p) h = h * 31 + *p++;
	return h + strlen(text);
}
int main(void) {
	unsigned i, a = 0;
	MARK = 1;
	RESULT[0] = sieve();
	MARK = 2;
	for (i = 0; i < 300; ++i) picture[i] = i ^ (i >> 5);
	memcpy(screen, picture, 2500);
	memcpy(picture, screen + 40, 2460);
	RESULT[1] = picture[200];
	MARK = 3;
	sort();
	for (i = 1; i < 16; ++i) if (table[i-1] > table[i]) ++a;
	RESULT[2] = a;
	for (i = 0; i < 4; ++i) a += words();
	RESULT[3] = a;
	MARK = 4;
	for (;;) ;
}
