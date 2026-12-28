/* system-sounds            volume of the system sounds (messages, bells): "percent muted", e.g. "80 0"
 * system-sounds 80         set it, 0 to 153; also ends mute
 * system-sounds mute|unmute
 * They have no stream while silent, so pactl cannot set them; this uses the list the sound server keeps
 * (as "System Sounds" in pavucontrol does). */
#include <pulse/pulseaudio.h>
#include <pulse/ext-stream-restore.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const char role[] = "sink-input-by-media-role:event";
static pa_mainloop *loop;
static pa_ext_stream_restore_info now;
static int found, ok, percent = -1, mute = -1;

static void
done(pa_context *c, int success, void *data)
{
	ok = success;
	pa_mainloop_quit(loop, 0);
}

static void
entry(pa_context *c, const pa_ext_stream_restore_info *i, int eol, void *data)
{
	pa_operation *o;

	if (eol < 0) {
		pa_mainloop_quit(loop, 1);
		return;
	}
	if (!eol) {
		if (!strcmp(i->name, role)) {
			now = *i;
			found = 1;
		}
		return;
	}
	if (!found || !now.volume.channels) {
		now.channel_map.channels = 1;
		now.channel_map.map[0] = PA_CHANNEL_POSITION_MONO;
		pa_cvolume_set(&now.volume, 1, PA_VOLUME_NORM);
	}
	now.name = role;
	now.device = NULL;
	if (percent < 0 && mute < 0) {
		printf("%d %d\n", (int)((pa_cvolume_max(&now.volume) * 100.0) / PA_VOLUME_NORM + 0.5), !!now.mute);
		ok = 1;
		pa_mainloop_quit(loop, 0);
		return;
	}
	if (percent >= 0)
		pa_cvolume_set(&now.volume, now.volume.channels, (pa_volume_t)(PA_VOLUME_NORM * (double)percent / 100));
	now.mute = mute > 0;
	if ((o = pa_ext_stream_restore_write(c, PA_UPDATE_REPLACE, &now, 1, 1, done, NULL)))
		pa_operation_unref(o);
	else
		pa_mainloop_quit(loop, 1);
}

static void
state(pa_context *c, void *data)
{
	pa_operation *o;

	switch (pa_context_get_state(c)) {
	case PA_CONTEXT_READY:
		if ((o = pa_ext_stream_restore_read(c, entry, NULL)))
			pa_operation_unref(o);
		else
			pa_mainloop_quit(loop, 1);
		break;
	case PA_CONTEXT_FAILED:
	case PA_CONTEXT_TERMINATED:
		pa_mainloop_quit(loop, 1);
		break;
	default:
		break;
	}
}

int
main(int argc, char *argv[])
{
	pa_context *c;
	int r = 1;

	if (argc > 1 && (!strcmp(argv[1], "mute") || !strcmp(argv[1], "unmute"))) {
		mute = argv[1][0] == 'm';
	} else if (argc > 1) {
		char *end;
		long v = strtol(argv[1], &end, 10);
		if (*end || end == argv[1]) {
			fprintf(stderr, "usage: system-sounds [0-153|mute|unmute]\n");
			return 2;
		}
		percent = v < 0 ? 0 : v > 153 ? 153 : (int)v;
	}
	loop = pa_mainloop_new();
	c = pa_context_new(pa_mainloop_get_api(loop), "system-sounds");
	pa_context_set_state_callback(c, state, NULL);
	if (pa_context_connect(c, NULL, PA_CONTEXT_NOAUTOSPAWN, NULL) >= 0)
		pa_mainloop_run(loop, &r);
	pa_context_unref(c);
	pa_mainloop_free(loop);
	return r || !ok;
}
