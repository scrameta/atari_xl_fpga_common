/* Step the SID's envelope, to measure its envelope DAC. C64, cc65: see README.md
 *
 * Voice 3 plays a steady 1kHz pulse and its envelope is stopped at any level 0 to 255 for as long as
 * you like. Sustain can't do that: it only has 16 levels.
 *
 * How it stops: the envelope steps when its rate counter is equal to the period of the attack rate.
 * Never equal, never a step. Left alone the counter goes round every 32767 cycles, so a CIA timer with
 * that same period says where it is, and we select the rate whose period isn't about to come up:
 *   rate 14 (period 19531) while the counter goes past 8,
 *   rate 0  (period 8)     while the counter goes past 19531.
 * There are thousands of cycles to spare each way, so interrupts and bad lines don't matter.
 */
#include <conio.h>
#include <c64.h>

#define ENV3 (SID.read3)

#define TONE 17029u             /* 1000Hz on PAL, 1038Hz on NTSC */
#define LAP (32767u-1)          /* the timer counts its latch plus 1 */

static unsigned char level = 127;
static unsigned char held;      /* the envelope is stopped at level */

static unsigned char jiffy(void)
{
	return *(volatile unsigned char *)0xa2;
}

/* Call this at least every 5000 cycles while stopped. */
static void hold(void)
{
	static unsigned char t;
	t = CIA2.ta_hi;         /* counts down from 127 */
	SID.v3.ad = (t >= 27 && t < 93) ? 0x00 : 0xe0;
}

static void silence(void)
{
	held = 0;
	SID.v3.sr = 0xf0;       /* release as fast as it goes */
	SID.v3.ad = 0x00;
	SID.v3.ctrl = 0x40;
	while (ENV3 != 0) ;
}

/* From 0 up to level, then stop there. Under 0.2s. */
static void go(void)
{
	static unsigned char l;
	l = level;
	silence();
	if (l == 0) return;     /* stays at 0 by itself */

	SID.v3.ad = 0x80;       /* 392 cycles a step: time to catch it */
	__asm__("sei");
	CIA2.cra = 0x00;
	CIA2.ta_lo = LAP & 0xff;
	CIA2.ta_hi = LAP >> 8;
	SID.v3.ctrl = 0x41;
	while (ENV3 != l) ;
	SID.v3.ad = 0xe0;       /* the rate counter has just started again from 0 */
	CIA2.cra = 0x11;        /* and so does the timer */
	__asm__("cli");
	held = 1;
}

/* Wait, or until a key. Says if the envelope has moved. */
static unsigned char wait(unsigned char jiffies)
{
	static unsigned char start;
	start = jiffy();
	while ((unsigned char)(jiffy() - start) < jiffies) {
		if (held) hold();
		if (kbhit()) return 1;
	}
	return 0;
}

/* The screen is slow: hold between characters. */
static void put(const char *s)
{
	static const char *p;
	for (p = s; *p; ++p) {
		cputc(*p);
		if (held) hold();
	}
}

static void put_level(unsigned char l)
{
	static char text[4];
	text[2] = '0' + l % 10;
	if (held) hold();
	l /= 10;
	text[1] = '0' + l % 10;
	text[0] = '0' + l / 10;
	if (held) hold();
	put(text);
}

static void show(void)
{
	static unsigned char e;
	e = ENV3;
	gotoxy(0, 13);
	put("level ");
	put_level(level);
	put("   env3 ");
	put_level(e);
	put(e == level ? "  ok   " : "  MOVED");
}

/* Every level in turn, 31251 cycles each (32ms), then 255 for a second. */
static void sweep(void)
{
	silence();
	wait(30);
	SID.v3.ad = 0xf0;
	SID.v3.ctrl = 0x41;
	gotoxy(0, 15);
	cputs("sweep: 8 seconds ");
	while (ENV3 != 255 && !kbhit()) {
		gotoxy(17, 15);
		put_level(ENV3);
	}
	wait(60);
	silence();
	cclearxy(0, 15, 40);
}

/* level and the one above, a second each */
static void alternate(void)
{
	gotoxy(0, 15);
	cputs("alternating: any key stops");
	do {
		go(); show();
		if (wait(60)) break;
		++level;
		go(); show();
		--level;
	} while (!wait(60));
	cclearxy(0, 15, 40);
}

int main(void)
{
	static unsigned char k, i;

	clrscr();
	cputs("SID envelope DAC stepper (voice 3)\r\n\r\n"
	      "1 2     127, 128\r\n"
	      "3 4      63,  64\r\n"
	      "5 6     191, 192\r\n"
	      "0 9       0, 255\r\n"
	      "+ -     next, previous level\r\n"
	      "a       alternate with the level above\r\n"
	      "s       sweep all levels, for recording\r\n"
	      "q       quit\r\n");

	/* all quiet: no filter, full volume */
	for (i = 0; i < 24; ++i) ((unsigned char *)&SID)[i] = 0;
	SID.amp = 0x0f;
	SID.v3.freq = TONE;
	SID.v3.pw = 0x800;

	CIA2.icr = 0x7f;        /* no NMIs from the timer */

	go();
	for (;;) {
		show();
		if (!wait(15)) continue;
		k = cgetc();
		switch (k) {
		case '1': level = 127; break;
		case '2': level = 128; break;
		case '3': level = 63; break;
		case '4': level = 64; break;
		case '5': level = 191; break;
		case '6': level = 192; break;
		case '0': level = 0; break;
		case '9': level = 255; break;
		case '+': ++level; break;
		case '-': --level; break;
		case 'a':
			if (level == 255) level = 254;
			alternate();
			if (kbhit()) cgetc();
			break;
		case 's':
			sweep();
			if (kbhit()) cgetc();
			break;
		case 'q':
			silence();
			SID.amp = 0;
			clrscr();
			return 0;
		default: continue;
		}
		go();
	}
}
