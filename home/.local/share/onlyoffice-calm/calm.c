/* OnlyOffice asks for the active keyboard layout about 20 times a second, each time over a new X
 * connection (about 10% of a core while idle). This lets it ask at most twice a second.
 * build: gcc -shared -fPIC -O2 -o calm.so calm.c -ldl
 * If an update renames the function, this library simply does nothing. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <time.h>
#define SYM _ZN19CAscKeyboardChecker5CheckEP22CAscApplicationManageri
long SYM(void *self, void *manager, int view)
{
	static long (*real)(void *, void *, int);
	static long last, ret; static int lastview = -1;
	struct timespec t; long now;
	if (!real && !(real = dlsym(RTLD_NEXT, "_ZN19CAscKeyboardChecker5CheckEP22CAscApplicationManageri"))) return 0;
	clock_gettime(CLOCK_MONOTONIC, &t); now = t.tv_sec * 1000 + t.tv_nsec / 1000000;
	/* another document came to the front: ask at once */
	if (view == lastview && now - last < 500) return ret;
	last = now; lastview = view;
	return ret = real(self, manager, view);
}
