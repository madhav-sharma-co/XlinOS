/* SPDX-FileCopyrightText: 2026 Axion Co. */
/* SPDX-License-Identifier: GPL-3.0-or-later */
/* Open item U8: does glibc 2.44 (built with --enable-kernel=5.10) work on the Xlin 6.18 kernel?
   This program exercises the kernel interfaces glibc and systemd rely on, through glibc, and prints
   one line per check. It is evidence for the listed interfaces only, not a proof of compatibility. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <gnu/libc-version.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <poll.h>
#include <sys/epoll.h>
#include <sys/eventfd.h>
#include <sys/mman.h>
#include <sys/random.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/timerfd.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static int failures;
static void result(const char *name, int ok)
{
	printf("U8 %s: %s\n", ok ? "ok  " : "FAIL", name);
	if (!ok) failures++;
}

static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t cv = PTHREAD_COND_INITIALIZER;
static long counter; static int ready;
static void *worker(void *a) { (void)a; for (int i = 0; i < 50000; i++) { pthread_mutex_lock(&mu); counter++; pthread_mutex_unlock(&mu); } return NULL; }
static void *signaller(void *a) { (void)a; usleep(20000); pthread_mutex_lock(&mu); ready = 1; pthread_cond_signal(&cv); pthread_mutex_unlock(&mu); return NULL; }

int main(void)
{
	struct utsname u; uname(&u);
	printf("U8 kernel %s, glibc %s\n", u.release, gnu_get_libc_version());

	pthread_t t[8];
	int ok = 1;
	for (int i = 0; i < 8; i++) ok &= pthread_create(&t[i], NULL, worker, NULL) == 0;   /* clone3 */
	for (int i = 0; i < 8; i++) ok &= pthread_join(t[i], NULL) == 0;
	result("threads + mutex (clone3, futex)", ok && counter == 8 * 50000);

	pthread_t s; pthread_create(&s, NULL, signaller, NULL);
	pthread_mutex_lock(&mu); struct timespec to; clock_gettime(CLOCK_REALTIME, &to); to.tv_sec += 5;
	int rc = 0; while (!ready && rc == 0) rc = pthread_cond_timedwait(&cv, &mu, &to);
	pthread_mutex_unlock(&mu); pthread_join(s, NULL);
	result("condition variable wake-up (futex)", ready && rc == 0);

	int efd = eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC), ep = epoll_create1(EPOLL_CLOEXEC);
	struct epoll_event ev = { .events = EPOLLIN, .data.fd = efd }, out;
	uint64_t one = 1; ok = efd >= 0 && ep >= 0 && epoll_ctl(ep, EPOLL_CTL_ADD, efd, &ev) == 0 && write(efd, &one, 8) == 8;
	result("eventfd + epoll", ok && epoll_wait(ep, &out, 1, 1000) == 1);

	int tfd = timerfd_create(CLOCK_MONOTONIC, TFD_CLOEXEC);
	struct itimerspec its = { .it_value = { 0, 20 * 1000 * 1000 } }; uint64_t exp = 0;
	ok = tfd >= 0 && timerfd_settime(tfd, 0, &its, NULL) == 0 && read(tfd, &exp, 8) == 8 && exp >= 1;
	result("timerfd", ok);

	unsigned char rnd[32] = { 0 }, zero[32] = { 0 };
	result("getrandom", getrandom(rnd, sizeof rnd, 0) == (ssize_t)sizeof rnd && memcmp(rnd, zero, sizeof rnd) != 0);

	int m = memfd_create("u8", MFD_CLOEXEC); char buf[8] = { 0 };
	ok = m >= 0 && write(m, "kernel", 6) == 6 && pread(m, buf, 6, 0) == 6 && strcmp(buf, "kernel") == 0;
	result("memfd_create + pread", ok);

	int m2 = memfd_create("u8b", MFD_CLOEXEC); off_t o = 0;
	result("copy_file_range", m2 >= 0 && copy_file_range(m, &o, m2, NULL, 6, 0) == 6);

	struct timespec a, b; clock_gettime(CLOCK_MONOTONIC, &a); usleep(10000); clock_gettime(CLOCK_MONOTONIC, &b);
	result("clock_gettime monotonic", (b.tv_sec - a.tv_sec) * 1000000000L + (b.tv_nsec - a.tv_nsec) >= 9000000L);

	int p[2]; ok = pipe2(p, O_CLOEXEC | O_NONBLOCK) == 0 && write(p[1], "x", 1) == 1;
	struct pollfd pf = { p[0], POLLIN, 0 }; result("pipe2 + poll", ok && poll(&pf, 1, 1000) == 1);

	pid_t c = fork(); if (c == 0) _exit(42);
	int st = 0; result("fork + waitpid", c > 0 && waitpid(c, &st, 0) == c && WIFEXITED(st) && WEXITSTATUS(st) == 42);

	struct statx sx; result("statx", statx(AT_FDCWD, "/", AT_STATX_SYNC_AS_STAT, STATX_BASIC_STATS, &sx) == 0);
	result("close_range", close_range(100, 200, 0) == 0);

	void *pg = mmap(NULL, 1 << 20, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
	result("mmap anonymous", pg != MAP_FAILED && (memset(pg, 7, 1 << 20), 1) && munmap(pg, 1 << 20) == 0);

	printf("U8 DONE failures=%d\n", failures);
	return failures ? 1 : 0;
}
