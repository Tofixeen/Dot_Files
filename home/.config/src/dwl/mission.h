/* Mission Control and the three finger gestures of the touchpad.
 *
 * Three fingers up spread the windows of the desktop out, down puts them back;
 * sideways moves to the next desktop. Everything follows the fingers and is
 * finished with the usual curves once they let go. Super+Up does the same
 * without a touchpad. All other gestures go to the programs (e.g. pinch zoom).
 *
 * The overview shows one picture per window ("card"), drawn like the genie
 * draws them (genie.h) but flat. The real windows are switched off meanwhile,
 * layer by layer, so nothing is drawn while nothing moves.
 *
 * Flow: missionstart() makes the cards, missionstep() moves them once per
 * frame, missionclose() picks a window, missiondone() cleans up. arrange()
 * calls missionsync(), so windows that come and go are followed.
 * Knobs in config.h: missionms, swipewide, swipehigh. */

typedef struct {
	struct wl_list link;
	Client *c;
	Genie *g; /* only used as a picture */
	struct wlr_box to; /* its place in the overview */
	double x, y, w, h; /* glides towards it */
	double off0, off1, start; /* sliding sideways to another desktop */
} Card;

enum { PILLH = 28, PILLS = 32, CROSS = 26 };
enum { SwipeNone, SwipeNew, SwipeSide, SwipeStep, SwipeUp }; /* what the fingers do */

static struct {
	double p, from, start, last; /* 0 = desktop, 1 = overview */
	int to, held; /* where it goes; follows the fingers */
	int dx; /* the desktop changes: new cards come from here */
	struct wl_list cards; /* lowest first */
	struct wlr_scene_tree *tree;
	struct wlr_scene_rect *shade, *ring;
	struct wlr_scene_buffer *label, *cross; /* title; button that closes the window */
	struct wlr_box crossbox;
	double closed; /* when it was last used */
	Card *hover;
	struct { struct wlr_scene_buffer *b; struct wlr_box box; uint32_t tag; Monitor *m; } pill[PILLS];
	int npills;
} mission;

static struct {
	int mode;
	double dx, dy, v; /* way so far; speed of the thing moved, per ms */
	uint32_t last;
	double from; /* mission.p when it began */
	Monitor *m;
	uint32_t next, prev; /* desktops at both sides, 0 = none */
	double off; /* px the desktop is moved by */
} swipe;

static struct wlr_pointer_gestures_v1 *gestures;
static int swipepassed, pinchpassed, holdpassed; /* this one belongs to a program */
static int missionoff, gesturesoff; /* switched off by the user, see loadswitches() */

static struct wlr_buffer *
pill(const char *text, int active, int most)
{
	/* White text on a dark (active: light) capsule */
	PangoFontDescription *font = pango_font_description_from_string(titlefont);
	cairo_surface_t *s = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 1, 1);
	cairo_t *cr = cairo_create(s);
	PangoLayout *l = pango_cairo_create_layout(cr);
	double r = PILLH / 2.0;
	Picture *p;
	int w, h;

	pango_layout_set_font_description(l, font);
	pango_layout_set_text(l, text, -1);
	pango_layout_set_single_paragraph_mode(l, 1);
	pango_layout_get_pixel_size(l, &w, &h);
	if (w > most) {
		pango_layout_set_width(l, most * PANGO_SCALE);
		pango_layout_set_ellipsize(l, PANGO_ELLIPSIZE_END);
		w = most;
	}
	cairo_destroy(cr);
	cairo_surface_destroy(s);

	w += PILLH;
	p = picture(w, PILLH);
	s = cairo_image_surface_create_for_data((unsigned char *)p->data, CAIRO_FORMAT_ARGB32,
			w, PILLH, w * 4);
	cr = cairo_create(s);
	cairo_arc(cr, r, r, r, PI / 2, 3 * PI / 2);
	cairo_arc(cr, w - r, r, r, -PI / 2, PI / 2);
	cairo_close_path(cr);
	cairo_set_source_rgba(cr, active, active, active, active ? 0.92 : 0.55);
	cairo_fill(cr);
	cairo_set_source_rgba(cr, !active, !active, !active, 0.95);
	cairo_move_to(cr, r, (PILLH - h) / 2);
	pango_cairo_show_layout(cr, l);
	cairo_destroy(cr);
	cairo_surface_destroy(s);
	pango_font_description_free(font);
	g_object_unref(l);
	return &p->base;
}

static struct wlr_buffer *
crosspic(void)
{
	/* White cross on a dark disc */
	Picture *p = picture(CROSS, CROSS);
	cairo_surface_t *s = cairo_image_surface_create_for_data((unsigned char *)p->data,
			CAIRO_FORMAT_ARGB32, CROSS, CROSS, CROSS * 4);
	cairo_t *cr = cairo_create(s);
	double c = CROSS / 2.0, a = 4.5;

	cairo_arc(cr, c, c, c - 1, 0, 2 * PI);
	cairo_set_source_rgba(cr, 0.16, 0.16, 0.18, 0.94);
	cairo_fill_preserve(cr);
	cairo_set_source_rgba(cr, 1, 1, 1, 0.45);
	cairo_set_line_width(cr, 1);
	cairo_stroke(cr);
	cairo_set_source_rgba(cr, 1, 1, 1, 0.95);
	cairo_set_line_width(cr, 2);
	cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);
	cairo_move_to(cr, c - a, c - a);
	cairo_line_to(cr, c + a, c + a);
	cairo_move_to(cr, c + a, c - a);
	cairo_line_to(cr, c - a, c + a);
	cairo_stroke(cr);
	cairo_destroy(cr);
	cairo_surface_destroy(s);
	return &p->base;
}

static struct wlr_scene_buffer *
pillshow(const char *text, int active, int most, int *w)
{
	struct wlr_buffer *pic = pill(text, active, most);
	struct wlr_scene_buffer *b = wlr_scene_buffer_create(mission.tree, pic);

	*w = pic->width;
	wlr_buffer_drop(pic); /* the scene has it */
	if (b)
		wlr_scene_buffer_set_opacity(b, (float)mission.p);
	return b;
}

static void
missionpills(void)
{
	/* The desktops in use and the full screen windows along the top, and an empty
	 * desktop to go on with */
	Monitor *m;
	Client *c;
	char text[32];
	int i, n, x, count, w;
	uint32_t list[PILLS], occ = 0, tag;

	for (i = 0; i < mission.npills; i++)
		wlr_scene_node_destroy(&mission.pill[i].b->node);
	mission.npills = 0;
	if (!(m = selmon))
		return;
	count = spacelist(m, list);
	for (i = 0; i < count; i++)
		occ |= list[i];
	if ((tag = TAGMASK & ~occ))
		list[count] = tag & -tag;
	for (i = n = x = 0; i < count + !!tag; i++) {
		c = list[i] & SPACEMASK ? spaceowner(list[i]) : NULL;
		snprintf(text, sizeof(text), i < count ? "Desktop %d" : "+", __builtin_ctz(list[i]) + 1);
		if (!(mission.pill[n].b = pillshow(c ? client_get_title(c) : text,
				i < count && m->tagset[m->seltags] & list[i], c ? 130 : 360, &w)))
			continue;
		mission.pill[n].box = (struct wlr_box){x, m->w.y + 16, w, PILLH};
		mission.pill[n].tag = list[i];
		mission.pill[n++].m = m;
		x += w + 10;
	}
	mission.npills = n;
	for (i = 0; i < n; i++) {
		mission.pill[i].box.x += m->w.x + (m->w.width - x + 10) / 2;
		wlr_scene_node_set_position(&mission.pill[i].b->node, mission.pill[i].box.x, mission.pill[i].box.y);
	}
}

static int
cardrows(const void *a, const void *b)
{
	const Client *p = (*(Card *const *)a)->c, *q = (*(Card *const *)b)->c;
	return (2 * p->geom.y + p->geom.height) - (2 * q->geom.y + q->geom.height);
}

static int
cardcols(const void *a, const void *b)
{
	const Client *p = (*(Card *const *)a)->c, *q = (*(Card *const *)b)->c;
	return (2 * p->geom.x + p->geom.width) - (2 * q->geom.x + q->geom.width);
}

static void
missionlayout(Monitor *m)
{
	/* All windows at the same scale, as large as fits, in rows that keep
	 * roughly the order they have on the desktop */
	const int gap = 40;
	struct wlr_box a = {m->w.x + 48, m->w.y + 64, m->w.width - 96, m->w.height - 64 - 48};
	Card *k, *list[64];
	double scale = 0, high = 0, y;
	int n = 0, per = 1, i, j, p;

	wl_list_for_each(k, &mission.cards, link)
		if (k->c->mon == m && !k->off1 && n < (int)LENGTH(list))
			list[n++] = k;
	if (!n)
		return;
	qsort(list, (size_t)n, sizeof(list[0]), cardrows);
	for (p = 1; p <= n; p++) { /* windows per row */
		int rows = (n + p - 1) / p;
		double s = 0.85, sumh = 0;
		for (i = 0; i < n; i += p) {
			double sumw = 0, maxh = 0;
			int cnt = MIN(p, n - i);
			for (j = i; j < i + cnt; j++) {
				sumw += list[j]->c->geom.width;
				maxh = MAX(maxh, list[j]->c->geom.height);
			}
			s = MIN(s, (a.width - gap * (cnt - 1)) / MAX(1.0, sumw));
			sumh += maxh;
		}
		s = MIN(s, (a.height - gap * (rows - 1)) / MAX(1.0, sumh));
		if (s > scale) {
			scale = s;
			per = p;
			high = sumh * s + gap * (rows - 1);
		}
	}
	scale = MAX(scale, 0.02);
	y = a.y + (a.height - high) / 2;
	for (i = 0; i < n; i += per) {
		int cnt = MIN(per, n - i);
		double wide = gap * (cnt - 1), maxh = 0, x;
		qsort(list + i, (size_t)cnt, sizeof(list[0]), cardcols);
		for (j = i; j < i + cnt; j++) {
			wide += list[j]->c->geom.width * scale;
			maxh = MAX(maxh, list[j]->c->geom.height * scale);
		}
		x = a.x + (a.width - wide) / 2;
		for (j = i; j < i + cnt; j++) {
			struct wlr_box *g = &list[j]->c->geom;
			list[j]->to = (struct wlr_box){(int)x, (int)(y + (maxh - g->height * scale) / 2),
				MAX(1, (int)(g->width * scale)), MAX(1, (int)(g->height * scale))};
			x += g->width * scale + gap;
		}
		y += maxh + gap;
	}
}

static void
missionhover(Card *k)
{
	/* A frame around the window under the pointer, its title and a button to close it */
	struct wlr_buffer *pic;
	int w;

	if (k == mission.hover)
		return;
	mission.hover = k;
	if (mission.label)
		wlr_scene_node_destroy(&mission.label->node);
	mission.label = NULL;
	if (mission.cross)
		wlr_scene_node_destroy(&mission.cross->node);
	mission.cross = NULL;
	wlr_scene_node_set_enabled(&mission.ring->node, k != NULL);
	if (k) {
		struct wlr_box b = {k->to.x - 5, k->to.y - 5, k->to.width + 10, k->to.height + 10};
		int r = MAX(2, cornerradius * k->to.width / MAX(1, k->c->geom.width));
		wlr_scene_rect_set_color(mission.ring, focuscolor);
		wlr_scene_rect_set_size(mission.ring, b.width, b.height);
		wlr_scene_rect_set_corner_radius(mission.ring, r + 5);
		wlr_scene_rect_set_clipped_region(mission.ring, (struct clipped_region){
			.area = {4, 4, b.width - 8, b.height - 8}, .corners = corner_radii_all(r + 1)});
		wlr_scene_node_set_position(&mission.ring->node, b.x, b.y);
		if ((mission.label = pillshow(client_get_title(k->c), 0, 360, &w)))
			wlr_scene_node_set_position(&mission.label->node,
					k->to.x + (k->to.width - w) / 2, k->to.y + k->to.height + 8);
		pic = crosspic();
		mission.cross = wlr_scene_buffer_create(mission.tree, pic);
		wlr_buffer_drop(pic); /* the scene has it */
		mission.crossbox = (struct wlr_box){k->to.x - CROSS / 2, k->to.y - CROSS / 2, CROSS, CROSS};
		if (mission.cross) {
			wlr_scene_buffer_set_opacity(mission.cross, (float)mission.p);
			wlr_scene_node_set_position(&mission.cross->node, mission.crossbox.x, mission.crossbox.y);
		}
	}
	if (selmon)
		wlr_output_schedule_frame(selmon->wlr_output);
}

static void
carddestroy(Card *k)
{
	if (mission.hover == k)
		missionhover(NULL);
	wl_list_remove(&k->link);
	wlr_scene_node_destroy(&k->g->tree->node);
	free(k->g);
	free(k);
}

static void
missionsync(void)
{
	/* One card for every window that is shown now */
	Card *k, *tmp;
	Client *c;
	Monitor *m;
	int pass, dx = mission.dx;
	double now = timems();

	if (!missionon)
		return;
	missionhover(NULL);
	wl_list_for_each_safe(k, tmp, &mission.cards, link) {
		if (k->c->mon && VISIBLEON(k->c, k->c->mon)) {
			if (k->off1) { /* it was leaving */
				k->off0 = k->off1 * (1 - ease(k->start, now, slidems));
				k->off1 = 0;
				k->start = now;
			}
		} else if (dx && k->c->mon) {
			if (!k->off1) {
				k->off0 = 0;
				k->off1 = -dx;
				k->start = now;
			}
		} else {
			carddestroy(k);
		}
	}
	/* the lowest window first: tiled, floating, full screen */
	for (pass = 0; pass < 3; pass++)
		wl_list_for_each_reverse(c, &fstack, flink) {
			int found = 0;
			if (!c->mon || !VISIBLEON(c, c->mon)
					|| pass != (c->isfullscreen ? 2 : !!c->isfloating))
				continue;
			wl_list_for_each(k, &mission.cards, link)
				found |= k->c == c;
			if (found)
				continue;
			k = ecalloc(1, sizeof(*k));
			k->c = c;
			k->g = geniecreate(c, mission.tree, c->geom);
			k->off0 = dx;
			k->start = now;
			wl_list_insert(mission.cards.prev, &k->link);
		}
	wl_list_for_each(m, &mons, link) {
		missionlayout(m);
		wlr_output_schedule_frame(m->wlr_output);
	}
	wl_list_for_each(k, &mission.cards, link)
		if (k->w <= 0) { /* new: starts in its place */
			k->x = k->to.x;
			k->y = k->to.y;
			k->w = k->to.width;
			k->h = k->to.height;
		}
	missionpills();
	mission.dx = 0;
}

static void
missionforget(Client *c)
{
	Card *k, *tmp;

	if (missionon)
		wl_list_for_each_safe(k, tmp, &mission.cards, link)
			if (k->c == c)
				carddestroy(k);
}

static void
missionside(Monitor *m, int right)
{
	/* The desktop changes: the new cards come from there */
	mission.dx = right ? m->m.width : -m->m.width;
}

static void
missionlayers(int on)
{
	static const int hidden[] = {LyrShadow, LyrTile, LyrFloat, LyrFS, LyrUnmanaged};
	size_t i;

	for (i = 0; i < LENGTH(hidden); i++)
		wlr_scene_node_set_enabled(&layers[hidden[i]]->node, on);
}

static int
missionstart(void)
{
	Genie *g, *tmp;
	Monitor *m;

	if (missionon)
		return 1;
	if (missionoff || locked || !selmon || !selmon->wlr_output->enabled || cursor_mode != CurNormal || seat->drag)
		return 0;
	wl_list_for_each_safe(g, tmp, &genies, link)
		genieend(g);
	titlereveal(NULL);
	titlemotion(NULL);
	memset(&mission, 0, sizeof(mission));
	wl_list_init(&mission.cards);
	mission.tree = wlr_scene_tree_create(layers[LyrGenie]);
	mission.shade = wlr_scene_rect_create(mission.tree, sgeom.width, sgeom.height, (float[4]){0});
	wlr_scene_node_set_position(&mission.shade->node, sgeom.x, sgeom.y);
	mission.ring = wlr_scene_rect_create(mission.tree, 1, 1, (float[4]){0});
	wlr_scene_node_set_enabled(&mission.ring->node, 0);
	missionon = 1;
	missionsync();
	wl_list_for_each(m, &mons, link)
		spacebar(m);
	missionlayers(0);
	wlr_seat_pointer_notify_clear_focus(seat);
	wlr_cursor_set_xcursor(cursor, cursor_mgr, "default");
	return 1;
}

static void
missiondone(void)
{
	/* The windows are back in their places: show the real ones again */
	Card *k, *tmp;
	Monitor *m;

	if (!missionon)
		return;
	mission.hover = NULL; /* goes with the tree */
	wl_list_for_each_safe(k, tmp, &mission.cards, link)
		carddestroy(k);
	wlr_scene_node_destroy(&mission.tree->node);
	missionlayers(1);
	missionon = 0;
	wl_list_for_each(m, &mons, link)
		spacebar(m);
	motionnotify(0, NULL, 0, 0, 0, 0);
}

static void
missiongo(int to)
{
	mission.held = 0;
	mission.from = mission.p;
	mission.to = to;
	mission.start = timems();
	if (!to)
		missionhover(NULL);
	if (selmon)
		wlr_output_schedule_frame(selmon->wlr_output);
}

static void
missionclose(Client *c)
{
	/* Back to the desktop, with window c in front unless it is NULL */
	Card *k;

	if (!missionon)
		return;
	if (c && c->mon) {
		selmon = c->mon;
		focusclient(c, NULL, 1);
		arrange(selmon);
		wl_list_for_each(k, &mission.cards, link)
			if (k->c == c)
				wlr_scene_node_raise_to_top(&k->g->tree->node);
	}
	missiongo(0);
}

static void
togglemission(const Arg *arg)
{
	if (missionon && mission.to)
		missionclose(NULL);
	else if (missionstart())
		missiongo(1);
}

static int
missionstep(double now)
{
	/* Returns 1 while something moves */
	double dt = mission.last > 0 ? MIN(MAX(0.0, now - mission.last), 40.0) : 0, f = 1 - exp(-dt / 60);
	Card *k, *tmp;
	int i, moving = 0;

	if (!missionon)
		return 0;
	mission.last = now;
	if (!mission.held) {
		double rest = ease(mission.start, now, missionms);
		mission.p = mission.to + (mission.from - mission.to) * rest;
		moving = rest > 0;
		if (!moving && !mission.to) {
			missiondone();
			return 0;
		}
	}
	wlr_scene_rect_set_color(mission.shade, (float[4]){0, 0, 0, (float)(0.35 * mission.p)});
	for (i = 0; i < mission.npills; i++)
		wlr_scene_buffer_set_opacity(mission.pill[i].b, (float)mission.p);
	if (mission.cross)
		wlr_scene_buffer_set_opacity(mission.cross, (float)mission.p);
	wl_list_for_each_safe(k, tmp, &mission.cards, link) {
		Genie *g = k->g;
		struct wlr_box *b = &k->c->geom;
		double p = mission.p, bw = k->c->bw, rest = k->off0 != k->off1 ? ease(k->start, now, slidems) : 0;
		double away = MAX(MAX(fabs(k->to.x - k->x), fabs(k->to.y - k->y)),
				MAX(fabs(k->to.width - k->w), fabs(k->to.height - k->h)));

		if (rest <= 0 && k->off1) {
			carddestroy(k);
			continue;
		}
		if (rest <= 0)
			k->off0 = 0;
		if (away < 0.5)
			f = 1;
		moving |= rest > 0 || away >= 0.5;
		k->x += (k->to.x - k->x) * f;
		k->y += (k->to.y - k->y) * f;
		k->w += (k->to.width - k->w) * f;
		k->h += (k->to.height - k->h) * f;
		f = 1 - exp(-dt / 60);
		geniepicture(g);
		g->x = b->x + bw + (k->x - b->x - bw) * p + k->off1 + (k->off0 - k->off1) * rest;
		g->y = b->y + bw + (k->y - b->y - bw) * p;
		g->w = MAX(1, b->width - 2 * bw + (k->w - b->width + 2 * bw) * p);
		g->h = MAX(1, b->height - 2 * bw + (k->h - b->height + 2 * bw) * p);
		g->end = g->y + g->h + 1000; /* no Dock to be cut off at */
		g->neck = g->w;
		g->neckx = g->x;
		g->bcolor = k->c->bcolor;
		geniedraw(g);
	}
	return moving;
}

static void
missionframes(Monitor *m, struct timespec *now)
{
	/* The scene thinks these windows are hidden; let them draw while it moves */
	Card *k;

	if (missionon)
		wl_list_for_each(k, &mission.cards, link)
			if (k->c->mon == m)
				wlr_surface_send_frame_done(client_surface(k->c), now);
}

static int
missionpointer(void)
{
	/* Is the overview what lies under the pointer, not the bar or the Dock? */
	LayerSurface *l = NULL;

	if (!missionon || !mission.to || mission.held || locked)
		return 0;
	xytonode(cursor->x, cursor->y, NULL, NULL, &l, NULL, NULL);
	return !l || l->layer_surface->current.layer < ZWLR_LAYER_SHELL_V1_LAYER_TOP;
}

static int
missioncross(void)
{
	/* Is the pointer on the button that closes the window? */
	return mission.cross && mission.hover
		&& wlr_box_contains_point(&mission.crossbox, cursor->x, cursor->y);
}

static void
missionmotion(void)
{
	Card *k;

	if (!missionpointer())
		return;
	wlr_cursor_set_xcursor(cursor, cursor_mgr, "default");
	if (missioncross()) /* it reaches a little past its window */
		return;
	wl_list_for_each_reverse(k, &mission.cards, link)
		if (!k->off1 && wlr_box_contains_point(&k->to, cursor->x, cursor->y))
			break;
	missionhover(&k->link == &mission.cards ? NULL : k);
}

static int
missionpress(void)
{
	int i;

	if (!missionpointer())
		return 0;
	for (i = 0; i < mission.npills; i++)
		if (wlr_box_contains_point(&mission.pill[i].box, cursor->x, cursor->y)) {
			selmon = mission.pill[i].m;
			view(&(Arg){.ui = mission.pill[i].tag});
			return 1;
		}
	if (missioncross()) {
		/* The overview stays; the window may still ask whether to save */
		mission.closed = timems();
		client_send_close(mission.hover->c);
		return 1;
	}
	if (mission.closed > 0 && timems() - mission.closed < 400)
		return 1; /* second half of a double click: do not pick another window */
	missionmotion();
	missionclose(mission.hover ? mission.hover->c : NULL);
	return 1;
}

static int
missionkeys(void)
{
	/* Does the overview have the keyboard? Not while e.g. Spotlight is open */
	return missionon && mission.to && !locked
		&& toplevel_from_wlr_surface(seat->keyboard_state.focused_surface, NULL, NULL) != LayerShell;
}

static int
missionkey(xkb_keysym_t sym)
{
	Card *k, *best = NULL, *old = mission.hover;
	double dx = 0, dy = 0, score = HUGE_VAL;

	switch (sym) {
	case XKB_KEY_Escape:
		missionclose(NULL);
		return 1;
	case XKB_KEY_Return:
	case XKB_KEY_KP_Enter:
	case XKB_KEY_space:
		missionclose(old ? old->c : NULL);
		return 1;
	case XKB_KEY_Tab: {
		struct wl_list *l = old ? old->link.next : mission.cards.next;
		if (l == &mission.cards)
			l = l->next;
		if (l != &mission.cards)
			missionhover(wl_container_of(l, k, link));
		return 1;
	}
	case XKB_KEY_Left: dx = -1; break;
	case XKB_KEY_Right: dx = 1; break;
	case XKB_KEY_Up: dy = -1; break;
	case XKB_KEY_Down: dy = 1; break;
	default:
		return 0;
	}
	if (!old && !wl_list_empty(&mission.cards)) /* from the focused window */
		old = best = wl_container_of(mission.cards.prev, k, link);
	wl_list_for_each(k, &mission.cards, link) {
		double x, y, along, side;
		if (k == old || k->off1)
			continue;
		x = k->to.x + k->to.width / 2.0 - old->to.x - old->to.width / 2.0;
		y = k->to.y + k->to.height / 2.0 - old->to.y - old->to.height / 2.0;
		along = x * dx + y * dy;
		side = fabs(x * dy) + fabs(y * dx);
		if (along > 1 && along + 2 * side < score) {
			score = along + 2 * side;
			best = k;
		}
	}
	if (best)
		missionhover(best);
	return 1;
}

/* --- three fingers --- */

static void
swipeplace(double off)
{
	/* The desktop moved sideways by off px, its neighbour right beside it */
	Monitor *m = swipe.m;
	uint32_t old = m->tagset[m->seltags], new = off < 0 ? swipe.next : off > 0 ? swipe.prev : 0;
	int side = off < 0 ? m->m.width : -m->m.width;
	Client *c;

	swipe.off = off;
	stepnow = timems();
	wl_list_for_each(c, &clients, link) {
		struct wlr_box b = c->geom;
		if (c->mon != m || (c->tags & old && c->tags & new))
			continue;
		if (!(c->tags & (old | new))) {
			if (c->anim.out) {
				c->anim.out = c->anim.active = 0;
				wlr_scene_node_set_enabled(&c->scene->node, 0);
			}
			continue;
		}
		c->anim.active = c->anim.fade = 0;
		dropold(c);
		c->anim.out = !(c->tags & old);
		b.x += (int)lround(off) + (c->anim.out ? side : 0);
		wlr_scene_node_set_enabled(&c->scene->node, 1);
		animframe(c, b);
	}
	wlr_output_schedule_frame(m->wlr_output);
}

static int
swipesides(Monitor *m)
{
	/* The next desktops in use or full screen windows; past the last one an
	 * empty desktop */
	uint32_t cur = m->tagset[m->seltags], list[32], desk = deskof(cur);
	int i, n = spacelist(m, list), lo = 0, hi = 0;

	for (i = 0; i < n; i++)
		if (list[i] & cur)
			hi = i;
	for (i = n - 1; i >= 0; i--)
		if (list[i] & cur)
			lo = i;
	swipe.next = hi + 1 < n ? list[hi + 1] : 0;
	swipe.prev = lo > 0 ? list[lo - 1] : 0;
	if (!swipe.next && focustop(m) && 32 - __builtin_clz(desk) < TAGCOUNT)
		swipe.next = 1u << (32 - __builtin_clz(desk));
	if (!swipe.prev && focustop(m) && !(desk & 1))
		swipe.prev = (desk & -desk) >> 1;
	return swipe.next || swipe.prev;
}

static void
swiperelease(int cancelled)
{
	/* Go on to the neighbour, or back */
	Monitor *m = swipe.m;
	double off = swipe.off, w = m->m.width, v = swipe.v;
	uint32_t new = off < 0 ? swipe.next : off > 0 ? swipe.prev : 0;
	int dir = off < 0 ? -1 : 1, on;
	Client *c;

	on = new && !cancelled && v * dir > -0.3 && (fabs(off) > 0.3 * w || v * dir > 0.5);
	if (on) {
		selmon = m;
		view(&(Arg){.ui = new}); /* slides on from where the windows are */
	}
	wl_list_for_each(c, &clients, link) {
		double freq = 2.0 * PI / slidems, most;
		if (c->mon != m || !c->tags || !c->scene->node.enabled)
			continue;
		if (!on)
			animstart(c, c->anim.cur, c->anim.out ? -dir * (int)w : 0);
		if (!c->anim.active)
			continue;
		c->anim.freq = freq;
		c->anim.damp = 1.0;
		/* keep the speed of the fingers, but never shoot past */
		most = freq * fabs(c->anim.d[0]);
		c->anim.v[0] = c->anim.d[0] * v < 0 ? MIN(most, MAX(-most, v)) : 0;
	}
	wlr_output_schedule_frame(m->wlr_output);
}

static void
swipeend(int cancelled)
{
	int mode = swipe.mode;

	swipe.mode = SwipeNone;
	if (mode == SwipeSide && swipe.m)
		swiperelease(cancelled);
	else if (mode == SwipeUp && missionon)
		missiongo(cancelled ? swipe.from > 0.5 : fabs(swipe.v) > 0.0015
				? swipe.v > 0 : mission.p > 0.5);
}

static void
missionkill(void)
{
	/* The screen is locked or changes: no overview, no half moved desktop */
	swipeend(1);
	swipe.m = NULL;
	missiondone();
}

static void
swipebegin(struct wl_listener *listener, void *data)
{
	struct wlr_pointer_swipe_begin_event *e = data;

	wlr_idle_notifier_v1_notify_activity(idle_notifier, seat);
	swipeend(1);
	swipepassed = 0;
	if (gesturesoff)
		return;
	if ((swipepassed = e->fingers != 3)) {
		wlr_pointer_gestures_v1_send_swipe_begin(gestures, seat, e->time_msec, e->fingers);
		return;
	}
	if (locked || cursor_mode != CurNormal || seat->drag || !(selmon = xytomon(cursor->x, cursor->y)))
		return;
	titlereveal(NULL);
	spacebar(selmon);
	memset(&swipe, 0, sizeof(swipe));
	swipe.mode = SwipeNew;
	swipe.m = selmon;
	swipe.last = e->time_msec;
}

static void
swipeupdate(struct wl_listener *listener, void *data)
{
	struct wlr_pointer_swipe_update_event *e = data;
	double dt = MAX(1.0, (double)(e->time_msec - swipe.last)), old, w;
	Genie *g, *tmp;

	wlr_idle_notifier_v1_notify_activity(idle_notifier, seat);
	if (swipepassed) {
		wlr_pointer_gestures_v1_send_swipe_update(gestures, seat, e->time_msec, e->dx, e->dy);
		return;
	}
	swipe.dx += e->dx;
	swipe.dy += e->dy;
	swipe.last = e->time_msec;
	switch (swipe.mode) {
	case SwipeNew: /* which way? */
		if (hypot(swipe.dx, swipe.dy) < 12)
			return;
		if (fabs(swipe.dx) > fabs(swipe.dy)) {
			if (missionon || !animms || wl_list_length(&mons) != 1) {
				swipe.mode = swipesides(swipe.m) ? SwipeStep : SwipeNone;
			} else {
				swipesides(swipe.m);
				wl_list_for_each_safe(g, tmp, &genies, link)
					genieend(g);
				swipe.mode = SwipeSide;
			}
		} else if (missionon ? swipe.dy > 0 || !mission.to : swipe.dy < 0) {
			swipe.mode = missionstart() ? SwipeUp : SwipeNone;
			swipe.from = mission.p;
			mission.held = 1;
			mission.to = 1;
			missionhover(NULL);
		} else {
			swipe.mode = SwipeNone;
		}
		swipe.dx = swipe.dy = 0;
		return;
	case SwipeSide:
		w = swipe.m->m.width;
		old = swipe.off;
		swipe.dx = MIN(swipewide, MAX(-swipewide, swipe.dx));
		swipeplace(swipe.dx / swipewide * w * ((swipe.dx < 0 ? swipe.next : swipe.prev) ? 1 : 0.12));
		swipe.v = 0.6 * swipe.v + 0.4 * (swipe.off - old) / dt;
		return;
	case SwipeStep: /* one desktop per swipe */
		if (fabs(swipe.dx) < swipewide / 5.0)
			return;
		swipe.mode = SwipeNone;
		if (swipe.dx < 0 ? swipe.next : swipe.prev) {
			selmon = swipe.m;
			view(&(Arg){.ui = swipe.dx < 0 ? swipe.next : swipe.prev});
		}
		return;
	case SwipeUp:
		if (!missionon) {
			swipe.mode = SwipeNone;
			return;
		}
		old = mission.p;
		mission.p = MIN(1.0, MAX(0.0, swipe.from - swipe.dy / swipehigh));
		swipe.v = 0.6 * swipe.v + 0.4 * (mission.p - old) / dt;
		wlr_output_schedule_frame(swipe.m->wlr_output);
		return;
	}
}

static void
swipestop(struct wl_listener *listener, void *data)
{
	struct wlr_pointer_swipe_end_event *e = data;

	if (swipepassed)
		wlr_pointer_gestures_v1_send_swipe_end(gestures, seat, e->time_msec, e->cancelled);
	if (e->time_msec - swipe.last > 60)
		swipe.v = 0; /* the fingers rested before they let go */
	swipeend(e->cancelled);
}

static void
pinchbegin(struct wl_listener *listener, void *data)
{
	struct wlr_pointer_pinch_begin_event *e = data;
	wlr_idle_notifier_v1_notify_activity(idle_notifier, seat);
	if ((pinchpassed = !gesturesoff))
		wlr_pointer_gestures_v1_send_pinch_begin(gestures, seat, e->time_msec, e->fingers);
}

static void
pinchupdate(struct wl_listener *listener, void *data)
{
	struct wlr_pointer_pinch_update_event *e = data;
	if (pinchpassed)
		wlr_pointer_gestures_v1_send_pinch_update(gestures, seat, e->time_msec, e->dx, e->dy,
				e->scale, e->rotation);
}

static void
pinchend(struct wl_listener *listener, void *data)
{
	struct wlr_pointer_pinch_end_event *e = data;
	if (pinchpassed)
		wlr_pointer_gestures_v1_send_pinch_end(gestures, seat, e->time_msec, e->cancelled);
}

static void
holdbegin(struct wl_listener *listener, void *data)
{
	struct wlr_pointer_hold_begin_event *e = data;
	if ((holdpassed = !gesturesoff))
		wlr_pointer_gestures_v1_send_hold_begin(gestures, seat, e->time_msec, e->fingers);
}

static void
holdend(struct wl_listener *listener, void *data)
{
	struct wlr_pointer_hold_end_event *e = data;
	if (holdpassed)
		wlr_pointer_gestures_v1_send_hold_end(gestures, seat, e->time_msec, e->cancelled);
}

static int
loadswitches(void)
{
	/* The switches of the menu bar (deskswitch writes them and sends SIGUSR2).
	 * No file = all on. Returns 1 if one has changed. */
	char path[PATH_MAX], name[32];
	int on, nomission = 0, nogestures = 0, changed;
	FILE *f;

	snprintf(path, sizeof(path), "%s/%s", getenv("HOME"), switchfile);
	if ((f = fopen(path, "r"))) {
		while (fscanf(f, "%31s %d", name, &on) == 2) {
			if (!strcmp(name, "mission"))
				nomission = !on;
			else if (!strcmp(name, "gestures"))
				nogestures = !on;
		}
		fclose(f);
	}
	changed = nomission != missionoff || nogestures != gesturesoff;
	missionoff = nomission;
	gesturesoff = nogestures;
	if (gesturesoff)
		swipeend(1);
	if (missionoff && missionon)
		missionclose(NULL);
	return changed;
}

static struct wl_listener gesturelisteners[] = {
	{.notify = swipebegin}, {.notify = swipeupdate}, {.notify = swipestop},
	{.notify = pinchbegin}, {.notify = pinchupdate}, {.notify = pinchend},
	{.notify = holdbegin}, {.notify = holdend},
};

static void
gesturesetup(void)
{
	struct wl_signal *s[] = {
		&cursor->events.swipe_begin, &cursor->events.swipe_update, &cursor->events.swipe_end,
		&cursor->events.pinch_begin, &cursor->events.pinch_update, &cursor->events.pinch_end,
		&cursor->events.hold_begin, &cursor->events.hold_end,
	};
	size_t i;

	gestures = wlr_pointer_gestures_v1_create(dpy);
	for (i = 0; i < LENGTH(s); i++)
		wl_signal_add(s[i], &gesturelisteners[i]);
}
