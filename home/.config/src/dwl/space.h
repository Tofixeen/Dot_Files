/* Full screen like macOS: the window gets a desktop of its own, a "space".
 *
 * A space is one more tag bit above the TAGCOUNT desktops (SPACEMASK), taken
 * when a window goes full screen and given back when it leaves. It lies right
 * after the desktop the window came from (c->desk), so swipes, Mission Control
 * and Alt+Tab reach it like any desktop. Its dialogs come along; new tiled
 * windows open on the desktop instead (applyrules).
 *
 * In a space the menu bar is away. At the top edge of the screen it slides in
 * together with the title bar below it, at the bottom edge the Dock can come.
 * For that the whole layer LyrTop goes above LyrFS while it is needed (spacetop).
 *
 * Flow: setfullscreen() -> spaceenter()/spacefree(), arrange() -> spacebar(),
 * pointer -> spaceedge(), frame -> spacestep(). Knob in config.h: barms. */

static Client *
spaceowner(uint32_t tags)
{
	Client *c;

	wl_list_for_each(c, &clients, link)
		if (c->space & tags)
			return c;
	return NULL;
}

static Client *
spaceshown(Monitor *m)
{
	/* The full screen window monitor m shows, or NULL */
	Client *c = m && m->tagset[m->seltags] & SPACEMASK ? spaceowner(m->tagset[m->seltags]) : NULL;
	return c && c->mon == m ? c : NULL;
}

static uint32_t
deskof(uint32_t tags)
{
	/* The desktops themselves, or the one a space belongs to */
	Client *c;

	if (tags & TAGMASK)
		return tags & TAGMASK;
	return (c = spaceowner(tags)) ? c->desk : 1;
}

static uint32_t
viewable(uint32_t ui)
{
	/* "All" means all desktops, without the spaces */
	return ui & TAGMASK ? ui & TAGMASK : ui & SPACEMASK;
}

static uint64_t
spaceorder(uint32_t tags)
{
	/* Position from left to right: a space follows its desktop */
	Client *c = tags & TAGMASK ? NULL : spaceowner(tags);
	return (uint64_t)__builtin_ctz(deskof(tags)) << 32 | (c ? c->spaceseq : 0);
}

static int
spacelist(Monitor *m, uint32_t *list)
{
	/* The desktops in use and the spaces of m from left to right, at most 31 */
	uint32_t occ = m->tagset[m->seltags] & TAGMASK, t;
	Client *c;
	int i, j, n = 0;

	wl_list_for_each(c, &clients, link)
		if (c->mon == m)
			occ |= c->space ? c->space | c->desk : c->tags & TAGMASK;
	for (i = 0; i < 31; i++)
		if (occ & 1u << i)
			list[n++] = 1u << i;
	for (i = 1; i < n; i++)
		for (j = i; j > 0 && spaceorder(list[j]) < spaceorder(list[j - 1]); j--) {
			t = list[j];
			list[j] = list[j - 1];
			list[j - 1] = t;
		}
	return n;
}

static int
spaceenter(Client *c)
{
	/* Give c a space, and go there if c is on the screen. 0 = none is free */
	static uint32_t seq;
	Monitor *m = c->mon;
	uint32_t used = 0, bit, cur = m->tagset[m->seltags];
	int shown = VISIBLEON(c, m);
	Client *w;

	wl_list_for_each(w, &clients, link)
		used |= w->space;
	if (!(bit = SPACEMASK & ~used))
		return 0;
	bit &= -bit;
	c->home = c->tags & TAGMASK ? c->tags & TAGMASK : deskof(c->tags);
	c->desk = shown ? deskof(cur) : c->home;
	c->desk &= -c->desk;
	/* its dialogs come along */
	wl_list_for_each(w, &clients, link)
		if (w != c && w->mon == m && w->tags & c->tags && !w->space && w->isfloating
				&& client_get_parent(w) == c) {
			w->tags = bit;
			w->stay = 1;
		}
	c->tags = c->space = bit;
	c->spaceseq = ++seq;
	c->stay = 1; /* grows in its place, the others slide away */
	if (shown) {
		c->before = m->tagset[m->seltags ^ 1];
		m->seltags ^= 1; /* Alt+Tab goes back to the desktop */
		m->tagset[m->seltags] = bit;
	} else {
		c->before = c->desk;
	}
	return 1;
}

static uint32_t
spacefree(Client *c)
{
	/* The window leaves its space, which is gone then. Returns its tag if it
	 * was on the screen: the desktop is there now */
	uint32_t bit = c->space, left = 0;
	Client *w;
	Monitor *m;
	int i;

	if (!bit)
		return 0;
	c->space = 0;
	c->tags = c->home;
	c->stay = 1;
	wl_list_for_each(w, &clients, link)
		if (w->tags & bit) {
			w->tags = c->home;
			w->stay = 1;
		}
	wl_list_for_each(m, &mons, link)
		for (i = 0; i < 2; i++) {
			if (m->tagset[i] != bit)
				continue;
			if (i == (int)m->seltags) {
				left = bit;
				m->tagset[i] = c->desk;
				/* what Alt+Tab went to before */
				if (m->tagset[i ^ 1] == c->desk && c->before != bit
						&& (c->before & TAGMASK || spaceowner(c->before)))
					m->tagset[i ^ 1] = c->before;
			} else {
				m->tagset[i] = c->desk;
			}
		}
	return left;
}

static void
spaceslide(Monitor *m, uint32_t old, int right)
{
	/* The other windows slide, those that changed the space with it stay */
	Client *c;

	slideview(m, old, right);
	wl_list_for_each(c, &clients, link)
		c->stay = 0;
}

static void
spaceclose(Client *c)
{
	/* c goes away: back to its desktop */
	Monitor *m = c->mon;
	uint32_t old = spacefree(c);

	c->tags = 0;
	if (!old || !m)
		return;
	missionside(m, 0);
	arrange(m);
	spaceslide(m, old, 0);
}

static void
spaceraise(Client *c)
{
	/* A full screen window that comes to the front leaves its dialogs above it */
	Client *w;

	if (!c->space)
		return;
	wl_list_for_each_reverse(w, &fstack, flink)
		if (w != c && w->mon == c->mon && w->tags & c->space)
			wlr_scene_node_raise_to_top(&w->scene->node);
}

/* --- menu bar and Dock --- */

static int
layeris(LayerSurface *l, const char *namespace)
{
	return l->layer_surface->namespace && !strcmp(l->layer_surface->namespace, namespace);
}

static int
panelup(Monitor *m)
{
	/* Is a menu or panel of the bar or the Dock open? */
	LayerSurface *l;

	wl_list_for_each(l, &m->layers[ZWLR_LAYER_SHELL_V1_LAYER_TOP], link)
		if (l->mapped && layeris(l, catchlayer))
			return 1;
	return 0;
}

static int
barheight(Monitor *m)
{
	LayerSurface *l;

	wl_list_for_each(l, &m->layers[ZWLR_LAYER_SHELL_V1_LAYER_TOP], link)
		if (l->mapped && layeris(l, barlayer))
			return l->layer_surface->surface->current.height;
	return 0;
}

static int
titletop(Client *c)
{
	/* Where the title bar of a window begins; full screen: right below the menu bar */
	return c->th || !c->mon ? 0
		: (int)lround((barheight(c->mon) + titlepx) * c->mon->bar) - titlepx;
}

static void
spacetop(void)
{
	/* Does the layer of bar, Dock and panels have to be above the full screen window? */
	Monitor *m;
	LayerSurface *l;
	int up = 0;

	wl_list_for_each(m, &mons, link) {
		if (!spaceshown(m))
			continue;
		up |= m->dockup || (titlepeek && titlepeek->mon == m);
		wl_list_for_each(l, &m->layers[ZWLR_LAYER_SHELL_V1_LAYER_TOP], link)
			up |= l->mapped && !layeris(l, barlayer) && !layeris(l, docklayer);
	}
	if (up == topup)
		return;
	topup = up;
	if (up)
		wlr_scene_node_place_above(&layers[LyrTop]->node, &layers[LyrFS]->node);
	else
		wlr_scene_node_place_below(&layers[LyrTop]->node, &layers[LyrFS]->node);
}

static int
edgewidth(Monitor *m, enum wlr_direction dir)
{
	/* The pointer does not stop at an edge with another monitor behind it */
	return wlr_output_layout_adjacent_output(output_layout, dir, m->wlr_output,
			m->m.x + m->m.width / 2.0, m->m.y + m->m.height / 2.0) ? 6 : 1;
}

static void
edgehold(uint32_t time, double *dx, double *dy)
{
	/* Stop the pointer at the edge to another monitor until it is pushed on for
	 * edgeholdms and edgepush pixels. Not while something is dragged. */
	static uint32_t first, last;
	static double pushed;
	Monitor *m = xytomon(cursor->x, cursor->y), *to;
	double x = cursor->x + *dx, y = cursor->y + *dy, cx, cy;

	if (!m || cursor_mode != CurNormal || seat->drag || locked || missionon || active_constraint
			|| !(to = xytomon(x, y)) || to == m)
		return;
	cx = MIN(MAX(x, m->m.x), m->m.x + m->m.width - 1);
	cy = MIN(MAX(y, m->m.y), m->m.y + m->m.height - 1);
	if (time - last > 300) { /* a new push */
		first = time;
		pushed = 0;
	}
	last = time;
	/* sliding along the edge, as over the Dock, is not pushing */
	if (fabs(x - cx) + fabs(y - cy) > (x != cx ? fabs(*dy) : fabs(*dx)))
		pushed += fabs(x - cx) + fabs(y - cy);
	if (pushed >= edgepush && time - first >= (uint32_t)edgeholdms) {
		last = time - 1000; /* the next edge holds again */
		return;
	}
	*dx = cx - cursor->x;
	*dy = cy - cursor->y;
}

static void
barplace(Monitor *m)
{
	/* A monitor above would show the bar that slides out: there it only comes and goes */
	int stays = edgewidth(m, WLR_DIRECTION_UP) > 1;
	LayerSurface *l;

	wl_list_for_each(l, &m->layers[ZWLR_LAYER_SHELL_V1_LAYER_TOP], link)
		if (l->mapped && layeris(l, barlayer) && !l->fading) {
			wlr_scene_node_set_position(&l->scene->node, l->x, l->y - (stays ? 0
					: (int)lround((1 - m->bar) * l->layer_surface->surface->current.height)));
			wlr_scene_node_set_enabled(&l->scene->node, !stays || m->bar > 0.3);
		}
	if (titlepeek && titlepeek->mon == m)
		titleframe(titlepeek, titlepeek->anim.cur.width, 1.0f);
}

static void
spacebar(Monitor *m)
{
	/* What m shows has changed: the menu bar comes or goes */
	Client *c = spaceshown(m);
	int to = !c || missionon || (peeking && c == titlepeek);

	if (titlepeek && titlepeek->mon == m && titlepeek != c)
		titlereveal(NULL);
	if (to != m->barto) {
		m->barto = to;
		m->barfrom = m->bar;
		m->barstart = timems();
		wlr_output_schedule_frame(m->wlr_output);
	}
	barplace(m);
	spacetop();
}

static int
spacestep(Monitor *m, double now)
{
	/* Returns 1 while the bar moves */
	double rest;

	if (m->bar == m->barto)
		return 0;
	rest = ease(m->barstart, now, barms);
	m->bar = m->barto + (m->barfrom - m->barto) * rest;
	barplace(m);
	if (rest <= 0 && !m->barto) {
		if (titlepeek && titlepeek->mon == m)
			titlereveal(NULL);
		spacetop();
	}
	return rest > 0;
}

static int
atdockedge(Monitor *m)
{
	/* Is the pointer at the screen edge of the Dock? That is the bottom, or the
	 * side where its layer surface, as high as the screen, is anchored. */
	LayerSurface *l;
	uint32_t a;

	wl_list_for_each(l, &m->layers[ZWLR_LAYER_SHELL_V1_LAYER_TOP], link) {
		a = l->layer_surface->current.anchor;
		if (!l->mapped || !layeris(l, docklayer) || !(a & ZWLR_LAYER_SURFACE_V1_ANCHOR_TOP))
			continue;
		if (a & ZWLR_LAYER_SURFACE_V1_ANCHOR_LEFT)
			return cursor->x < m->m.x + edgewidth(m, WLR_DIRECTION_LEFT);
		return cursor->x >= m->m.x + m->m.width - edgewidth(m, WLR_DIRECTION_RIGHT);
	}
	return cursor->y >= m->m.y + m->m.height - edgewidth(m, WLR_DIRECTION_DOWN);
}

static int
overdock(Monitor *m)
{
	LayerSurface *l = NULL;

	xytonode(cursor->x, cursor->y, NULL, NULL, &l, NULL, NULL);
	return atdockedge(m) || panelup(m) || (l && layeris(l, docklayer));
}

static int
docktimer(void *data)
{
	/* The Dock hides by itself; then it goes below the full screen window again */
	Monitor *m = data;

	if (m->dockup && spaceshown(m) && xytomon(cursor->x, cursor->y) == m && overdock(m)) {
		wl_event_source_timer_update(m->docktimer, dockms);
		return 0;
	}
	m->dockup = 0;
	spacetop();
	return 0;
}

static int
spaceedge(void)
{
	/* The pointer moved: the top edge brings the menu bar and the title bar, the
	 * edge of the Dock the Dock. Returns 1 if other things may be under it now. */
	Monitor *m = xytomon(cursor->x, cursor->y);
	Client *c = locked ? NULL : spaceshown(m);
	int was = topup, on = 0;

	if (cursor_mode != CurNormal || seat->drag || missionon || active_constraint)
		return 0;
	if (c && c->title && c->anim.cur.width == m->m.width && !c->anim.out)
		on = cursor->y < m->m.y + (peeking && c == titlepeek ? barheight(m) + titlepx
				: edgewidth(m, WLR_DIRECTION_UP))
			|| (peeking && c == titlepeek && panelup(m));
	if (on && c != titlepeek)
		titlereveal(c);
	if (on != peeking) {
		peeking = on;
		if (titlepeek)
			spacebar(titlepeek->mon);
	}
	if (c && !m->dockup && atdockedge(m)) {
		m->dockup = 1;
		wl_event_source_timer_update(m->docktimer, dockms);
		spacetop();
	}
	return topup != was;
}
