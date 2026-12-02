/* i2cprobe BUS ADDR... : read two bytes at 16-bit register 0x0104 of each address (I2C_RDWR, read-only). */
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/ioctl.h>
#include <linux/i2c.h>
#include <linux/i2c-dev.h>
int main(int argc, char **argv)
{
	char dev[32]; snprintf(dev, sizeof dev, "/dev/i2c-%s", argv[1]);
	int fd = open(dev, O_RDWR); if (fd < 0) { perror(dev); return 1; }
	for (int i = 2; i < argc; i++) {
		unsigned a = strtoul(argv[i], 0, 0);
		unsigned short regs[] = { 0x0104, 0x0900 };
		for (int k = 0; k < 2; k++) {
			unsigned char w[2] = { regs[k] >> 8, regs[k] & 0xff }, r[2] = { 0xee, 0xee };
			struct i2c_msg m[2] = { { a, 0, 2, w }, { a, I2C_M_RD, 2, r } };
			struct i2c_rdwr_ioctl_data d = { m, 2 };
			int ret = ioctl(fd, I2C_RDWR, &d);
			printf("0x%02x reg 0x%04x: %s %02x %02x\n", a, regs[k], ret < 0 ? "NACK" : "ok", r[0], r[1]);
		}
	}
	return 0;
}
