/* Title bar with the three macOS buttons: close, minimise, full screen.
 *
 * It is drawn by dwl itself, so every window has it, whatever toolkit it uses;
 * only those that have a title bar of their own do without (titleown()).
 * c->th is its height, 0 for full screen windows; the client gets the rest of
 * c->geom. Over a full screen window it shows while the pointer is at the top
 * edge (titlepeek, space.h), on top of the contents and below the menu bar. In the middle: the name of the
 * process, as pkill and ps know it, and its PID. All parts are scene buffers, so the fades and the genie pick them
 * up like any other part of the window. The pictures are shared by all windows
 * and made once (buttons) or once per colour change (strip, a single pixel).
 *
 * Flow: titlecreate() at map, titleframe() places it, titlepaint() picks the
 * pictures, titlebutton() handles clicks. Knob in config.h: titlepx. */

enum { TitleClose, TitleMin, TitleFull, TitleButtons };
enum { TB_R = 6, TB_X = 18, TB_STEP = 20, TB_W = TB_X + 2 * TB_STEP + 14 }; /* px */

typedef struct {
	struct wlr_buffer base;
	int width;
	uint32_t data[];
} Picture;

#include <pango/pangocairo.h>

static struct wlr_buffer *titlebg[2][2]; /* [focused][translucent] */
static struct wlr_buffer *titlebtn[2][3]; /* [full screen][unfocused, focused, pointer over them] */
static Client *titlehover, *titlepress, *titlepeek;
static int titlepressed; /* button that went down in titlepress */

static void
picturedestroy(struct wlr_buffer *b)
{
	Picture *p = wl_container_of(b, p, base);
	wlr_buffer_finish(b);
	free(p);
}

static bool
pictureread(struct wlr_buffer *b, uint32_t flags, void **data, uint32_t *format, size_t *stride)
{
	Picture *p = wl_container_of(b, p, base);
	if (flags & WLR_BUFFER_DATA_PTR_ACCESS_WRITE)
		return false;
	*data = p->data;
	*format = DRM_FORMAT_ARGB8888;
	*stride = (size_t)p->width * 4;
	return true;
}

static void
picturedone(struct wlr_buffer *b)
{
}

static const struct wlr_buffer_impl pictureimpl = {
	.destroy = picturedestroy,
	.begin_data_ptr_access = pictureread,
	.end_data_ptr_access = picturedone,
};

static Picture *
picture(int w, int h)
{
	Picture *p = ecalloc(1, sizeof(*p) + (size_t)(w * h) * sizeof(p->data[0]));
	p->width = w;
	wlr_buffer_init(&p->base, &pictureimpl, w, h);
	return p;
}

static uint32_t
premul(const double c[3], double a)
{
	return (uint32_t)lround(a * 255) << 24 | (uint32_t)lround(c[0] * a * 255) << 16
		| (uint32_t)lround(c[1] * a * 255) << 8 | (uint32_t)lround(c[2] * a * 255);
}

static double
segment(double x, double y, double x0, double y0, double x1, double y1)
{
	/* distance of a point from a line segment */
	double dx = x1 - x0, dy = y1 - y0;
	double t = ((x - x0) * dx + (y - y0) * dy) / (dx * dx + dy * dy);
	t = MIN(1.0, MAX(0.0, t));
	return hypot(x - x0 - t * dx, y - y0 - t * dy);
}

static double
glyph(int button, double x, double y)
{
	/* distance from the sign inside a button, seen from its centre */
	switch (button) {
	case TitleClose:
		return MIN(segment(x, y, -2.4, -2.4, 2.4, 2.4), segment(x, y, -2.4, 2.4, 2.4, -2.4));
	case TitleMin:
		return segment(x, y, -3.1, 0, 3.1, 0);
	default: /* two triangles that point outwards */
		x = fabs(x - y) < 1.3 ? HUGE_VAL : x < y ? -x : x;
		y = x == HUGE_VAL ? 0 : y;
		return x == HUGE_VAL ? 9 : MAX(fabs(x), fabs(y)) < 3.0 ? 0 : 9;
	}
}

static void
titlebuttons(void)
{
	static const double colour[TitleButtons][3] = {
		{1.0, 0.373, 0.341}, {0.996, 0.737, 0.180}, {0.157, 0.784, 0.251}};
	static const double grey[3] = {0.42, 0.42, 0.44};
	int full, kind, n, i, x, y, k;
	Picture *p;

	for (n = 0; n < 6; n++) {
		full = n / 3;
		kind = n % 3;
		p = picture(TB_W, titlepx);
		for (i = 0; i < TitleButtons; i++)
			for (y = 0; y < titlepx; y++)
				for (x = 0; x < TB_W; x++) {
					double dx = x + 0.5 - (TB_X + i * TB_STEP), dy = y + 0.5 - titlepx / 2.0;
					double r = hypot(dx, dy), a = MIN(1.0, MAX(0.0, TB_R + 0.5 - r)), ink = 0, c[3];
					if (a <= 0)
						continue;
					/* like macOS, a full screen window cannot be minimised */
					if (kind == 2 && !(full && i == TitleMin))
						ink = 0.62 * MIN(1.0, MAX(0.0, 1.15 - glyph(i, dx, dy)));
					ink = MAX(ink, 0.18 * MIN(1.0, MAX(0.0, r - TB_R + 1.0))); /* rim */
					for (k = 0; k < 3; k++)
						c[k] = (kind && !(full && i == TitleMin) ? colour[i] : grey)[k] * (1 - ink);
					p->data[y * TB_W + x] = premul(c, a);
				}
		titlebtn[full][kind] = &p->base;
	}
}

static void
titlecolors(void)
{
	/* the wallpaper's dark colour, a little lighter on the focused window */
	int focused, clear, k;

	for (focused = 0; focused < 2; focused++)
		for (clear = 0; clear < 2; clear++) {
			Picture *p = picture(1, 1);
			double c[3];
			for (k = 0; k < 3; k++)
				c[k] = rootcolor[k] + (1.0 - rootcolor[k]) * (focused ? 0.09 : 0.03);
			p->data[0] = premul(c, clear ? 0.72 : 1.0);
			if (titlebg[focused][clear])
				wlr_buffer_drop(titlebg[focused][clear]); /* windows still hold it */
			titlebg[focused][clear] = &p->base;
		}
}

static struct wlr_buffer *
titletext(const char *text)
{
	/* White on nothing */
	PangoFontDescription *font;
	PangoLayout *layout;
	cairo_surface_t *s;
	cairo_t *cr;
	Picture *p;
	int w, h;

	s = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 1, 1);
	cr = cairo_create(s);
	layout = pango_cairo_create_layout(cr);
	font = pango_font_description_from_string(titlefont);
	pango_layout_set_font_description(layout, font);
	pango_layout_set_text(layout, text, -1);
	pango_layout_get_pixel_size(layout, &w, &h);
	cairo_destroy(cr);
	cairo_surface_destroy(s);

	p = picture(w = MAX(w, 1), titlepx);
	s = cairo_image_surface_create_for_data((unsigned char *)p->data, CAIRO_FORMAT_ARGB32,
			w, titlepx, w * 4);
	cr = cairo_create(s);
	cairo_set_source_rgb(cr, 1, 1, 1);
	cairo_move_to(cr, 0, (titlepx - h) / 2);
	pango_cairo_show_layout(cr, layout);
	cairo_destroy(cr);
	cairo_surface_destroy(s);
	pango_font_description_free(font);
	g_object_unref(layout);
	return &p->base;
}

static struct wlr_buffer *
titlename(Client *c)
{
	/* "name (PID)"; the same name works with pkill */
	char path[32], comm[32] = "", text[64];
	pid_t pid = client_get_pid(c);
	FILE *f;

	snprintf(path, sizeof(path), "/proc/%d/comm", (int)pid);
	if (pid <= 0 || !(f = fopen(path, "r")))
		return NULL;
	if (fgets(comm, sizeof(comm), f))
		comm[strcspn(comm, "\n")] = '\0';
	fclose(f);
	snprintf(text, sizeof(text), "%s (%d)", comm, (int)pid);
	return titletext(text);
}

static void
titleshow(struct wlr_scene_buffer *b, struct wlr_buffer **shown, struct wlr_buffer *pic)
{
	/* The scene lets go of a picture once it is on the GPU, so remember it here */
	if (*shown == pic)
		return;
	wlr_scene_buffer_set_buffer(b, pic);
	if (*shown)
		wlr_buffer_unlock(*shown);
	*shown = wlr_buffer_lock(pic);
}

static void
titlepaint(Client *c)
{
	struct wlr_buffer *bg, *btn;
	int focused = c->bcolor == focuscolor;

	if (!c->title)
		return;
	bg = titlebg[focused][c->blur->node.enabled];
	btn = titlebtn[!!c->isfullscreen][c == titlehover ? 2 : focused];
	titleshow(c->title, &c->titlepic[0], bg);
	titleshow(c->buttons, &c->titlepic[1], btn);
	wlr_scene_buffer_set_opacity(c->name, c->title->opacity * (focused ? 0.92f : 0.5f));
}

static void
titledrop(Client *c)
{
	/* the scene nodes are gone already */
	int i;

	c->title = c->buttons = c->name = NULL;
	for (i = 0; i < 3; i++) {
		if (c->titlepic[i])
			wlr_buffer_unlock(c->titlepic[i]);
		c->titlepic[i] = NULL;
	}
}

static int
titleown(Client *c)
{
	/* Does it draw a title bar itself? GTK apps with a toolbar at the top and
	 * Floorp do: their surface is larger than the window, for a shadow. Asked
	 * when the window opens. The place of the buttons in them is set by
	 * org.gnome.desktop.wm.preferences button-layout, their look by gtk.css
	 * and Floorp's userChrome.css */
	return c->type == XDGShell && !c->decoration && c->surface.xdg->geometry.x > 0;
}

static int
titleheight(Client *c)
{
	const char *instance = client_get_instance(c);
	return c->isfullscreen || c->ownbar || client_is_unmanaged(c)
		|| (instance && !strcmp(instance, "barpop")) ? 0 : titlepx;
}

static void
titlecreate(Client *c)
{
	struct wlr_buffer *name;

	if (!titlebtn[0][0]) {
		titlebuttons();
		titlecolors();
	}
	c->title = wlr_scene_buffer_create(c->scene, NULL);
	c->buttons = wlr_scene_buffer_create(c->scene, NULL);
	c->name = wlr_scene_buffer_create(c->scene, NULL);
	c->title->node.data = c->buttons->node.data = c->name->node.data = c;
	if ((name = titlename(c))) {
		wlr_scene_buffer_set_dest_size(c->name, name->width, titlepx);
		titleshow(c->name, &c->titlepic[2], name);
		wlr_buffer_drop(name); /* freed with the window */
	}
	wlr_scene_buffer_set_dest_size(c->buttons, TB_W, titlepx);
	titlepaint(c);
}

static int
titleshown(Client *c)
{
	/* height of the title bar on the screen */
	return c->th ? c->th : c == titlepeek ? titlepx : 0;
}

static void
titleframe(Client *c, int width, float alpha)
{
	/* width: of this frame, without the borders */
	int h = titleshown(c), on = h > 0 && !c->anim.genie, bw = (int)c->bw, y = bw + titletop(c);
	int r = c->isfullscreen ? 0 : cornerradius;

	wlr_scene_node_set_enabled(&c->title->node, on);
	wlr_scene_node_set_enabled(&c->buttons->node, on && width >= TB_W);
	wlr_scene_node_set_enabled(&c->name->node, on && c->titlepic[2]
			&& width >= c->name->dst_width + 2 * TB_W);
	if (!h)
		return;
	wlr_scene_node_set_position(&c->title->node, bw, y);
	wlr_scene_node_set_position(&c->buttons->node, bw, y);
	wlr_scene_node_set_position(&c->name->node, bw + (width - c->name->dst_width) / 2, y);
	wlr_scene_buffer_set_dest_size(c->title, width, h);
	wlr_scene_buffer_set_corner_radii(c->title, corner_radii_new(r, r, 0, 0));
	wlr_scene_buffer_set_opacity(c->title, alpha);
	wlr_scene_buffer_set_opacity(c->buttons, alpha);
	titlepaint(c);
}

static Client *
titleat(struct wlr_scene_node *node)
{
	/* The window whose title bar this scene node is part of */
	Client *c = node && node->type == WLR_SCENE_NODE_BUFFER ? node->data : NULL;
	return c && (c->type == XDGShell || c->type == X11) && c->title
		&& (node == &c->title->node || node == &c->buttons->node || node == &c->name->node) ? c : NULL;
}

static struct wlr_buffer *
picof(struct wlr_scene_buffer *b)
{
	/* The picture of any part of a window, for copies of it */
	Client *c = titleat(&b->node);
	return b->buffer || !c ? b->buffer : c->titlepic[b == c->buttons ? 1 : b == c->name ? 2 : 0];
}

static int
titlehit(Client *c)
{
	/* The button of c under the pointer, or -1 */
	double x = cursor->x - c->geom.x - c->bw - (TB_X - TB_STEP / 2);
	double y = cursor->y - c->geom.y - c->bw - titletop(c);
	if (x < 0 || y < 0 || y >= titleshown(c) || x >= TitleButtons * TB_STEP)
		return -1;
	return (int)(x / TB_STEP);
}

static void
titlemotion(Client *c)
{
	/* c: window whose title bar is under the pointer, or NULL */
	Client *old = titlehover;
	titlehover = c && titlehit(c) >= 0 ? c : NULL;
	if (old == titlehover)
		return;
	if (old)
		titlepaint(old);
	if (titlehover)
		titlepaint(titlehover);
}

static void
titlereveal(Client *c)
{
	/* Show the title bar of full screen window c, or of none */
	Client *old = titlepeek;

	if (old == c)
		return;
	titlepeek = c;
	if (!c)
		peeking = 0;
	if (old)
		titleframe(old, old->anim.cur.width, 1.0f);
	if (c)
		titleframe(c, c->anim.cur.width, 1.0f);
}

static void
titleforget(Client *c)
{
	if (titlepeek == c)
		titlepeek = NULL;
	if (titlehover == c)
		titlehover = NULL;
	if (titlepress == c)
		titlepress = NULL;
}

static int
titledown(Client *c)
{
	/* Left button went down on the title bar of c, which has the focus now */
	if ((titlepressed = titlehit(c)) >= 0) {
		titlepress = c;
	} else if (!c->isfullscreen && (c->isfloating || !c->mon->lt[c->mon->sellt]->arrange)) {
		grabc = c;
		cursor_mode = CurMove;
		grabcx = (int)round(cursor->x) - c->geom.x;
		grabcy = (int)round(cursor->y) - c->geom.y;
	}
	return 1;
}

static void
titleup(void)
{
	/* Like macOS: only counts when let go over the same button */
	Client *c = titlepress;

	titlepress = NULL;
	if (titlehit(c) != titlepressed)
		return;
	titlereveal(NULL);
	switch (titlepressed) {
	case TitleClose:
		client_send_close(c);
		break;
	case TitleMin:
		focusclient(c, NULL, 1);
		if (c == focustop(selmon))
			minimizeclient(NULL);
		break;
	case TitleFull:
		setfullscreen(c, !c->isfullscreen);
		break;
	}
}
