/*
 * regdump: print the OnePlus Nord's display registers (DSI controller/PHY/PLL, DPU blocks) via /dev/mem,
 * in the format of rootfs/overlay/usr/local/sbin/nord-regdump ("name+off value"), for comparing kernels.
 * Only reads. The blocks must be powered and clocked (display on).
 *   regdump [BLOCK...]          all blocks, or only the named ones
 * Build: gcc -static -O2 -o regdump regdump.c
 * SPDX-License-Identifier: MIT
 */
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#define MDP 0xae01000UL

static const struct blk {
	const char *name;
	unsigned long base, len;
} blocks[] = {
	{ "mdss", 0xae00000, 0x100 },	{ "dsi", 0xae94000, 0x400 },	 { "phy", 0xae94400, 0x200 },
	{ "lane", 0xae94600, 0x280 },	{ "pll", 0xae94900, 0x260 },	 { "vbif", 0xaeb0000, 0x400 },
	{ "top", MDP + 0x0, 0x494 },	{ "ctl0", MDP + 0x1000, 0x1dc }, { "ctl1", MDP + 0x1200, 0x1dc },
	{ "ctl2", MDP + 0x1400, 0x1dc }, { "sspp_vig0", MDP + 0x4000, 0x1f8 },
	{ "sspp_dma0", MDP + 0x24000, 0x1f8 }, { "sspp_dma1", MDP + 0x26000, 0x1f8 },
	{ "sspp_dma2", MDP + 0x28000, 0x1f8 }, { "lm0", MDP + 0x44000, 0x320 }, { "lm1", MDP + 0x45000, 0x320 },
	{ "intf1", MDP + 0x6a800, 0x2b8 }, { "pp0", MDP + 0x70000, 0xd4 },	{ "pp1", MDP + 0x70800, 0xd4 },
	{ "pp2", MDP + 0x71000, 0xd4 },	{ "pp3", MDP + 0x71800, 0xd4 },	 { "merge3d0", MDP + 0x83000, 0x8 },
	{ "dsc0", MDP + 0x80000, 0x140 }, { "dsc1", MDP + 0x80400, 0x140 }, { "dscctl", MDP + 0x81800, 0x10 },
};

int main(int argc, char **argv)
{
	int fd = open("/dev/mem", O_RDONLY | O_SYNC);

	if (fd < 0) {
		perror("/dev/mem");
		return 1;
	}
	for (unsigned i = 0; i < sizeof(blocks) / sizeof(blocks[0]); i++) {
		const struct blk *b = &blocks[i];
		unsigned long pg = b->base & ~0xfffUL, off = b->base - pg;
		size_t maplen = (off + b->len + 0xfff) & ~0xfffUL;
		int want = argc < 2;

		for (int a = 1; a < argc; a++)
			want |= !strcmp(argv[a], b->name);
		if (!want)
			continue;
		volatile uint32_t *m = mmap(NULL, maplen, PROT_READ, MAP_SHARED, fd, pg);
		if (m == MAP_FAILED) {
			perror(b->name);
			continue;
		}
		for (unsigned long o = 0; o < b->len; o += 4)
			printf("%s+%03lx %08x\n", b->name, o, m[(off + o) / 4]);
		fflush(stdout);
		munmap((void *)m, maplen);
	}
	return 0;
}
