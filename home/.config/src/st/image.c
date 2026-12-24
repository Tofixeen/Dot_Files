/* Pictures inside the terminal: the "Unicode placeholder" part of the kitty
 * graphics protocol. A program uploads raw pixels once (ESC _G ... ESC \) and
 * then prints U+10EEEE in every cell the picture covers; the text colour of
 * the cell is the picture's id. xdrawline() paints the slice for each cell.
 * Included by x.c. Everything else of the protocol is ignored. */

#define IMGMAX   8                  /* pictures kept; the oldest is dropped */
#define IMGBYTES (64u << 20)        /* largest accepted upload */
#define IMGDIM   8192

typedef struct {
	uint32_t id;
	int w, h, bpp, cols, rows;
	size_t len, size;
	unsigned char *px;
	Pixmap pm;                  /* scaled to cols x rows cells */
	Picture pic;
	int cw, ch;                 /* cell size pm was made for */
	unsigned long used;
} Image;

static Image images[IMGMAX];
static Image *upload;               /* the one being received */
static unsigned long imgclock;

static void
imgunscale(Image *im)
{
	if (im->pic)
		XRenderFreePicture(xw.dpy, im->pic);
	if (im->pm)
		XFreePixmap(xw.dpy, im->pm);
	im->pic = None;
	im->pm = None;
}

static void
imgfree(Image *im)
{
	imgunscale(im);
	free(im->px);
	if (upload == im)
		upload = NULL;
	memset(im, 0, sizeof(*im));
}

static Image *
imgfind(uint32_t id)
{
	int i;

	for (i = 0; i < IMGMAX; i++)
		if (images[i].px && images[i].id == id)
			return &images[i];
	return NULL;
}

static void
imgdata(const char *s)
{
	uint32_t v = 0;
	int c, n = 0;

	for (; upload && (c = (unsigned char)*s); s++) {
		if (BETWEEN(c, 'A', 'Z')) c -= 'A';
		else if (BETWEEN(c, 'a', 'z')) c -= 'a' - 26;
		else if (BETWEEN(c, '0', '9')) c -= '0' - 52;
		else if (c == '+') c = 62;
		else if (c == '/') c = 63;
		else if (c == '=') break;
		else continue;
		v = v << 6 | (uint32_t)c;
		if ((n += 6) >= 8) {
			n -= 8;
			if (upload->len == upload->size) {
				imgfree(upload); /* more than announced */
				return;
			}
			upload->px[upload->len++] = v >> n & 0xff;
		}
	}
}

int
ximage(char *ctl, const char *data)
{
	/* ctl is "Gkey=value,key=value". Returns 1 when the screen may change. */
	unsigned long k[128] = {0};
	char *p = ctl + 1;
	int i, key, act = 't', what = 'a', more, bpp;
	Image *im;

	while (*p) {
		key = (unsigned char)*p & 0x7f;
		if (p[1] != '=')
			return 0;
		p += 2;
		if (key == 'a' && *p)
			act = *p;
		else if (key == 'd' && *p)
			what = *p;
		else if (key == 't' && *p != 'd')
			return 0; /* never read files on request of a program */
		else if (key == 'o')
			return 0;
		else
			k[key] = strtoul(p, NULL, 10);
		if (!(p = strchr(p, ',')))
			break;
		p++;
	}
	more = k['m'] == 1;

	if (act == 'd') {
		for (i = 0; i < IMGMAX; i++)
			if (images[i].px && (what == 'a' || what == 'A' || ((what == 'i' || what == 'I')
					&& images[i].id == (k['i'] & 0xffffff))))
				imgfree(&images[i]);
		return 1;
	}
	if (k['s'] || k['v']) {
		if (upload) /* the previous one never finished */
			imgfree(upload);
		bpp = k['f'] == 24 ? 3 : 4;
		if ((act != 'T' && act != 't') || (k['f'] && k['f'] != 24 && k['f'] != 32) || !k['i']
				|| !BETWEEN(k['s'], 1, IMGDIM) || !BETWEEN(k['v'], 1, IMGDIM)
				|| k['s'] * k['v'] * bpp > IMGBYTES
				|| !BETWEEN(k['c'], 1, LEN(imgmarks)) || !BETWEEN(k['r'], 1, LEN(imgmarks)))
			return 0;
		if ((im = imgfind(k['i'] & 0xffffff))) {
			imgfree(im);
		} else {
			for (im = images, i = 1; i < IMGMAX && im->px; i++)
				if (!images[i].px || images[i].used < im->used)
					im = &images[i];
			imgfree(im);
		}
		im->id = k['i'] & 0xffffff;
		im->w = k['s'];
		im->h = k['v'];
		im->bpp = bpp;
		im->cols = k['c'];
		im->rows = k['r'];
		im->size = (size_t)im->w * im->h * bpp;
		im->px = xmalloc(im->size);
		im->used = ++imgclock;
		upload = im;
	}
	if (!upload)
		return 0;
	imgdata(data);
	if (more || !upload)
		return 0;
	im = upload;
	upload = NULL;
	if (im->len != im->size)
		imgfree(im);
	return 1;
}

static int
imgscale(Image *im)
{
	/* Fit into the cells, keeping the shape; every target pixel is the mean
	 * of the pixels it covers. Done once per picture and font size. */
	int W = im->cols * win.cw, H = im->rows * win.ch, w, h, ox, oy, x, y, sx, sy, x0, x1, y0, y1;
	unsigned long a, r, g, b, n, t;
	double f;
	uint32_t *out;
	unsigned char *s;
	XImage *xi;
	GC gc;

	if (im->pic && im->cw == win.cw && im->ch == win.ch)
		return 1;
	imgunscale(im);
	if (W < 1 || H < 1 || W > IMGDIM || H > IMGDIM)
		return 0;
	f = MIN((double)W / im->w, (double)H / im->h);
	w = MAX(1, MIN(W, (int)(im->w * f + 0.5)));
	h = MAX(1, MIN(H, (int)(im->h * f + 0.5)));
	ox = (W - w) / 2;
	oy = (H - h) / 2;
	out = xmalloc((size_t)W * H * 4);
	memset(out, 0, (size_t)W * H * 4);
	for (y = 0; y < h; y++) {
		y0 = (int)((long long)y * im->h / h);
		y1 = MAX(y0 + 1, (int)((long long)(y + 1) * im->h / h));
		for (x = 0; x < w; x++) {
			x0 = (int)((long long)x * im->w / w);
			x1 = MAX(x0 + 1, (int)((long long)(x + 1) * im->w / w));
			a = r = g = b = n = 0;
			for (sy = y0; sy < y1; sy++)
				for (sx = x0; sx < x1; sx++, n++) {
					s = im->px + ((size_t)sy * im->w + sx) * im->bpp;
					t = im->bpp == 4 ? s[3] : 255;
					a += t;
					r += s[0] * t;
					g += s[1] * t;
					b += s[2] * t;
				}
			n = MAX(n, 1);
			/* premultiplied, as XRender wants it */
			out[(size_t)(y + oy) * W + x + ox] = (uint32_t)(a / n) << 24
				| (uint32_t)(r / (n * 255)) << 16 | (uint32_t)(g / (n * 255)) << 8
				| (uint32_t)(b / (n * 255));
		}
	}
	xi = XCreateImage(xw.dpy, xw.vis, 32, ZPixmap, 0, (char *)out, W, H, 32, W * 4);
	if (!xi) {
		free(out);
		return 0;
	}
	x = 1;
	xi->byte_order = *(char *)&x ? LSBFirst : MSBFirst;
	im->pm = XCreatePixmap(xw.dpy, xw.win, W, H, 32);
	gc = XCreateGC(xw.dpy, im->pm, 0, NULL);
	XPutImage(xw.dpy, im->pm, gc, xi, 0, 0, 0, 0, W, H);
	XFreeGC(xw.dpy, gc);
	XDestroyImage(xi); /* frees out */
	im->pic = XRenderCreatePicture(xw.dpy, im->pm,
			XRenderFindStandardFormat(xw.dpy, PictStandardARGB32), 0, NULL);
	im->cw = win.cw;
	im->ch = win.ch;
	return 1;
}

static void
imgdrawline(const Glyph *line, int x1, int y, int x2)
{
	Picture dst = None;
	Image *im;
	int x, n, row, col;

	for (x = x1; x < x2; x += n) {
		n = 1;
		if (!ISIMAGE(line[x].u))
			continue;
		row = IMGROW(line[x].u);
		col = IMGCOL(line[x].u);
		/* neighbouring cells of one picture go out in a single request */
		while (x + n < x2 && line[x + n].u == line[x].u + n && line[x + n].fg == line[x].fg)
			n++;
		if (!(im = imgfind(line[x].fg & 0xffffff)) || im == upload
				|| row >= im->rows || col >= im->cols || !imgscale(im))
			continue;
		im->used = ++imgclock;
		if (!dst)
			dst = XftDrawPicture(xw.draw);
		XRenderComposite(xw.dpy, PictOpOver, im->pic, None, dst,
				col * win.cw, row * win.ch, 0, 0,
				borderpx + x * win.cw, borderpx + y * win.ch,
				MIN(n, im->cols - col) * win.cw, win.ch);
	}
}

int
ximagemark(uint32_t u)
{
	/* Number written by a row/column mark, -1 for any other character */
	int lo = 0, hi = LEN(imgmarks) - 1, m;

	while (lo <= hi) {
		m = (lo + hi) / 2;
		if (imgmarks[m] == u)
			return m;
		if (imgmarks[m] < u)
			lo = m + 1;
		else
			hi = m - 1;
	}
	return -1;
}
