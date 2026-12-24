/* Print the pids of running screen recorders. Cheap stand-in for pgrep, which
 * parses far more of /proc. Build: cc -O2 -o rec_procs rec_procs.c */
#include <dirent.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

int
main(void)
{
	static const char *const names[] = {"wf-recorder\n", "wl-screenrec\n", "gpu-screen-reco\n",
		"kooha\n", "simplescreenrec\n", "vokoscreenNG\n", "ffmpeg\n"};
	char path[300], b[32];
	struct dirent *e;
	DIR *d = opendir("/proc");
	size_t i;
	ssize_t n;
	int fd;

	while (d && (e = readdir(d))) {
		if (e->d_name[0] < '1' || e->d_name[0] > '9')
			continue;
		snprintf(path, sizeof(path), "/proc/%s/comm", e->d_name);
		if ((fd = open(path, O_RDONLY)) < 0)
			continue;
		n = read(fd, b, sizeof(b) - 1);
		close(fd);
		b[n > 0 ? n : 0] = 0;
		for (i = 0; i < sizeof(names) / sizeof(*names); i++)
			if (!strcmp(b, names[i]))
				printf("%s ", e->d_name);
	}
	return 0;
}
