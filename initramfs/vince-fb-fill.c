/* SPDX-License-Identifier: GPL-2.0-only */
/* Clear /dev/fb0 to black (splash leftover). mmap first; write() fallback. */
#include <fcntl.h>
#include <linux/fb.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

static void klog(const char *s)
{
	int fd = open("/dev/kmsg", O_WRONLY | O_CLOEXEC);

	if (fd < 0)
		return;
	(void)!write(fd, s, strlen(s));
	close(fd);
}

int main(void)
{
	struct fb_var_screeninfo v;
	struct fb_fix_screeninfo f;
	size_t n, off;
	unsigned char *buf, *map;
	int fd, i;
	char msg[192];

	for (i = 0; i < 200; i++) {
		if (!access("/dev/fb0", F_OK))
			break;
		usleep(100000);
	}
	fd = open("/dev/fb0", O_RDWR);
	if (fd < 0) {
		klog("vince-fb-fill: open /dev/fb0 failed\n");
		return 1;
	}
	if (ioctl(fd, FBIOGET_VSCREENINFO, &v) ||
	    ioctl(fd, FBIOGET_FSCREENINFO, &f) ||
	    v.yres < 480 || f.line_length < 64) {
		klog("vince-fb-fill: ioctl failed\n");
		close(fd);
		return 1;
	}
	n = (size_t)f.line_length * (size_t)v.yres;
	snprintf(msg, sizeof(msg),
		 "vince-fb-fill: %ux%u pitch=%u bpp=%u bytes=%zu\n",
		 v.xres, v.yres, f.line_length, v.bits_per_pixel, n);
	klog(msg);
	klog(msg);
	if (n > 32u * 1024u * 1024u) {
		close(fd);
		return 1;
	}
	map = mmap(NULL, n, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	if (map != MAP_FAILED) {
		memset(map, 0, n);
		msync(map, n, MS_SYNC);
		munmap(map, n);
		close(fd);
		klog("vince-fb-fill: mmap cleared\n");
		klog("vince-fb-fill: mmap cleared\n");
		return 0;
	}
	buf = malloc(n);
	if (!buf) {
		klog("vince-fb-fill: malloc failed\n");
		close(fd);
		return 1;
	}
	memset(buf, 0, n);
	lseek(fd, 0, SEEK_SET);
	off = 0;
	while (off < n) {
		ssize_t w = write(fd, buf + off, n - off);

		if (w <= 0)
			break;
		off += (size_t)w;
	}
	close(fd);
	free(buf);
	snprintf(msg, sizeof(msg), "vince-fb-fill: wrote %zu/%zu\n", off, n);
	klog(msg);
	klog(msg);
	return off ? 0 : 1;
}
