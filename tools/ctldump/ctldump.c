/* ctldump: print every ALSA mixer control of a card as name=value(s), using only the kernel ioctls
 * (no alsa-lib), so it runs on Android too. Usage: ctldump [/dev/snd/controlC0] */
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>
#include <sound/asound.h>

int main(int argc, char **argv)
{
	const char *dev = argc > 1 ? argv[1] : "/dev/snd/controlC0";
	int fd = open(dev, O_RDONLY);
	if (fd < 0) { perror(dev); return 1; }
	struct snd_ctl_elem_list list = {0};
	if (ioctl(fd, SNDRV_CTL_IOCTL_ELEM_LIST, &list) < 0) { perror("list"); return 1; }
	list.space = list.count;
	list.pids = calloc(list.count, sizeof(*list.pids));
	if (ioctl(fd, SNDRV_CTL_IOCTL_ELEM_LIST, &list) < 0) { perror("list2"); return 1; }
	for (unsigned i = 0; i < list.used; i++) {
		struct snd_ctl_elem_info info = {0};
		info.id = list.pids[i];
		if (ioctl(fd, SNDRV_CTL_IOCTL_ELEM_INFO, &info) < 0) continue;
		struct snd_ctl_elem_value v = {0};
		v.id = list.pids[i];
		printf("%s=", (char *)list.pids[i].name);
		if (!(info.access & SNDRV_CTL_ELEM_ACCESS_READ) || ioctl(fd, SNDRV_CTL_IOCTL_ELEM_READ, &v) < 0) {
			printf("?\n"); continue;
		}
		unsigned n = info.count > 8 ? 8 : info.count;
		for (unsigned j = 0; j < n; j++) {
			if (j) putchar(',');
			switch (info.type) {
			case SNDRV_CTL_ELEM_TYPE_BOOLEAN:
			case SNDRV_CTL_ELEM_TYPE_INTEGER: printf("%ld", v.value.integer.value[j]); break;
			case SNDRV_CTL_ELEM_TYPE_INTEGER64: printf("%lld", v.value.integer64.value[j]); break;
			case SNDRV_CTL_ELEM_TYPE_ENUMERATED: {
				struct snd_ctl_elem_info ei = info;
				ei.value.enumerated.item = v.value.enumerated.item[j];
				if (ioctl(fd, SNDRV_CTL_IOCTL_ELEM_INFO, &ei) == 0)
					printf("%s", ei.value.enumerated.name);
				else
					printf("#%u", v.value.enumerated.item[j]);
				break; }
			case SNDRV_CTL_ELEM_TYPE_BYTES: printf("%02x", v.value.bytes.data[j]); break;
			default: printf("type%d", info.type);
			}
		}
		putchar('\n');
	}
	return 0;
}
