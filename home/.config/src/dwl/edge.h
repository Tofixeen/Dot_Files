/* Resize floating windows by dragging their edges and corners, no key needed.
 *
 * The grip is a frame around the window: edgeout px outside, edgein px inside.
 * edgeat() finds the grip under the pointer, edgegrab() starts a drag,
 * edgedrag() follows the pointer; the opposite side stays where it is.
 * Knobs in config.h: edgeout, edgein, edgecorner. */

static uint32_t grabedges; /* WLR_EDGE_* that follow the pointer */
static struct wlr_box grabbox; /* the window when the drag began */
static double grabx, graby;

static int
edgecovered(void)
{
	/* Something above the windows is under the pointer: bar, menu, full screen */
	struct wlr_surface *surface = NULL;
	Client *c = NULL;
	LayerSurface *l = NULL;

	xytonode(cursor->x, cursor->y, &surface, &c, &l, NULL, NULL);
	return (surface && wlr_xdg_popup_try_from_wlr_surface(
				wlr_surface_get_root_surface(surface)))
		|| (l && l->layer_surface->current.layer >= ZWLR_LAYER_SHELL_V1_LAYER_TOP)
		|| (c && (client_is_unmanaged(c) || c->isfullscreen));
}

static uint32_t
edgesof(Client *c, double x, double y)
{
	/* x, y: pointer inside the grip, seen from the corner of the window */
	struct wlr_box min = {0}, max = {0};
	int w = c->geom.width, h = c->geom.height;
	int cx = MIN(edgecorner, w / 3), cy = MIN(edgecorner, h / 3);
	uint32_t edges = 0;

	if (x < edgein || x >= w - edgein) /* on a side: corners reach along it */
		edges |= y < cy ? WLR_EDGE_TOP : y >= h - cy ? WLR_EDGE_BOTTOM : 0;
	if (y < edgein || y >= h - edgein)
		edges |= x < cx ? WLR_EDGE_LEFT : x >= w - cx ? WLR_EDGE_RIGHT : 0;
	edges |= x < edgein ? WLR_EDGE_LEFT : x >= w - edgein ? WLR_EDGE_RIGHT : 0;
	edges |= y < edgein ? WLR_EDGE_TOP : y >= h - edgein ? WLR_EDGE_BOTTOM : 0;

	/* windows of a fixed size */
	client_get_size_hints(c, &max, &min);
	if (max.width > 0 && max.width == min.width)
		edges &= ~(uint32_t)(WLR_EDGE_LEFT | WLR_EDGE_RIGHT);
	if (max.height > 0 && max.height == min.height)
		edges &= ~(uint32_t)(WLR_EDGE_TOP | WLR_EDGE_BOTTOM);
	return edges;
}

static Client *
edgeat(uint32_t *edges)
{
	/* The floating window whose grip is under the pointer, or NULL */
	static const int order[] = {LyrFloat, LyrTile};
	struct wlr_scene_node *node;
	size_t i;

	if (locked || seat->drag || active_constraint)
		return NULL;
	for (i = 0; i < LENGTH(order); i++)
		wl_list_for_each_reverse(node, &layers[order[i]]->children, link) {
			Client *c = node->data;
			double x, y;
			int w, h;

			if (!c || !node->enabled || !c->mon || c->anim.out || c->anim.genie
					|| (!c->isfloating && c->mon->lt[c->mon->sellt]->arrange))
				continue;
			x = cursor->x - c->geom.x;
			y = cursor->y - c->geom.y;
			w = c->geom.width;
			h = c->geom.height;
			if (x < -edgeout || y < -edgeout || x >= w + edgeout || y >= h + edgeout)
				continue;
			if (x >= edgein && y >= edgein && x < w - edgein && y < h - edgein)
				return NULL; /* its contents, they hide the windows below */
			if ((*edges = edgesof(c, x, y)))
				return edgecovered() ? NULL : c;
			if (x >= 0 && y >= 0 && x < w && y < h)
				return NULL;
		}
	return NULL;
}

static void
edgecursor(uint32_t edges)
{
	wlr_cursor_set_xcursor(cursor, cursor_mgr, wlr_xcursor_get_resize_name(edges));
}

static void
edgegrab(Client *c, uint32_t edges)
{
	grabc = c;
	cursor_mode = CurResize;
	grabedges = edges;
	grabbox = c->geom;
	grabx = cursor->x;
	graby = cursor->y;
	edgecursor(edges);
}

static void
edgedrag(void)
{
	Client *c = grabc;
	struct wlr_box b = grabbox;
	int dx = (int)round(cursor->x - grabx), dy = (int)round(cursor->y - graby);

	if (!c->mon) /* its monitor was unplugged meanwhile */
		return;
	if (grabedges & WLR_EDGE_TOP) /* keep the title bar out of the menu bar */
		dy = MAX(dy, MIN(0, c->mon->w.y - grabbox.y));
	b.width += grabedges & WLR_EDGE_LEFT ? -dx : grabedges & WLR_EDGE_RIGHT ? dx : 0;
	b.height += grabedges & WLR_EDGE_TOP ? -dy : grabedges & WLR_EDGE_BOTTOM ? dy : 0;
	b.width = MAX(b.width, MIN(grabbox.width, 120));
	b.height = MAX(b.height, MIN(grabbox.height, 80));

	/* the limits of the program first, then hold the opposite side */
	c->geom = b;
	applybounds(c, &sgeom);
	b.width = c->geom.width;
	b.height = c->geom.height;
	if (grabedges & WLR_EDGE_LEFT)
		b.x = grabbox.x + grabbox.width - b.width;
	if (grabedges & WLR_EDGE_TOP)
		b.y = grabbox.y + grabbox.height - b.height;
	resize(c, b, 1);
	c->iscentered = 1;
}
