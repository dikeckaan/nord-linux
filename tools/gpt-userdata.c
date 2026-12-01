/*
 * gpt-userdata: show or move the end of the GPT partition "userdata" (the last one on the disk) to make room behind
 * it for Linux, and optionally describe that room as a new partition.
 * Adapted for the OnePlus Nord from dikeckaan/mu5358-linux installer/gpt-userdata.c (MIT): the sector size comes
 * from the device (the Nord's UFS uses 4096-byte logical blocks), and --add creates an entry for the Linux root.
 *
 *   gpt-userdata DISK                                   userdata START END, last usable LBA, disk sectors, sector size
 *   gpt-userdata DISK END [--dry-run]                   userdata ends at LBA END (inclusive), in both GPT copies
 *   gpt-userdata DISK END --add NAME START [--dry-run]  same, and a new Linux partition NAME from START to the last
 *                                                       usable LBA in the first free entry
 *
 * Only userdata's end moves, so every other partition keeps its place and entry. Everything is checked before anything
 * is written: both signatures and header CRCs, both entry arrays and their CRCs, that the two copies describe the same
 * layout, that userdata is the partition that ends last, that END is inside the usable area and that a new partition
 * starts after END. The backup copy is written first, then the primary; both are read back. The kernel keeps the old
 * table until the next boot (no BLKRRPART: userdata is in use).
 * Build: static, e.g. in alpine: gcc -static -O2 -o gpt-userdata gpt-userdata.c
 * SPDX-License-Identifier: MIT
 */
#include <errno.h>
#include <fcntl.h>
#include <linux/fs.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <unistd.h>

#define MAXSEC 4096
#define MAXENT (128 * 128)

struct hdr {
	char sig[8];
	uint32_t rev, hsize, hcrc, reserved;
	uint64_t cur, bak, first, last;
	uint8_t guid[16];
	uint64_t entries;
	uint32_t nents, esize, ecrc;
} __attribute__((packed));

/* Linux filesystem data 0FC63DAF-8483-4772-8E79-3D69D8477DE4, mixed-endian as stored */
static const uint8_t linux_type[16] = { 0xaf, 0x3d, 0xc6, 0x0f, 0x83, 0x84, 0x72, 0x47,
					0x8e, 0x79, 0x3d, 0x69, 0xd8, 0x47, 0x7d, 0xe4 };

static uint32_t crc32(const void *p, size_t n)
{
	static uint32_t t[256];
	const uint8_t *b = p;
	uint32_t c = 0xffffffff;

	if (!t[1])
		for (uint32_t i = 0; i < 256; i++) {
			uint32_t x = i;
			for (int k = 0; k < 8; k++)
				x = x & 1 ? 0xedb88320 ^ (x >> 1) : x >> 1;
			t[i] = x;
		}
	while (n--)
		c = t[(c ^ *b++) & 0xff] ^ (c >> 8);
	return ~c;
}

static int fd;
static uint32_t sector = 512;

static int rd(uint64_t lba, void *buf, size_t n)
{
	return pread(fd, buf, n, (off_t)(lba * sector)) == (ssize_t)n ? 0 : -1;
}

static int wr(uint64_t lba, const void *buf, size_t n)
{
	return pwrite(fd, buf, n, (off_t)(lba * sector)) == (ssize_t)n && fsync(fd) == 0 ? 0 : -1;
}

static int die(const char *m)
{
	fprintf(stderr, "gpt-userdata: %s\n", m);
	return 1;
}

/* the header at LBA and its entry array; 0 when both CRCs hold */
static int load(uint64_t lba, struct hdr *h, uint8_t *sec, uint8_t *ent)
{
	uint8_t tmp[MAXSEC];

	if (rd(lba, sec, sector))
		return -1;
	memcpy(h, sec, sizeof(*h));
	if (memcmp(h->sig, "EFI PART", 8) || h->hsize < 92 || h->hsize > sector || h->esize != 128 || !h->nents ||
	    h->nents * h->esize > MAXENT)
		return -1;
	memcpy(tmp, sec, sector);
	((struct hdr *)tmp)->hcrc = 0;
	if (crc32(tmp, h->hsize) != h->hcrc)
		return -1;
	if (rd(h->entries, ent, h->nents * h->esize) || crc32(ent, h->nents * h->esize) != h->ecrc)
		return -1;
	return 0;
}

static void reseal(uint8_t *sec, struct hdr *h, const uint8_t *ent)
{
	h->ecrc = crc32(ent, h->nents * h->esize);
	h->hcrc = 0;
	memcpy(sec, h, sizeof(*h));
	h->hcrc = crc32(sec, h->hsize);
	memcpy(sec, h, sizeof(*h));
}

static void entry_name(const uint8_t *e, char *name)
{
	int k;

	for (k = 0; k < 36 && e[56 + 2 * k]; k++)
		name[k] = e[56 + 2 * k];
	name[k] = 0;
}

int main(int argc, char **argv)
{
	static uint8_t pe[MAXENT], be[MAXENT], chk[MAXENT];
	static uint8_t ps[MAXSEC], bs[MAXSEC], cs[MAXSEC];
	struct hdr ph, bh;
	uint64_t disk, end = 0, last_end = 0, add_start = 0;
	const char *add_name = NULL;
	int dry = 0, ud = -1, freei = -1;
	struct stat st;

	if (argc < 2)
		return die("usage: gpt-userdata DISK [END [--add NAME START] [--dry-run]]");
	for (int i = 3; i < argc; i++) {
		if (!strcmp(argv[i], "--dry-run"))
			dry = 1;
		else if (!strcmp(argv[i], "--add") && i + 2 < argc) {
			char *e;
			add_name = argv[++i];
			add_start = strtoull(argv[++i], &e, 10);
			if (*e || !add_start || strlen(add_name) > 35)
				return die("bad --add NAME START");
		} else
			return die("bad arguments");
	}
	if (argc > 2) {
		char *e;
		end = strtoull(argv[2], &e, 10);
		if (*e || !end)
			return die("bad END");
	}
	fd = open(argv[1], argc > 2 && !dry ? O_RDWR : O_RDONLY);
	if (fd < 0 || fstat(fd, &st))
		return die(strerror(errno));
	if (S_ISBLK(st.st_mode)) {
		int ss;
		if (ioctl(fd, BLKGETSIZE64, &disk) || ioctl(fd, BLKSSZGET, &ss))
			return die("BLKGETSIZE64/BLKSSZGET");
		sector = ss;
	} else {
		disk = st.st_size;
		if (getenv("SECTOR"))
			sector = atoi(getenv("SECTOR"));
	}
	if (sector != 512 && sector != 4096)
		return die("unsupported sector size");
	disk /= sector;

	if (load(1, &ph, ps, pe))
		return die("primary GPT: bad signature or CRC");
	if (ph.cur != 1 || ph.bak != disk - 1)
		return die("primary GPT: its backup is not at the disk's last sector");
	if (load(ph.bak, &bh, bs, be))
		return die("backup GPT: bad signature or CRC");
	if (bh.cur != ph.bak || bh.bak != 1 || bh.first != ph.first || bh.last != ph.last || bh.nents != ph.nents ||
	    memcmp(bh.guid, ph.guid, 16) || memcmp(pe, be, ph.nents * ph.esize))
		return die("the two GPT copies differ");

	for (uint32_t i = 0; i < ph.nents; i++) {
		uint8_t *e = pe + i * ph.esize;
		uint64_t l;
		char name[37];

		if (!memcmp(e, (uint8_t[16]){ 0 }, 16)) {
			if (freei < 0)
				freei = i;
			continue;
		}
		memcpy(&l, e + 40, 8);
		entry_name(e, name);
		if (!strcmp(name, "userdata")) {
			if (ud >= 0)
				return die("two partitions named userdata");
			ud = i;
		}
		if (add_name && !strcmp(name, add_name))
			return die("a partition with the --add name already exists");
		if (l > last_end)
			last_end = l;
	}
	if (ud < 0)
		return die("no partition named userdata");
	{
		uint8_t *e = pe + ud * ph.esize;
		uint64_t first, cur, min = (4ULL << 30) / sector;

		memcpy(&first, e + 32, 8);
		memcpy(&cur, e + 40, 8);
		if (cur != last_end)
			return die("userdata is not the partition that ends last");
		if (argc == 2) {
			printf("userdata %llu %llu last_usable %llu disk %llu sector %u\n", (unsigned long long)first,
			       (unsigned long long)cur, (unsigned long long)ph.last, (unsigned long long)disk, sector);
			return 0;
		}
		if (end > ph.last || end < first + min)
			return die("END outside the usable area (or userdata under 4 GiB)");
		printf("userdata %llu..%llu -> %llu..%llu%s\n", (unsigned long long)first, (unsigned long long)cur,
		       (unsigned long long)first, (unsigned long long)end, dry ? " (dry run)" : "");
		if (add_name) {
			if (add_start <= end || add_start > ph.last)
				return die("--add START must be after END and inside the usable area");
			if (freei < 0)
				return die("no free GPT entry");
			printf("%s %llu..%llu in entry %d%s\n", add_name, (unsigned long long)add_start,
			       (unsigned long long)ph.last, freei + 1, dry ? " (dry run)" : "");
		}
		if (dry)
			return 0;
		memcpy(e + 40, &end, 8);
		if (add_name) {
			uint8_t *n = pe + freei * ph.esize;
			int ur = open("/dev/urandom", O_RDONLY);

			memset(n, 0, ph.esize);
			memcpy(n, linux_type, 16);
			if (ur < 0 || read(ur, n + 16, 16) != 16)
				return die("no random GUID");
			close(ur);
			n[16 + 7] = (n[16 + 7] & 0x0f) | 0x40; /* version 4 */
			n[16 + 8] = (n[16 + 8] & 0x3f) | 0x80;
			memcpy(n + 32, &add_start, 8);
			memcpy(n + 40, &ph.last, 8);
			for (int k = 0; add_name[k]; k++)
				n[56 + 2 * k] = add_name[k];
		}
		memcpy(be, pe, ph.nents * ph.esize);
	}
	reseal(bs, &bh, be);
	reseal(ps, &ph, pe);
	if (wr(bh.entries, be, bh.nents * bh.esize) || wr(bh.cur, bs, sector))
		return die("writing the backup GPT failed (the primary is unchanged)");
	if (wr(ph.entries, pe, ph.nents * ph.esize) || wr(1, ps, sector))
		return die("writing the primary GPT failed (the backup has the new layout)");
	if (rd(1, cs, sector) || memcmp(cs, ps, sector) || rd(ph.entries, chk, ph.nents * ph.esize) ||
	    memcmp(chk, pe, ph.nents * ph.esize) || rd(bh.cur, cs, sector) || memcmp(cs, bs, sector))
		return die("read back differs");
	printf("written\n");
	return 0;
}
