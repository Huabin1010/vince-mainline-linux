/* SPDX-License-Identifier: GPL-2.0-only */
/* Load matching DRM stack (panel first, then msm). Unblank WLED. No fill. */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <unistd.h>

#ifndef __NR_finit_module
#define __NR_finit_module 313
#endif

static const char *kos[] = {
	"kernel/drivers/soc/qcom/ubwc_config.ko",
	"kernel/drivers/soc/qcom/mdt_loader.ko",
	"kernel/drivers/soc/qcom/llcc-qcom.ko",
	"kernel/drivers/soc/qcom/ocmem.ko",
	"kernel/drivers/gpu/drm/drm_exec.ko",
	"kernel/drivers/gpu/drm/drm_gpuvm.ko",
	"kernel/drivers/gpu/drm/scheduler/gpu-sched.ko",
	"kernel/drivers/media/cec/core/cec.ko",
	"kernel/drivers/gpu/drm/drm_kms_helper.ko",
	"kernel/drivers/gpu/drm/display/drm_display_helper.ko",
	"kernel/drivers/gpu/drm/clients/drm_client_lib.ko",
	"kernel/drivers/gpu/drm/panel/msm8953-generated/panel-xiaomi-td4310-ebbg-fhdplus-e7.ko",
	"kernel/drivers/gpu/drm/msm/msm.ko",
	NULL,
};

static void klog(const char *s)
{
	int fd = open("/dev/kmsg", O_WRONLY | O_CLOEXEC);

	if (fd < 0)
		return;
	(void)!write(fd, s, strlen(s));
	close(fd);
}

static void wr(const char *path, const char *s)
{
	int fd = open(path, O_WRONLY);

	if (fd < 0)
		return;
	(void)!write(fd, s, strlen(s));
	close(fd);
}

static int load_one(const char *path)
{
	int fd, rc;

	fd = open(path, O_RDONLY | O_CLOEXEC);
	if (fd < 0)
		return -1;
	rc = (int)syscall(__NR_finit_module, fd, "", 0);
	close(fd);
	if (rc && errno != EEXIST)
		return -1;
	return 0;
}

static int find_kver(char *out, size_t n)
{
	DIR *d = opendir("/lib/modules");
	struct dirent *e;

	if (!d)
		return -1;
	while ((e = readdir(d))) {
		if (e->d_name[0] == '.')
			continue;
		snprintf(out, n, "%s", e->d_name);
		closedir(d);
		return 0;
	}
	closedir(d);
	return -1;
}

static void unblank(void)
{
	DIR *d;
	struct dirent *e;

	wr("/sys/class/graphics/fb0/blank", "0\n");
	d = opendir("/sys/class/backlight");
	if (!d)
		return;
	while ((e = readdir(d))) {
		char p[256], mxb[32];
		int mf, n;
		long max = 0;

		if (e->d_name[0] == '.')
			continue;
		if (strstr(e->d_name, "button") || strstr(e->d_name, "kbd"))
			continue;
		snprintf(p, sizeof(p), "/sys/class/backlight/%s/bl_power",
			 e->d_name);
		wr(p, "0\n");
		snprintf(p, sizeof(p), "/sys/class/backlight/%s/max_brightness",
			 e->d_name);
		mf = open(p, O_RDONLY);
		if (mf >= 0) {
			n = read(mf, mxb, sizeof(mxb) - 1);
			close(mf);
			if (n > 0) {
				mxb[n] = 0;
				max = atol(mxb);
			}
		}
		if (max < 1)
			max = 4095;
		snprintf(p, sizeof(p), "/sys/class/backlight/%s/brightness",
			 e->d_name);
		snprintf(mxb, sizeof(mxb), "%ld\n", max);
		wr(p, mxb);
	}
	closedir(d);
}

int main(void)
{
	char kver[128], path[512], msg[192];
	int i;

	klog("vince-load-drm: start\n");
	if (find_kver(kver, sizeof(kver))) {
		klog("vince-load-drm: no modules dir\n");
		return 1;
	}
	for (i = 0; kos[i]; i++) {
		snprintf(path, sizeof(path), "/lib/modules/%s/%s", kver, kos[i]);
		if (load_one(path)) {
			snprintf(msg, sizeof(msg), "vince-load-drm: skip %s\n",
				 kos[i]);
			klog(msg);
		} else {
			snprintf(msg, sizeof(msg), "vince-load-drm: ok %s\n",
				 strrchr(kos[i], '/') ? strrchr(kos[i], '/') + 1 : kos[i]);
			klog(msg);
		}
	}
	for (i = 0; i < 80; i++) {
		if (!access("/dev/dri/card0", F_OK) && !access("/dev/fb0", F_OK))
			break;
		usleep(100000);
	}
	unblank();
	if (!access("/dev/dri/card0", F_OK))
		klog("vince-load-drm: card0 up\n");
	else
		klog("vince-load-drm: no card0\n");
	return 0;
}
