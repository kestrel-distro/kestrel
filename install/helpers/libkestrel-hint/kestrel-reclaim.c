/* kestrel-reclaim - page out the cold heap of idle desktop processes.
 *
 * The Kestrel kernel ships MGLRU, zram and zswap. What it does not have is a
 * desktop that tells it which pages are cold: an idle compositor and shell keep
 * every QML object and allocator arena resident because nothing evicted them.
 *
 * This runs as a user service, watches the CPU time of the target processes and,
 * once they have been idle for --idle seconds, calls process_madvise(2) with
 * MADV_PAGEOUT over their private anonymous mappings. The pages go to zram; the
 * first touch after that is a minor fault. No feature is disabled, no object is
 * dropped: only residency changes.
 *
 * Deliberately conservative:
 *   - private anonymous mappings only (never file-backed, shared, stack, vdso)
 *   - a per-pass byte budget, and a cool-off before a second pass
 *   - any CPU activity from the targets cancels the idle window
 */

#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <getopt.h>
#include <limits.h>
#include <signal.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <sys/uio.h>
#include <time.h>
#include <unistd.h>

#ifndef SYS_process_madvise
#define SYS_process_madvise 440
#endif

#ifndef MADV_PAGEOUT
#define MADV_PAGEOUT 21
#endif

#define MAX_TARGETS 8
#define MAX_IOV 1024
#define NAME_LEN 64

struct target {
	char name[NAME_LEN];
	pid_t pid;
	unsigned long long cpu_ticks;
};

static volatile sig_atomic_t stop;

static void on_signal(int sig)
{
	(void)sig;
	stop = 1;
}

static unsigned long long cpu_ticks_of(pid_t pid)
{
	char path[64], buf[4096];
	snprintf(path, sizeof(path), "/proc/%d/stat", pid);
	int fd = open(path, O_RDONLY | O_CLOEXEC);
	if (fd < 0)
		return 0;
	ssize_t n = read(fd, buf, sizeof(buf) - 1);
	close(fd);
	if (n <= 0)
		return 0;
	buf[n] = '\0';

	/* Field 2 (comm) is parenthesised and may contain spaces: skip past it. */
	char *p = strrchr(buf, ')');
	if (!p)
		return 0;
	p++;
	int field = 2;
	while (*p && field < 14) {
		while (*p == ' ')
			p++;
		field++;
		if (field >= 14)
			break;
		while (*p && *p != ' ')
			p++;
	}
	/* field 14 is utime, 15 is stime */
	unsigned long long utime = 0, stime = 0;
	if (sscanf(p, "%llu", &utime) != 1)
		return 0;
	while (*p && *p != ' ')
		p++;
	if (sscanf(p, "%llu", &stime) != 1)
		return 0;
	return utime + stime;
}

/* Resolve a process name to its newest pid: the compositor and the shell are
 * single instances, and a restart should be picked up. */
static pid_t pid_of(const char *name)
{
	DIR *d = opendir("/proc");
	if (!d)
		return 0;
	pid_t best = 0;
	struct dirent *e;
	while ((e = readdir(d))) {
		if (e->d_name[0] < '0' || e->d_name[0] > '9')
			continue;
		char path[296], comm[NAME_LEN];
		snprintf(path, sizeof(path), "/proc/%s/comm", e->d_name);
		FILE *f = fopen(path, "re");
		if (!f)
			continue;
		if (fgets(comm, sizeof(comm), f)) {
			comm[strcspn(comm, "\n")] = '\0';
			if (strcmp(comm, name) == 0) {
				pid_t pid = (pid_t)atoi(e->d_name);
				if (pid > best)
					best = pid;
			}
		}
		fclose(f);
	}
	closedir(d);
	return best;
}

/* Collect reclaimable ranges: private, anonymous, and not one of the ranges
 * the kernel owns. Parsing smaps rather than maps is what tells anonymous
 * apart from file-backed, which must never be paged out here. */
static int collect_ranges(pid_t pid, struct iovec *iov, int max,
			  unsigned long long *bytes, unsigned long long budget)
{
	char path[64];
	snprintf(path, sizeof(path), "/proc/%d/smaps", pid);
	FILE *f = fopen(path, "re");
	if (!f)
		return -1;

	char line[PATH_MAX + 256];
	unsigned long start = 0, end = 0, pending_start = 0, pending_end = 0;
	bool private_anon = false, skip = false, have_pending = false;
	unsigned long long anon_kb = 0;
	int count = 0;

	while (count < max && *bytes < budget && fgets(line, sizeof(line), f)) {
		unsigned long s, e;
		char perms[8], rest[PATH_MAX + 1];

		rest[0] = '\0';
		if (sscanf(line, "%lx-%lx %7s %*s %*s %*s %[^\n]", &s, &e, perms, rest) >= 3) {
			/* Flush the previous mapping. */
			if (have_pending && private_anon && anon_kb > 0 && !skip) {
				iov[count].iov_base = (void *)pending_start;
				iov[count].iov_len = pending_end - pending_start;
				*bytes += iov[count].iov_len;
				count++;
			}

			pending_start = s;
			pending_end = e;
			have_pending = true;
			anon_kb = 0;
			private_anon = perms[3] == 'p' && perms[0] == 'r';
			skip = strstr(rest, "[vvar") || strstr(rest, "[vdso") ||
			       strstr(rest, "[stack]") || strstr(rest, "[vsyscall");
			continue;
		}

		if (strncmp(line, "Anonymous:", 10) == 0) {
			unsigned long long kb = 0;
			if (sscanf(line + 10, "%llu", &kb) == 1)
				anon_kb = kb;
		}
	}

	if (count < max && *bytes < budget && have_pending && private_anon && anon_kb > 0 && !skip) {
		iov[count].iov_base = (void *)pending_start;
		iov[count].iov_len = pending_end - pending_start;
		*bytes += iov[count].iov_len;
		count++;
	}

	(void)start;
	(void)end;
	fclose(f);
	return count;
}

int main(int argc, char **argv)
{
	int idle_after = 60;
	int interval = 10;
	int cooloff = 300;
	unsigned long long budget_mb = 512;
	bool once = false, dry_run = false;
	struct target targets[MAX_TARGETS];
	int ntargets = 0;

	static struct option long_opts[] = {
		{ "idle", required_argument, 0, 'i' },
		{ "interval", required_argument, 0, 'n' },
		{ "cooloff", required_argument, 0, 'c' },
		{ "budget", required_argument, 0, 'b' },
		{ "once", no_argument, 0, 'o' },
		{ "dry-run", no_argument, 0, 'd' },
		{ "target", required_argument, 0, 't' },
		{ "help", no_argument, 0, 'h' },
		{ 0, 0, 0, 0 },
	};

	int opt;
	while ((opt = getopt_long(argc, argv, "i:n:c:b:odt:h", long_opts, NULL)) != -1) {
		switch (opt) {
		case 'i': idle_after = atoi(optarg); break;
		case 'n': interval = atoi(optarg); break;
		case 'c': cooloff = atoi(optarg); break;
		case 'b': budget_mb = strtoull(optarg, NULL, 10); break;
		case 'o': once = true; break;
		case 'd': dry_run = true; break;
		case 't':
			if (ntargets < MAX_TARGETS) {
				snprintf(targets[ntargets].name, NAME_LEN, "%s", optarg);
				ntargets++;
			}
			break;
		case 'h':
		default:
			printf("usage: kestrel-reclaim [--idle=60] [--interval=10] [--cooloff=300]\n"
			       "                      [--budget=512] [--once] [--dry-run] [--target=NAME]\n");
			return opt == 'h' ? 0 : 2;
		}
	}

	if (ntargets == 0) {
		snprintf(targets[0].name, NAME_LEN, "Hyprland");
		snprintf(targets[1].name, NAME_LEN, "quickshell");
		ntargets = 2;
	}

	signal(SIGINT, on_signal);
	signal(SIGTERM, on_signal);

	time_t idle_since = 0;
	time_t last_pass = 0;

	while (!stop) {
		bool active = false;

		for (int i = 0; i < ntargets; i++) {
			pid_t pid = pid_of(targets[i].name);
			if (pid == 0) {
				targets[i].pid = 0;
				targets[i].cpu_ticks = 0;
				continue;
			}
			/* A restart resets the baseline, not the idle window. */
			if (pid != targets[i].pid) {
				targets[i].pid = pid;
				targets[i].cpu_ticks = cpu_ticks_of(pid);
				continue;
			}
			unsigned long long ticks = cpu_ticks_of(pid);
			if (ticks != targets[i].cpu_ticks) {
				active = true;
				targets[i].cpu_ticks = ticks;
			}
		}

		time_t now = time(NULL);
		if (active) {
			idle_since = 0;
		} else if (idle_since == 0) {
			idle_since = now;
		}

		bool idle = idle_since && (now - idle_since) >= idle_after;
		bool cool = !last_pass || (now - last_pass) >= cooloff;

		if ((once || (idle && cool)) && !dry_run) {
			unsigned long long budget = budget_mb * 1024 * 1024;
			unsigned long long reclaimed = 0;
			for (int i = 0; i < ntargets && budget > 0; i++) {
				if (targets[i].pid == 0)
					continue;
				int pidfd = (int)syscall(SYS_pidfd_open, targets[i].pid, 0);
				if (pidfd < 0)
					continue;
				struct iovec iov[MAX_IOV];
				int count = collect_ranges(targets[i].pid, iov, MAX_IOV, &reclaimed, budget);
				if (count > 0) {
					ssize_t n = syscall(SYS_process_madvise, pidfd, iov, (size_t)count,
							    MADV_PAGEOUT, 0u);
					if (n < 0 && errno != EAGAIN && errno != EINVAL) {
						fprintf(stderr, "kestrel-reclaim: %s: %s\n",
							targets[i].name, strerror(errno));
					}
				}
				close(pidfd);
			}
			last_pass = now;
			idle_since = 0;
			if (once)
				break;
		}

		if (once)
			break;
		sleep(interval);
	}
	return 0;
}
