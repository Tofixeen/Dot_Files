/* macOS genie: a minimised window pours into the icon of its app in the Dock
 * (see dock.h; without one: the middle of the bottom edge), a restored one
 * comes back out.
 *
 * Each window is one mesh that the GPU bends (wlr_scene_buffer_set_mesh() in
 * scenefx-0.5-local.patch), so several at once cost little more than one. A
 * window has at most one Genie: pressing the key again turns it round where it
 * is. Knobs in config.h: minms (duration) and minscale (width of the neck).
 *
 * The same funnel serves a Dock at the left or right, turned by 90 degrees: the
 * window's vertical edge next to the Dock narrows to the icon. "Along" means the
 * way towards the Dock (down, right, or left counted as -x), "across" the other
 * axis.
 *
 * Flow: genie() starts or turns one, geniestep() moves it once per frame,
 * genieend() hands the screen back to the real window. */

struct Genie {
	struct wl_list link;
	Client *c;
	Monitor *mon;
	int in; /* coming back */
	int side; /* the Dock is at the left (-1), at the bottom (0) or at the right (1) */
	double p, v; /* 0 = window in its place, 1 = gone; change per ms */
	double last, waited; /* ms: time of the last frame, time spent waiting for the client */
	double x, y, w, h; /* the flat window without its border */
	double end, neck, neckx; /* where it goes: far edge of the icon (along), its size and start (across) */
	double toend, toneck, toneckx; /* the same, once it has glided there */
	struct wlr_box full; /* size of the client's picture, which part[] adds up to */
	struct { struct wlr_scene_buffer *b; const struct wlr_buffer *shown; struct wlr_box box; } part[64];
	int n, top; /* top: height of the title bar */
	const float *bcolor;
	struct wlr_scene_tree *tree;
	struct wlr_scene_shadow *shadow;
	struct wlr_scene_blur *blur; /* translucent windows only */
};

static struct wl_list genies;
static void geniedraw(Genie *g);

static double
smooth(double u)
{
	u = MIN(1.0, MAX(0.0, u));
	return u * u * u * (u * (u * 6.0 - 15.0) + 10.0);
}

static void
geniepart(struct wlr_scene_buffer *from, int x, int y, void *data)
{
	Genie *g = data;
	struct wlr_scene_buffer *b;
	struct wlr_buffer *pic = picof(from);

	if (!pic || g->n == LENGTH(g->part))
		return;
	if (!(b = g->part[g->n].b)) {
		if (!(b = g->part[g->n].b = wlr_scene_buffer_create(g->tree, NULL)))
			return;
		b->point_accepts_input = noinput;
	}
	if (g->part[g->n].shown != pic)
		wlr_scene_buffer_set_buffer_with_options(b, pic,
				&(struct wlr_scene_buffer_set_buffer_options){
					.wait_timeline = from->WLR_PRIVATE.wait_timeline,
					.wait_point = from->WLR_PRIVATE.wait_point});
	g->part[g->n].shown = pic;
	wlr_scene_buffer_set_source_box(b, &from->src_box);
	wlr_scene_buffer_set_transform(b, from->transform);
	wlr_scene_buffer_set_corner_radii(b, from->corners);
	wlr_scene_node_set_enabled(&b->node, 1);
	g->part[g->n++].box = (struct wlr_box){x, y + g->top, from->dst_width, from->dst_height};
}

static void
geniepicture(Genie *g)
{
	/* Take over what the client shows now. Its own node is switched off, so
	 * look at the children. */
	struct wlr_scene_node *node;
	int i;

	client_get_drawn_size(g->c, &g->full);
	g->full.height += g->top = g->c->th;
	g->n = 0;
	wl_list_for_each(node, &g->c->scene_surface->children, link)
		wlr_scene_node_for_each_buffer(node, geniepart, g);
	if (g->top) {
		geniepart(g->c->title, 0, -g->top, g);
		if (g->n)
			g->part[g->n - 1].box.width = g->full.width;
		geniepart(g->c->buttons, 0, -g->top, g);
		if (g->c->titlepic[2] && g->c->name->node.enabled)
			geniepart(g->c->name, (g->full.width - g->c->name->dst_width) / 2, -g->top, g);
	}
	for (i = g->n; i < (int)LENGTH(g->part) && g->part[i].b; i++)
		wlr_scene_node_set_enabled(&g->part[i].b->node, 0);
}

static void
genietarget(Genie *g)
{
	struct wlr_box *i = &g->c->dock.icon, *m = &g->mon->m, both;
	int side = g->side;

	if (wlr_box_empty(i)) /* the Dock has not told yet, as after logging in */
		dockplace(g->c);
	g->side = 0;
	if (wlr_box_intersection(&both, i, m)) {
		/* The Dock is at the edge that the icon is closest to */
		int left = i->x - m->x, right = m->x + m->width - i->x - i->width;
		int down = m->y + m->height - i->y - i->height;

		g->side = left < MIN(right, down) ? -1 : right < MIN(left, down) ? 1 : 0;
		g->toend = g->side > 0 ? i->x + i->width : g->side < 0 ? -i->x : i->y + i->height;
		g->toneck = g->side ? i->height : i->width;
		g->toneckx = g->side ? i->y : i->x;
	} else {
		g->toend = m->y + m->height;
		g->toneck = MAX(24.0, g->w * minscale);
		g->toneckx = m->x + (m->width - g->toneck) / 2.0;
	}
	if (g->side != side) { /* the axes differ from side to side: nothing to glide along */
		g->end = g->toend;
		g->neck = g->toneck;
		g->neckx = g->toneckx;
	}
}

static void
genieglide(Genie *g, double f)
{
	/* The icon may move while the window is on its way: follow it softly */
	g->end += (g->toend - g->end) * f;
	g->neck += (g->toneck - g->neck) * f;
	g->neckx += (g->toneckx - g->neckx) * f;
}

static void
genieend(Genie *g)
{
	Client *c = g->c;

	c->anim.genie = NULL;
	wl_list_remove(&g->link);
	wlr_scene_node_destroy(&g->tree->node);
	free(g);
	animframe(c, c->anim.active ? c->anim.cur : c->geom);
}

static Genie *
geniecreate(Client *c, struct wlr_scene_tree *parent, struct wlr_box from)
{
	/* The picture of c, standing in box from */
	Genie *g = ecalloc(1, sizeof(*g));
	int bw = (int)c->bw;

	g->c = c;
	g->mon = c->mon;
	g->x = from.x + bw;
	g->y = from.y + bw;
	g->w = MAX(1, from.width - 2 * bw);
	g->h = MAX(1, from.height - 2 * bw);
	g->bcolor = c->bcolor;
	g->tree = wlr_scene_tree_create(parent);
	if (shadowblur && !c->isfullscreen)
		g->shadow = wlr_scene_shadow_create(g->tree, 0, 0, cornerradius,
				shadowblur, shadowcolor);
	if (c->blur->node.enabled) {
		g->blur = createblur(g->tree);
		wlr_scene_blur_set_should_only_blur_bottom_layer(g->blur,
				c->blur->should_only_blur_bottom_layer);
	}
	geniepicture(g);
	return g;
}

static void
genie(Client *c, int in)
{
	Genie *g = c->anim.genie;
	int turned = g != NULL;

	if (!g) {
		if (!animms || locked || missionon || !c->mon || !c->mon->wlr_output->enabled)
			return;
		/* over every window, but behind the Dock */
		g = geniecreate(c, layers[spaceshown(c->mon) ? LyrFS : LyrGenie],
				c->anim.active ? c->anim.cur : c->geom);
		g->p = in;
		g->v = (in ? -1.0 : 1.0) / minms;
		wl_list_insert(&genies, &g->link);
		c->anim.genie = g;
	}
	g->in = in;
	genietarget(g);
	if (!turned) {
		genieglide(g, 1.0);
		/* put it in its place now: its parts are made at 0,0, and another monitor
		 * there may draw before the first step (a flash on that screen) */
		geniedraw(g);
	}
	g->waited = 0;
	/* no other animation below it: the window is found in its final place */
	c->anim.active = c->anim.fade = c->anim.out = 0;
	dropold(c);
	animframe(c, c->geom);
	wlr_output_schedule_frame(g->mon->wlr_output);
}

static double
geniebend(Genie *g, double from, double at)
{
	/* The funnel at this place along the way: 0 = as wide as the window, 1 = the neck */
	return smooth(g->p / 0.55) * smooth((at - from) / MAX(1.0, g->end - from));
}

static void
geniedraw(Genie *g)
{
	/* First the edge next to the Dock is pulled to it while the funnel forms, then
	 * the window pours through it, the far edge last. */
	enum { N = WLR_SCENE_MESH_MAX_ROWS - 2 };
	int side = g->side;
	double from = side > 0 ? g->x : side < 0 ? -(g->x + g->w) : g->y; /* along */
	double len = side ? g->w : g->h;
	double start = side ? g->y : g->x, wide = side ? g->h : g->w; /* across */
	double fulllen = side ? g->full.width : g->full.height;
	double fullwide = side ? g->full.height : g->full.width;
	double end = g->end, neck = g->neck, neckx = g->neckx;
	double pour = smooth((g->p - 0.3) / 0.7);
	double top = from + (end - from) * pour;
	double bottom = from + len + (end - from - len) * smooth(g->p / 0.55);
	double sum[N + 1] = {0}, bw = g->c->isfullscreen ? 0 : g->c->bw;
	float shade = (float)MAX(0.0, 1.0 - 4.0 * g->p);
	int i, k;

	/* Slices get shorter where the funnel is narrow, like a liquid, so that
	 * nothing looks stretched */
	for (k = 0; k < N; k++)
		sum[k + 1] = sum[k] + 1.0 - pour * (1.0 - neck / wide)
				* geniebend(g, from, top + (bottom - top) * (k + 0.5) / N);

	for (i = 0; i < g->n; i++) {
		struct wlr_box *b = &g->part[i].box;
		struct wlr_scene_mesh mesh = {.rows_len = N + 2,
			.width = (float)b->width, .height = (float)b->height};
		struct wlr_scene_mesh_row *r = mesh.rows;
		double x0 = HUGE_VAL, x1 = -HUGE_VAL, y0, y1, room, sy;
		/* this part inside the window: along and across */
		double plen = side ? b->width : b->height, pwide = side ? b->height : b->width;
		double pfrom = side > 0 ? b->x : side < 0 ? g->full.width - b->x - b->width : b->y;
		double pstart = side ? b->y : b->x;

		if (b->width < 1 || b->height < 1)
			continue;
		if (i == 0) { /* the window itself, the others lie on it */
			mesh.border = (float)bw;
			memcpy(mesh.border_color, g->bcolor, sizeof(mesh.border_color));
		}
		for (k = 0; k < N; k++) {
			double v = k / (N - 1.0);
			double at = MIN(1.0, MAX(0.0, (pfrom + plen * v) / fulllen)) * N;
			int s = MIN(N - 1, (int)at);
			double y = top + (bottom - top) * (sum[s] + (sum[s + 1] - sum[s]) * (at - s)) / sum[N];
			double bend = geniebend(g, from, y);
			double x = start + (neckx - start) * bend;
			double scale = (wide + (neck - wide) * bend) / fullwide;

			r[k + 1] = (struct wlr_scene_mesh_row){.y = (float)y, .v = (float)v,
				.left = (float)(x + pstart * scale),
				.right = (float)(x + (pstart + pwide) * scale)};
			x0 = MIN(x0, r[k + 1].left);
			x1 = MAX(x1, r[k + 1].right);
		}
		/* one more row at both ends, for the border and a smooth edge */
		room = bw + 1.0;
		sy = MAX(0.01, (r[N].y - r[1].y) / plen);
		r[0] = r[1];
		r[0].y -= (float)room;
		r[0].v -= (float)(room / sy / plen);
		r[N + 1] = r[N];
		r[N + 1].y += (float)room;
		r[N + 1].v += (float)(room / sy / plen);

		x0 = floor(x0 - room);
		y0 = floor(r[0].y);
		x1 = ceil(x1 + room);
		y1 = MIN(MAX(end, ceil(bottom)), ceil(r[N + 1].y));
		for (k = 0; k < N + 2; k++) {
			/* to the left the way is counted backwards: turn it round again */
			r[k].y = (float)(side < 0 ? y1 - r[k].y : r[k].y - y0);
			if (side < 0)
				r[k].v = 1.0f - r[k].v;
			r[k].left -= (float)x0;
			r[k].right -= (float)x0;
		}
		if (side)
			wlr_scene_node_set_position(&g->part[i].b->node,
					(int)(side < 0 ? -y1 : y0), (int)x0);
		else
			wlr_scene_node_set_position(&g->part[i].b->node, (int)x0, (int)y0);
		wlr_scene_buffer_set_dest_size(g->part[i].b,
				MAX(1, (int)(side ? y1 - y0 : x1 - x0)), MAX(1, (int)(side ? x1 - x0 : y1 - y0)));
		wlr_scene_buffer_set_mesh_columns(g->part[i].b, side != 0);
		wlr_scene_buffer_set_mesh(g->part[i].b, &mesh);
	}

	/* shadow and glass cannot bend: they fade while the window still stands */
	if (g->shadow) {
		int w = (int)lround(g->w + 2 * bw), h = (int)lround(g->h + 2 * bw);
		const float *col = g->bcolor == focuscolor ? glowcolor : shadowcolor;
		float c[4] = {col[0] * shade, col[1] * shade, col[2] * shade, col[3] * shade};

		wlr_scene_node_set_enabled(&g->shadow->node, shade > 0);
		wlr_scene_node_set_position(&g->shadow->node, (int)lround(g->x - bw) - shadowblur,
				(int)lround(g->y - bw) + shadowy - shadowblur);
		wlr_scene_shadow_set_size(g->shadow, w + 2 * shadowblur, h + 2 * shadowblur);
		wlr_scene_shadow_set_clipped_region(g->shadow, (struct clipped_region){
			.area = {shadowblur, shadowblur - shadowy, w, h},
			.corners = corner_radii_all(cornerradius)});
		wlr_scene_shadow_set_color(g->shadow, c);
	}
	if (g->blur) {
		wlr_scene_node_set_enabled(&g->blur->node, shade > 0);
		wlr_scene_node_set_position(&g->blur->node, (int)lround(g->x), (int)lround(g->y));
		wlr_scene_blur_set_size(g->blur, (int)lround(g->w), (int)lround(g->h));
		wlr_scene_blur_set_corner_radii(g->blur, corner_radii_all(cornerradius));
		wlr_scene_blur_set_alpha(g->blur, shade);
	}
}

static int
geniestep(Genie *g, double now)
{
	/* Move on by one frame. Returns 1 once it is over (g is freed then). */
	Client *c = g->c;
	/* starts at the first frame shown; a late frame slows it down a little
	 * instead of making it jump */
	double dt = g->last > 0 ? MIN(MAX(0.0, now - g->last), 40.0) : 0.0;
	double goal = (g->in ? -1.0 : 1.0) / minms, away = 0;

	g->last = now;
	g->v += (goal - g->v) * (1.0 - exp(-dt / 60.0)); /* turns round softly */
	g->p = MIN(1.0, MAX(0.0, g->p + g->v * dt));
	genieglide(g, 1.0 - exp(-dt / 60.0));

	if (!g->in && g->p >= 1.0) {
		genieend(g);
		return 1;
	}
	if (g->in) {
		/* The layout may still change: glide towards the window's place, with
		 * its live picture as soon as it has drawn at the new size. Until then
		 * the old picture keeps its proportions. */
		double w = MAX(1, c->geom.width - 2 * (int)c->bw), h = MAX(1, c->geom.height - 2 * (int)c->bw);
		double x = c->geom.x + (int)c->bw, y = c->geom.y + (int)c->bw;
		double f = g->p >= 1.0 ? 1.0 : 1.0 - exp(-dt / 60.0), k;
		struct wlr_box d;
		int fresh;

		if (!VISIBLEON(c, g->mon)) { /* the tag was switched */
			genieend(g);
			return 1;
		}
		client_get_drawn_size(c, &d);
		if ((fresh = d.width == (int)w && d.height + c->th == (int)h)) {
			geniepicture(g);
		} else {
			k = MIN(w / MAX(1, g->full.width), h / MAX(1, g->full.height));
			x += (w - g->full.width * k) / 2.0;
			y += (h - g->full.height * k) / 2.0;
			w = g->full.width * k;
			h = g->full.height * k;
		}
		away = MAX(MAX(fabs(x - g->x), fabs(y - g->y)), MAX(fabs(w - g->w), fabs(h - g->h)));
		if (away < 0.5)
			f = 1.0;
		g->x += (x - g->x) * f;
		g->y += (y - g->y) * f;
		g->w += (w - g->w) * f;
		g->h += (h - g->h) * f;
		g->bcolor = c->bcolor;
		if (g->p <= 0.0 && ((fresh && away < 0.5) || (g->waited += dt) > 500)) {
			genieend(g);
			return 1;
		}
	}
	geniedraw(g);
	return 0;
}

void
minimize(Client *c)
{
	static unsigned int seq;

	if (c->isfullscreen || !c->tags || !c->mon)
		return;
	if (VISIBLEON(c, c->mon))
		genie(c, 0);
	c->minimized = c->tags;
	c->minseq = ++seq;
	c->tags = 0;
	focusclient(focustop(selmon), NULL, 1);
	arrange(c->mon);
	printstatus();
}

void
minimizeclient(const Arg *arg)
{
	/* Like Cmd-M: the focused window goes into the Dock */
	Client *c = focustop(selmon);

	if (c)
		minimize(c);
}

void
restore(Client *c)
{
	/* A window without tags comes back on the tag being looked at, but not over a
	 * full screen window, unless it belongs to it */
	Client *full = spaceshown(selmon);

	if (!selmon)
		return;
	if (full && !c->scratchkey && client_get_parent(c) != full)
		viewmon(selmon, full->desk);
	c->minimized = 0;
	c->mon = selmon;
	c->tags = selmon->tagset[selmon->seltags];
	genie(c, 1);
	focusclient(c, NULL, 1);
	arrange(selmon);
	if (c->isfullscreen && !c->space)
		setfullscreen(c, 1);
	printstatus();
}

void
restoreclient(const Arg *arg)
{
	/* The window minimised last */
	Client *c, *last = NULL;

	wl_list_for_each(c, &clients, link)
		if (c->minimized && !c->tags && (!last || c->minseq > last->minseq))
			last = c;
	if (last)
		restore(last);
}
