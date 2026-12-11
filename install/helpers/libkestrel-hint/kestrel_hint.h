/* libkestrel-hint - userspace side of the Kestrel per-task hint.
 *
 * The kernel patch (kestrel-distro/linux-cachyos, section 4 of the
 * kernel-bridge plan) appends a 32-bit hint to struct sched_attr and adds a
 * flag to set it through sched_setattr(2). This header mirrors that uapi so
 * the library and the apps can be built before the kernel patch lands; keep it
 * byte-for-byte in sync with include/uapi/linux/sched/types.h and
 * include/uapi/linux/sched.h in the patched kernel.
 *
 * On a stock kernel the flag is unknown, sched_setattr returns EINVAL, and
 * every entry point here reports "unsupported" without changing anything.
 */
#ifndef KESTREL_HINT_H
#define KESTREL_HINT_H

#include <stdint.h>
#include <sys/types.h>

/* Must equal the kernel's SCHED_FLAG_KESTREL_HINT. Bits 0..12 are taken by
 * upstream SCHED_FLAG_*; a high bit keeps a distro-local flag clear of them. */
#define KESTREL_HINT_FLAG (1ULL << 40)

/* Upstream sched_flags bits used to keep a hint-only update from resetting the
 * task's policy or parameters. */
#define KESTREL_SCHED_FLAG_KEEP_POLICY 0x08ULL
#define KESTREL_SCHED_FLAG_KEEP_PARAMS 0x10ULL

/* Valid hint range. Values above this are ignored by scx_kestrel (a bad or
 * stale hint is treated as "no hint", never as a match). */
#define KESTREL_HINT_MAX 1024u

/* Packed hint layout (all values <= KESTREL_HINT_MAX, kernel treats the
 * hint as opaque). Legacy hint 1 stays valid: class 1, urgency 0.
 *   bits 0..2  class: 0 none, 1 latency (compositor/shell/render),
 *              2 throughput, 3 background
 *   bits 3..5  urgency 0..7 (7 = act now, e.g. mid-frame render thread)
 *   bit  9     reclaim-eligible (broker/DAMON may page this task out)
 */
#define KESTREL_HINT_CLASS(h) ((h) & 7u)
#define KESTREL_HINT_URGENCY(h) (((h) >> 3) & 7u)
#define KESTREL_HINT_RECLAIM(h) ((h) & 512u)
#define KESTREL_HINT_PACK(cls, urg, reclaim) \
	(((uint32_t)(cls) & 7u) | (((uint32_t)(urg) & 7u) << 3) | ((reclaim) ? 512u : 0u))
#define KESTREL_HINT_LATENCY KESTREL_HINT_PACK(1, 0, 0) /* == legacy 1 */
#define KESTREL_HINT_RENDER KESTREL_HINT_PACK(1, 7, 0)
#define KESTREL_HINT_BACKGROUND KESTREL_HINT_PACK(3, 0, 1)

/* struct sched_attr with the Kestrel extension appended. size must always be
 * set to sizeof(struct kestrel_sched_attr) by callers. */
struct kestrel_sched_attr {
	uint32_t size;
	uint32_t sched_policy;
	uint64_t sched_flags;
	int32_t sched_nice;
	uint32_t sched_priority;
	uint64_t sched_runtime;
	uint64_t sched_deadline;
	uint64_t sched_period;
	uint32_t sched_util_min;
	uint32_t sched_util_max;
	uint32_t sched_ext_hint;
};

/* 1 when the running kernel accepts hints, 0 otherwise. */
int kestrel_hint_supported(void);

/* Set the hint on pid (0 means the calling task). Returns 0, or -1 with errno
 * set. EINVAL/ENOSYS mean the kernel has no hint support. */
int kestrel_hint_set(pid_t pid, uint32_t hint);

/* Read the hint of pid into *hint. Returns 0, or -1 with errno set. */
int kestrel_hint_get(pid_t pid, uint32_t *hint);


/* --- Memory side of the bridge ---------------------------------------------
 *
 * The scheduling hint tells the scheduler what a task is doing. These tell the
 * kernel that a task's heap is cold, so an idle compositor or shell stops
 * occupying RAM without giving up a single feature: the pages go to zram and
 * come back on the next touch.
 *
 * All three act on the calling process only. Crossing process boundaries needs
 * ptrace access, which yama's default scope forbids, so reclaim is the app's
 * own call - the app is the only party that knows it is idle.
 */

/* Page out the caller's cold private anonymous mappings. Returns bytes paged
 * out, or -1 with errno set. */
long kestrel_reclaim_self(void);

/* Return free arena pages to the kernel (malloc_trim). Returns 1 when the heap
 * shrank, 0 otherwise. */
int kestrel_trim(void);

/* Mark the caller's anonymous mappings as cheap to evict. */
int kestrel_cold_self(void);

/* Opt the caller into ptrace access from the Kestrel reclaim service, so a
 * daemon may reclaim it even with yama scope 1. Returns 0 or -1. */
int kestrel_allow_reclaim(void);

#endif /* KESTREL_HINT_H */
