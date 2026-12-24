/*
 * Panel colour correction through the display engine (KMS CTM).
 *
 * The matrix is applied by the scanout hardware, so it costs no CPU, GPU or
 * RAM and covers everything on screen. It is fitted to work directly on the
 * gamma-encoded values. Do not go back to DEGAMMA_LUT + CTM + GAMMA_LUT:
 * GAMMA_LUT was found cleared on the running session, which leaves only the
 * decode half active and crushes all dark tones to black. Rows sum to 1, so
 * greys and the white point are left untouched.
 *
 * Night Shift lives here too: the rows are scaled, which makes white warmer on
 * every screen, for all programs. scripts/nightshift writes the temperature to
 * nightfile and sends SIGUSR2; dwl fades to it.
 */
#include <wlr/backend/drm.h>
#include <drm_mode.h>
#include <xf86drm.h>
#include <xf86drmMode.h>

static int panelcolor_on = 1;
static double nightnow = 6500, nightgoal = 6500; /* kelvin, 6500 = off */
static struct wl_event_source *nighttimer;

static uint32_t
drmprop(int fd, uint32_t crtc, const char *name, uint64_t *value)
{
	drmModeObjectProperties *props;
	drmModePropertyRes *p;
	uint32_t i, id = 0;

	if (!(props = drmModeObjectGetProperties(fd, crtc, DRM_MODE_OBJECT_CRTC)))
		return 0;
	for (i = 0; !id && i < props->count_props; i++) {
		if (!(p = drmModeGetProperty(fd, props->props[i])))
			continue;
		if (!strcmp(p->name, name)) {
			id = p->prop_id;
			if (value)
				*value = props->prop_values[i];
		}
		drmModeFreeProperty(p);
	}
	drmModeFreeObjectProperties(props);
	return id;
}

static void
setcrtcblob(int fd, uint32_t crtc, const char *name, const void *data, size_t size)
{
	uint32_t blob = 0, prop = drmprop(fd, crtc, name, NULL);

	if (!prop || (data && drmModeCreatePropertyBlob(fd, data, size, &blob)))
		return;
	if (drmModeObjectSetProperty(fd, crtc, DRM_MODE_OBJECT_CRTC, prop, blob))
		wlr_log(WLR_ERROR, "panelcolor: cannot set %s", name);
	/* the kernel keeps its own reference while the blob is in use */
	if (blob)
		drmModeDestroyPropertyBlob(fd, blob);
}

static void
nightgains(double k, double gain[3])
{
	/* Colour of white at k kelvin (1000-6500) next to 6500 K, for values that
	 * are gamma-encoded, like the matrix. Fit by Tanner Helland. */
	gain[0] = 1.0;
	gain[1] = MIN(1.0, (99.4708 * log(k / 100) - 161.1196) / (99.4708 * log(65) - 161.1196));
	gain[2] = k <= 1900 ? 0.0 : MIN(1.0, (138.5177 * log(k / 100 - 10) - 305.0448)
			/ (138.5177 * log(55) - 305.0448));
}

static void
applypanelcolor(struct wlr_output *output)
{
	struct drm_color_ctm ctm;
	drmModeConnector *conn;
	drmModeEncoder *enc;
	uint32_t crtc = 0;
	int fd, i, panel = panelcolor_on && !strncmp(output->name, "eDP", 3);
	double gain[3], v;

	if (!output->enabled || !wlr_output_is_drm(output)
			|| (fd = wlr_backend_get_drm_fd(output->backend)) < 0)
		return;
	if (!(conn = drmModeGetConnectorCurrent(fd, wlr_drm_connector_get_id(output))))
		return;
	if ((enc = drmModeGetEncoder(fd, conn->encoder_id))) {
		crtc = enc->crtc_id;
		drmModeFreeEncoder(enc);
	}
	drmModeFreeConnector(conn);
	if (!crtc)
		return;

	/* never leave a decode table behind (e.g. from an older build) */
	if (nightnow == nightgoal) /* not in every step of a fade */
		setcrtcblob(fd, crtc, "DEGAMMA_LUT", NULL, 0);
	if (!panel && nightnow >= 6500) {
		setcrtcblob(fd, crtc, "CTM", NULL, 0);
		return;
	}

	/* DRM wants S31.32 sign-magnitude */
	nightgains(nightnow, gain);
	for (i = 0; i < 9; i++) {
		v = (panel ? panelctm[i] : i % 4 == 0) * gain[i / 3];
		ctm.matrix[i] = (uint64_t)llround(fabs(v) * 4294967296.0) | (v < 0 ? 1ULL << 63 : 0);
	}
	setcrtcblob(fd, crtc, "CTM", &ctm, sizeof(ctm));
}

static int
nightstep(void *data)
{
	Monitor *m;

	nightnow = fabs(nightgoal - nightnow) < 150 ? nightgoal
		: nightnow + (nightgoal > nightnow ? 125 : -125);
	if (session && session->active)
		wl_list_for_each(m, &mons, link)
			applypanelcolor(m->wlr_output);
	if (nightnow != nightgoal)
		wl_event_source_timer_update(nighttimer, 70);
	return 0;
}

static int
loadnight(void)
{
	/* Returns 1 if there is a new temperature to go to */
	char path[PATH_MAX];
	double k = 0;
	FILE *f;

	snprintf(path, sizeof(path), "%s/%s", getenv("HOME"), nightfile);
	if ((f = fopen(path, "r"))) {
		if (fscanf(f, "%lf", &k) != 1)
			k = 0;
		fclose(f);
	}
	k = k >= 1900 && k < 6500 ? k : 6500;
	if (k == nightgoal)
		return 0;
	nightgoal = k;
	if (!nighttimer)
		nighttimer = wl_event_loop_add_timer(event_loop, nightstep, NULL);
	wl_event_source_timer_update(nighttimer, 1);
	return 1;
}
