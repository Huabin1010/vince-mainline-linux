#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <termios.h>
#include <unistd.h>
#include <linux/reboot.h>

/*
 * Login shell on ttyGS0, sharing the gadget with the kernel console
 * (UART-style). Do not use g_serial.n_ports=2 on Vince: the second ACM
 * enumerates but never moves data.
 */

static void klog(const char *s)
{
	int fd = open("/dev/kmsg", O_WRONLY | O_CLOEXEC);

	if (fd < 0)
		return;
	(void)!write(fd, s, strlen(s));
	close(fd);
}

static int open_wait(const char *path, int tries)
{
	int i, fd, fl;
	struct termios t;

	for (i = 0; i < tries; i++) {
		fd = open(path, O_RDWR | O_NOCTTY | O_NONBLOCK);
		if (fd < 0) {
			usleep(100000);
			continue;
		}
		if (!tcgetattr(fd, &t)) {
			t.c_cflag |= CREAD | CLOCAL | CS8;
			t.c_cflag &= ~HUPCL;
			tcsetattr(fd, TCSANOW, &t);
		}
		fl = fcntl(fd, F_GETFL, 0);
		if (fl >= 0)
			fcntl(fd, F_SETFL, fl & ~O_NONBLOCK);
		return fd;
	}
	return -1;
}

static void setup_tty(int fd)
{
	struct termios t;

	if (tcgetattr(fd, &t))
		return;
	t.c_cflag |= CREAD | CLOCAL | CS8;
	t.c_cflag &= ~(PARENB | CSTOPB | CRTSCTS | HUPCL);
	t.c_iflag = IGNPAR | ICRNL;
	t.c_oflag = ONLCR | OPOST;
	t.c_lflag = ISIG | ICANON | ECHO | ECHOE | ECHOK;
	cfsetispeed(&t, B115200);
	cfsetospeed(&t, B115200);
	tcsetattr(fd, TCSANOW, &t);
}

static void banner(int fd, const char *dev)
{
		dprintf(fd,
			"\r\n*** VINCE ACM SHELL on %s ***\r\n"
			"host: /dev/ttyACM0\r\n",
			dev);
}

static void cat_path(int out, const char *path)
{
	char buf[256];
	ssize_t n;
	int fd = open(path, O_RDONLY);

	if (fd < 0) {
		dprintf(out, "cat: %s: %s\r\n", path, strerror(errno));
		return;
	}
	while ((n = read(fd, buf, sizeof(buf))) > 0)
		(void)!write(out, buf, (size_t)n);
	close(fd);
}

static void ls_path(int out, const char *path)
{
	DIR *dir = opendir(path);
	struct dirent *ent;

	if (!dir) {
		dprintf(out, "ls: %s: %s\r\n", path, strerror(errno));
		return;
	}
	while ((ent = readdir(dir)))
		dprintf(out, "%s\r\n", ent->d_name);
	closedir(dir);
}

static void builtin_repl(int fd)
{
	char line[256];
	ssize_t n;

	banner(fd, "builtin");
	dprintf(fd, "commands: help cat PATH ls PATH fb uname pidof NAME reboot bootloader sh\r\n");
	for (;;) {
		dprintf(fd, "vince> ");
		n = read(fd, line, sizeof(line) - 1);
		if (n <= 0) {
			usleep(200000);
			continue;
		}
		line[n] = '\0';
		while (n > 0 && (line[n - 1] == '\n' || line[n - 1] == '\r'))
			line[--n] = '\0';
		if (!line[0])
			continue;
		if (!strcmp(line, "help")) {
			dprintf(fd, "help cat PATH ls PATH fb uname pidof NAME reboot bootloader sh\r\n");
		} else if (!strcmp(line, "uname")) {
			cat_path(fd, "/proc/version");
		} else if (!strcmp(line, "fb")) {
			cat_path(fd, "/sys/class/graphics/fb0/name");
			cat_path(fd, "/sys/class/graphics/fb0/virtual_size");
			cat_path(fd, "/sys/class/graphics/fb0/bits_per_pixel");
			cat_path(fd, "/sys/class/graphics/fb0/stride");
		} else if (!strncmp(line, "cat ", 4)) {
			cat_path(fd, line + 4);
		} else if (!strncmp(line, "ls ", 3)) {
			ls_path(fd, line + 3);
		} else if (!strcmp(line, "ls")) {
			ls_path(fd, ".");
		} else if (!strncmp(line, "pidof ", 6)) {
			/* scan /proc for comm */
			DIR *d = opendir("/proc");
			struct dirent *e;
			int found = 0;

			if (d) {
				while ((e = readdir(d))) {
					char p[64], c[64];
					int pf, n2;

					if (e->d_name[0] < '1' || e->d_name[0] > '9')
						continue;
					snprintf(p, sizeof(p), "/proc/%s/comm", e->d_name);
					pf = open(p, O_RDONLY);
					if (pf < 0)
						continue;
					n2 = read(pf, c, sizeof(c) - 1);
					close(pf);
					if (n2 <= 0)
						continue;
					c[n2] = '\0';
					if (c[n2 - 1] == '\n')
						c[n2 - 1] = '\0';
					if (!strcmp(c, line + 6)) {
						dprintf(fd, "%s\r\n", e->d_name);
						found = 1;
					}
				}
				closedir(d);
			}
			if (!found)
				dprintf(fd, "\r\n");
		} else if (!strcmp(line, "sh") || !strcmp(line, "bash")) {
			execl("/bin/bash", "-bash", (char *)NULL);
			execl("/bin/sh", "-sh", (char *)NULL);
			dprintf(fd, "no /bin/sh\r\n");
		} else if (!strcmp(line, "reboot")) {
			sync();
			reboot(RB_AUTOBOOT);
		} else if (!strcmp(line, "bootloader")) {
			sync();
			syscall(SYS_reboot, LINUX_REBOOT_MAGIC1,
				LINUX_REBOOT_MAGIC2, LINUX_REBOOT_CMD_RESTART2,
				"bootloader");
		} else {
			dprintf(fd, "unknown: %s\r\n", line);
		}
	}
}

static void run_shell(int fd, const char *dev)
{
	setup_tty(fd);
	if (setsid() < 0 && errno != EPERM)
		klog("vince-acm-sh: setsid failed\n");
	if (ioctl(fd, TIOCSCTTY, 1) < 0)
		klog("vince-acm-sh: TIOCSCTTY steal failed\n");
	dup2(fd, STDIN_FILENO);
	dup2(fd, STDOUT_FILENO);
	dup2(fd, STDERR_FILENO);
	if (fd > 2)
		close(fd);
	banner(STDOUT_FILENO, dev);
	klog("vince-acm-sh: banner written, builtin repl\n");
	setenv("TERM", "linux", 1);
	setenv("HOME", "/root", 1);
	setenv("PATH", "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin", 1);
	setenv("USER", "root", 1);
	setenv("LOGNAME", "root", 1);
	if (chdir("/root") != 0)
		(void)!chdir("/");
	/* bash -l without a clean CTTY just sits there; gadget console
	 * already proved that. Builtin repl is enough to debug, `sh` execs. */
	builtin_repl(STDOUT_FILENO);
	execl("/bin/sh", "-sh", (char *)NULL);
	execl("/bin/bash", "-bash", (char *)NULL);
	_exit(1);
}

int main(void)
{
	const char *devs[] = { "/dev/ttyGS0", NULL };
	char msg[80];
	int lockfd;

	signal(SIGHUP, SIG_IGN);
	klog("vince-acm-sh: start\n");
	lockfd = open("/dev/.vince-acm-sh.lock", O_CREAT | O_RDWR, 0600);
	if (lockfd >= 0 && flock(lockfd, LOCK_EX | LOCK_NB) < 0) {
		klog("vince-acm-sh: already running\n");
		return 0;
	}
	for (;;) {
		int fd = -1;
		const char *dev = NULL;
		pid_t pid;
		int i, st;

		for (i = 0; devs[i]; i++) {
			fd = open_wait(devs[i], i == 0 ? 80 : 10);
			if (fd >= 0) {
				dev = devs[i];
				break;
			}
		}
		if (fd < 0) {
			klog("vince-acm-sh: no ttyGS yet\n");
			sleep(2);
			continue;
		}
		snprintf(msg, sizeof(msg), "vince-acm-sh: using %s\n", dev);
		klog(msg);
		pid = fork();
		if (pid == 0)
			run_shell(fd, dev);
		close(fd);
		if (pid < 0) {
			klog("vince-acm-sh: fork failed\n");
			sleep(1);
			continue;
		}
		waitpid(pid, &st, 0);
		klog("vince-acm-sh: shell exited, retry\n");
		sleep(1);
	}
}
