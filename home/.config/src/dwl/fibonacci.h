/* Fibonacci layouts: port of dwm-fibonacci-20200418-c82db69.diff.
 *
 * The first window takes the mfact part on the left; every next one takes half
 * of what is left and the last one takes the rest. dwindle always goes on
 * towards the bottom right corner, spiral turns inwards clockwise.
 * Like in dwm nmaster has no effect; setcfact has none either. */

static void
fibonacci(Monitor *m, int spiralling)
{
	/* what is left to give away; each cell ends in a gap, as in tile() */
	struct wlr_box r = {m->w.x + gappx, m->w.y + gappx,
		m->w.width - gappx, m->w.height - gappx};
	struct wlr_box cell;
	int i = 0, n = 0, part, least;
	Client *c;

	wl_list_for_each(c, &clients, link)
		if (VISIBLEON(c, m) && !c->isfloating && !c->isfullscreen)
			n++;

	wl_list_for_each(c, &clients, link) {
		if (!VISIBLEON(c, m) || c->isfloating || c->isfullscreen)
			continue;
		cell = r;
		least = gappx + 2 * (int)c->bw + c->th + 40;
		if (i % 2 == 0) {
			part = i ? r.width / 2 : (int)roundf((float)r.width * m->mfact);
			if (i < n - 1 && MIN(part, r.width - part) >= least) {
				cell.width = part;
				r.width -= part;
				if (spiralling && i % 4 == 2)
					cell.x += r.width;
				else
					r.x += part;
				i++;
			} else {
				n = 0; /* last one, or no room: the others share this place */
			}
		} else {
			part = r.height / 2;
			if (i < n - 1 && part >= least) {
				cell.height = part;
				r.height -= part;
				if (spiralling && i % 4 == 3)
					cell.y += r.height;
				else
					r.y += part;
				i++;
			} else {
				n = 0;
			}
		}
		cell.width -= gappx;
		cell.height -= gappx;
		resize(c, cell, 0);
	}
}

static void
spiral(Monitor *m)
{
	fibonacci(m, 1);
}

static void
dwindle(Monitor *m)
{
	fibonacci(m, 0);
}
