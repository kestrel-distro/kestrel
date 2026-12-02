/* libkestrel-hint - see kestrel_hint.h. */

#define _GNU_SOURCE
#include "kestrel_hint.h"

#include <errno.h>
#include <malloc.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <dlfcn.h>

#include <errno.h>
#include <stddef.h>
#include <string.h>
#include <sys/syscall.h>
#include <unistd.h>

static int getattr(pid_t pid, struct kestrel_sched_attr *attr)
{
	memset(attr, 0, sizeof(*attr));
	attr->size = sizeof(*attr);
	return (int)syscall(SYS_sched_getattr, pid, attr, sizeof(*attr), 0u);
}

int kestrel_hint_supported(void)
{
	struct kestrel_sched_attr attr;

	if (getattr(0, &attr) != 0)
		return 0;
	/* An older kernel copies its shorter struct and reports the shorter
	 * size; the hint field is only present when it is covered. */
	if (attr.size < offsetof(struct kestrel_sched_attr, sched_ext_hint) +
			     sizeof(attr.sched_ext_hint))
		return 0;
	return 1;
}

int kestrel_hint_set(pid_t pid, uint32_t hint)
{
	struct kestrel_sched_attr attr;

	if (hint > KESTREL_HINT_MAX) {
		errno = EINVAL;
		return -1;
	}
	memset(&attr, 0, sizeof(attr));
	attr.size = sizeof(attr);
	/* KEEP_POLICY|KEEP_PARAMS: only the hint changes; the task keeps its
	 * scheduling policy, priority and nice value. */
	attr.sched_flags = KESTREL_HINT_FLAG | KESTREL_SCHED_FLAG_KEEP_POLICY |
			   KESTREL_SCHED_FLAG_KEEP_PARAMS;
	attr.sched_ext_hint = hint;
	return (int)syscall(SYS_sched_setattr, pid, &attr, 0u);
}

int kestrel_hint_get(pid_t pid, uint32_t *hint)
{
	struct kestrel_sched_attr attr;

	if (getattr(pid, &attr) != 0)
		return -1;
	if (attr.size < offsetof(struct kestrel_sched_attr, sched_ext_hint) +
			     sizeof(attr.sched_ext_hint)) {
		errno = ENOTSUP;
		return -1;
	}
	*hint = attr.sched_ext_hint;
	return 0;
}

#ifndef PR_SET_PTRACER
#define PR_SET_PTRACER 0x59616d61
#endif
#ifndef PR_SET_PTRACER_ANY
#define PR_SET_PTRACER_ANY ((unsigned long)-1)
#endif
#ifndef MADV_PAGEOUT
#define MADV_PAGEOUT 21
#endif
#ifndef MADV_COLD
#define MADV_COLD 20
#endif

/* Walk /proc/self/smaps and apply advice to the private anonymous part of each
 * mapping. smaps is the only place that says which bytes are anonymous, and
 * applying advice to a mixed mapping would hand the kernel file-backed pages. */
static long advise_self_anon(int advice)
{
	FILE *f = fopen("/proc/self/smaps", "re");
	if (!f) {
		errno = ENOENT;
		return -1;
	}

	char line[1024];
	unsigned long pend_start = 0, pend_end = 0;
	int is_private = 0, skip = 0, pending = 0;
	unsigned long long anon_kb = 0;
	long total = 0;

	while (fgets(line, sizeof(line), f)) {
		unsigned long s, e;
		char perms[8], path[768];

		path[0] = '\0';
		if (sscanf(line, "%lx-%lx %7s %*s %*s %*s %767[^\n]", &s, &e, perms, path) >= 3) {
			if (pending && is_private && anon_kb > 0 && !skip) {
				unsigned long len = pend_end - pend_start;
				if (madvise((void *)pend_start, len, advice) == 0)
					total += (long)len;
			}
			pend_start = s;
			pend_end = e;
			anon_kb = 0;
			pending = 1;
			is_private = perms[3] == 'p';
			skip = strstr(path, "[vvar") || strstr(path, "[vdso") ||
			       strstr(path, "[stack]") || strstr(path, "[vsyscall");
			continue;
		}
		if (strncmp(line, "Anonymous:", 10) == 0) {
			unsigned long long kb = 0;
			if (sscanf(line + 10, "%llu", &kb) == 1)
				anon_kb = kb;
		}
	}
	if (pending && is_private && anon_kb > 0 && !skip) {
		unsigned long len = pend_end - pend_start;
		if (madvise((void *)pend_start, len, advice) == 0)
			total += (long)len;
	}
	fclose(f);
	return total;
}

long kestrel_reclaim_self(void)
{
	return advise_self_anon(MADV_PAGEOUT);
}

int kestrel_cold_self(void)
{
	return advise_self_anon(MADV_COLD) >= 0 ? 0 : -1;
}

/* jemalloc keeps freed pages in per-thread caches and per-arena dirty bins, so
 * glibc's malloc_trim is a no-op in a process that links it - which Quickshell
 * does. Resolve mallctl at runtime and purge every arena when it is present. */
int kestrel_trim(void)
{
	int did = 0;

	void* sym = dlsym(RTLD_DEFAULT, "mallctl");
	if (sym != NULL) {
		int (*mallctl_fn)(const char*, void*, size_t*, void*, size_t) = (int (*)(const char*, void*, size_t*, void*, size_t))sym;
		mallctl_fn("thread.tcache.flush", NULL, NULL, NULL, 0);
		/* MALLCTL_ARENAS_ALL: purge every arena, not just arena 0. */
		if (mallctl_fn("arena.4096.purge", NULL, NULL, NULL, 0) == 0)
			did = 1;
	}

	if (malloc_trim(0))
		did = 1;

	return did;
}

int kestrel_allow_reclaim(void)
{
	return prctl(PR_SET_PTRACER, PR_SET_PTRACER_ANY, 0, 0, 0);
}
