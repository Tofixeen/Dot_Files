/*
 * Smooth and tight locking, like macOS.
 *
 * Lock: input is cut off at once, then the lock screen fades in over the
 * desktop. Only when it covers everything is "locked" sent (swayidle lets the
 * machine sleep after that, so the desktop can't be in the last frame).
 * Unlock: the last picture of the lock screen fades out (a Ghost).
 * Wake: an output that was off comes up from black.
 *
 * locked_bg, the sheet between lock screen and windows, has a fixed, huge size.
 * It once followed the output layout: that is empty while the only output is
 * off, so the first frame afterwards showed the windows.
 */
enum { LockIdle, LockWaits, LockFades };
static int lockfade, locksent;
static double lockstart, veilstart;
static struct wl_event_source *locktimer;
static struct wlr_scene_rect *veil; /* black, over an output that wakes up */

static void
lockalpha(float alpha)
{
	SessionLock *lock = cur_lock ? cur_lock->data : NULL;

	if (lock)
		wlr_scene_node_for_each_buffer(&lock->scene->node, bufferalpha, &alpha);
}

static void
lockshow(void)
{
	/* The end of the fade, or no fade: hide the desktop now */
	lockfade = LockIdle;
	wlr_scene_node_set_enabled(&locked_bg->node, 1);
	lockalpha(1.0f);
	if (!locksent)
		wl_event_source_timer_update(locktimer, 50); /* after the next frames */
}

static int
locktimeout(void *data)
{
	if (lockfade) {
		lockshow(); /* the lock screen is late, or no frame came */
	} else if (cur_lock && !locksent) {
		locksent = 1;
		wlr_session_lock_v1_send_locked(cur_lock);
	}
	return 0;
}

static void
lockbegin(int fade)
{
	Monitor *m;
	int on = 0;

	wl_list_for_each(m, &mons, link)
		on |= m->wlr_output->enabled;
	locksent = 0;
	if (!fade || !on || !animms) {
		lockshow();
		return;
	}
	lockfade = LockWaits;
	wl_event_source_timer_update(locktimer, 1000);
}

static void
lockdrawn(void)
{
	/* A lock surface has its first picture; go when every output has one */
	Monitor *m;

	if (lockfade != LockWaits)
		return;
	lockalpha(0.0f);
	wl_list_for_each(m, &mons, link)
		if (m->wlr_output->enabled && (!m->lock_surface || !m->lock_surface->surface->mapped))
			return;
	lockfade = LockFades;
	lockstart = timems();
	wl_list_for_each(m, &mons, link)
		if (m->wlr_output->enabled)
			wlr_output_schedule_frame(m->wlr_output);
}

static void
unlockfade(SessionLock *lock)
{
	Ghost *g;

	if (selmon && (g = ghostcreate(selmon, lock->scene, NULL, 0)))
		g->still = 1;
}

static void
veildrop(Monitor *m)
{
	if (!animms)
		return;
	wlr_scene_node_set_position(&veil->node, m->m.x, m->m.y);
	wlr_scene_rect_set_size(veil, m->m.width, m->m.height);
	wlr_scene_rect_set_color(veil, (float[4]){0, 0, 0, 1});
	wlr_scene_node_raise_to_top(&veil->node);
	wlr_scene_node_set_enabled(&veil->node, 1);
	veilstart = 0; /* counts from the first frame */
}

static int
lockstep(double now)
{
	/* 1 when nothing moves */
	double k;
	int rest = 1;

	if (lockfade == LockWaits) {
		lockalpha(0.0f);
	} else if (lockfade == LockFades) {
		if ((k = ease(lockstart, now, lockms)) <= 0.0) {
			lockshow();
		} else {
			lockalpha((float)(1.0 - k));
			rest = 0;
		}
	}
	if (veil->node.enabled) {
		if (!veilstart)
			veilstart = now;
		k = ease(veilstart, now, wakems);
		wlr_scene_rect_set_color(veil, (float[4]){0, 0, 0, (float)k});
		wlr_scene_node_set_enabled(&veil->node, k > 0.0);
		rest &= k <= 0.0;
	}
	return rest;
}

static int
lockedkey(uint32_t mods, xkb_keysym_t sym)
{
	/* The only shortcuts that work while the screen is locked */
	static const xkb_keysym_t ok[] = {
		XKB_KEY_XF86AudioRaiseVolume, XKB_KEY_XF86AudioLowerVolume,
		XKB_KEY_XF86AudioMute, XKB_KEY_XF86AudioMicMute,
		XKB_KEY_XF86MonBrightnessUp, XKB_KEY_XF86MonBrightnessDown,
		XKB_KEY_XF86KbdBrightnessUp, XKB_KEY_XF86KbdBrightnessDown,
		XKB_KEY_XF86AudioPlay, XKB_KEY_XF86AudioPause, XKB_KEY_XF86AudioStop,
		XKB_KEY_XF86AudioNext, XKB_KEY_XF86AudioPrev,
	};
	size_t i;

	for (i = 0; !CLEANMASK(mods) && i < LENGTH(ok); i++)
		if (sym == ok[i])
			return 1;
	return 0;
}
