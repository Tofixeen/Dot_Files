/* Right-to-left text (Arabic, Hebrew, Persian ...). Included by x.c.
 *
 * The idea comes from the bidi patch of st-flexipatch-bidi: programs and the
 * screen buffer keep the text in reading order, and only the drawing puts it in
 * visual order with FriBidi, with the letters joined. In addition the cursor,
 * the selection and the mouse are translated between the two orders, vowel
 * marks are drawn, and columns and frames stay where the program put them. */

#include <fribidi.h>

#define BIDIINVIS(u)	(BETWEEN(u, 0x200b, 0x200f) || BETWEEN(u, 0x202a, 0x202e) \
			|| BETWEEN(u, 0x2060, 0x206f) || BETWEEN(u, 0xfe00, 0xfe0f) \
			|| (u) == 0x061c || (u) == 0xfeff || BETWEEN(u, 0xe0000, 0xe01ef))
/* those of them that change the order or the joining */
#define BIDICTRL(u)	(BETWEEN(u, 0x200c, 0x200f) || BETWEEN(u, 0x202a, 0x202e) \
			|| BETWEEN(u, 0x2066, 0x2069) || (u) == 0x061c)
#define BIDIFRAME(u)	BETWEEN(u, 0x2500, 0x259f)

/* result of the last bidiline() that returned 1 */
static Glyph *bvis;     /* the row as it is drawn */
static int *bv2l;       /* drawn column -> column in the buffer */
static int *bl2v;       /* and back */

static XftFont *rtlfonts[2]; /* normal, bold */
static int rtltried[2];

static int
bidihasrtl(const Glyph *line, int n)
{
	int i, rtl = 0;

	for (i = 0; i < n; i++) {
		if (ISIMAGE(line[i].u))
			return 0;
		rtl |= ISRTL(line[i].u);
	}
	return rtl;
}

/* Direction of the paragraph starting with this row. It is right-to-left if its
 * first letter is, but not if the row looks like columns, a frame or a prompt. */
static int
bidiisrtl(const Glyph *line, int n)
{
	int i, first = 1, gap = 0, rtl = -1;
	FriBidiCharType t;

	for (i = 0; i < n; i++) {
		if (line[i].mode & ATTR_WDUMMY)
			continue;
		if (line[i].u == ' ' || !line[i].u) {
			gap++;
			continue;
		}
		if (!first && gap > 1)
			return 0;
		if (BIDIFRAME(line[i].u))
			return 0;
		if (first && (BETWEEN(line[i].u, 0x2190, 0x2bff)
				|| BETWEEN(line[i].u, 0xe000, 0xf8ff)
				|| line[i].u == 0x276f
				|| (i + 1 < n && line[i+1].u == ' '
				&& strchr("$%>#", line[i].u < 128 ? line[i].u : 'x'))))
			return 0;
		first = gap = 0;
		if (rtl < 0) {
			t = fribidi_get_bidi_type(line[i].u);
			if (FRIBIDI_IS_STRONG(t))
				rtl = !!FRIBIDI_IS_RTL(t);
		}
	}
	return rtl == 1;
}

/* Put row y of the view into visual order. Returns 0 if nothing changes. */
static int
bidiline(const Glyph *line, int y, int n)
{
	static int cap;
	static FriBidiChar *str;
	static FriBidiCharType *types;
	static FriBidiBracketType *brackets;
	static FriBidiLevel *levels;
	static FriBidiArabicProp *props;
	static FriBidiStrIndex *map;
	static int *cell; /* column of the element, -1 for an invisible control */
	FriBidiParType base;
	const Glyph *start;
	const Rune *m;
	int i, j, k, v, len, size, rtl;

	if (!bidi || !bidihasrtl(line, n))
		return 0;

	if (n > cap) {
		cap = n;
		size = n * (MARKMAX + 1);
		str = xrealloc(str, size * sizeof(*str));
		types = xrealloc(types, size * sizeof(*types));
		brackets = xrealloc(brackets, size * sizeof(*brackets));
		levels = xrealloc(levels, size * sizeof(*levels));
		props = xrealloc(props, size * sizeof(*props));
		map = xrealloc(map, size * sizeof(*map));
		cell = xrealloc(cell, size * sizeof(*cell));
		bvis = xrealloc(bvis, n * sizeof(*bvis));
		bv2l = xrealloc(bv2l, n * sizeof(*bv2l));
		bl2v = xrealloc(bl2v, n * sizeof(*bl2v));
	}

	rtl = 0;
	if (bidi > 1 && !tisaltscreen()) {
		start = tparagraph(y);
		rtl = bidiisrtl(start ? start : line, n);
	}

	for (i = len = 0; i < n; i++) {
		if (line[i].mode & ATTR_WDUMMY)
			continue;
		cell[len] = i;
		str[len++] = line[i].u ? line[i].u : ' ';
		for (m = tmarks(line[i].mark); *m; m++) {
			if (BIDICTRL(*m)) {
				cell[len] = -1;
				str[len++] = *m;
			}
		}
	}

	fribidi_get_bidi_types(str, len, types);
	fribidi_get_bracket_types(str, len, types, brackets);
	for (i = 0; i < len; i++) {
		map[i] = i;
		if (BIDIFRAME(str[i]))
			types[i] = FRIBIDI_TYPE_LTR;
		else if (!rtl && str[i] == ' ' && ((i > 0 && str[i-1] == ' ')
				|| (i + 1 < len && str[i+1] == ' ')))
			types[i] = FRIBIDI_TYPE_SS; /* columns keep their place */
	}

	base = rtl ? FRIBIDI_PAR_RTL : FRIBIDI_PAR_LTR;
	if (!fribidi_get_par_embedding_levels_ex(types, brackets, len, &base, levels))
		return 0;
	fribidi_get_joining_types(str, len, props);
	fribidi_join_arabic(types, len, levels, props);

	/* lam-alef is one shape for two cells: joined to the letter before it, it
	 * goes into the left one and a stroke fills the right one, else it is
	 * drawn in the middle */
	for (i = 0; i + 1 < len; i++) {
		if (str[i] != 0x0644 || cell[i+1] < 0 || !(levels[i] & 1)
				|| !(FRIBIDI_JOIN_SHAPE(props[i]) & 2))
			continue;
		switch (str[i+1]) {
		case 0x0622: k = 0xfef5; break;
		case 0x0623: k = 0xfef7; break;
		case 0x0625: k = 0xfef9; break;
		case 0x0627: k = 0xfefb; break;
		default: continue;
		}
		j = FRIBIDI_JOIN_SHAPE(props[i]) & 1;
		str[i] = j ? 0x0640 : HALFR | k;
		str[++i] = j ? k + 1 : HALFL | k;
	}
	fribidi_shape(FRIBIDI_FLAG_SHAPE_MIRRORING | FRIBIDI_FLAG_SHAPE_ARAB_PRES,
			levels, len, props, str);

	if (!fribidi_reorder_line(FRIBIDI_FLAGS_DEFAULT, types, len, 0, base,
			levels, NULL, map))
		return 0;

	for (i = v = 0; i < len; i++) {
		if ((j = cell[map[i]]) < 0)
			continue;
		bvis[v] = line[j];
		bvis[v].u = str[map[i]];
		bv2l[v] = j;
		bl2v[j] = v++;
		if (j + 1 < n && line[j+1].mode & ATTR_WDUMMY) {
			bvis[v] = line[j+1];
			bv2l[v] = j + 1;
			bl2v[j+1] = v++;
		}
	}
	for (; v < n; v++) { /* a stray dummy cell */
		bvis[v] = line[v];
		bvis[v].u = ' ';
		bvis[v].mode = 0;
		bv2l[v] = v;
	}
	return 1;
}

/* Column in the buffer of a column on the screen, for the mouse. */
static int
bidicol(int x, int y)
{
	int n;
	const Glyph *line = tviewline(y, &n);

	return line && x < n && bidiline(line, y, n) ? bv2l[x] : x;
}

/* The other way for the cursor; g becomes the shape drawn there. */
static int
bidicell(int x, int y, Glyph *g)
{
	int n;
	const Glyph *line = tviewline(y, &n);

	if (!line || x >= n || !bidiline(line, y, n))
		return x;
	x = bl2v[x];
	if (g)
		g->u = bvis[x].u;
	return x;
}

/* The font of config.h, sized so that a letter is exactly one cell wide:
 * otherwise joined letters would leave gaps or run into each other. */
static XftFont *
rtlfontload(int bold)
{
	FcPattern *pattern, *match;
	FcResult result;
	XGlyphInfo ext;
	XftFont *f = NULL;
	FcChar32 beh = 0x0628;
	double size = usedfontsize;
	int i;

	for (i = 0; i < 2; i++) {
		if (!(pattern = FcNameParse((const FcChar8 *)rtlfont)))
			return f;
		FcPatternDel(pattern, FC_SIZE);
		FcPatternDel(pattern, FC_PIXEL_SIZE);
		FcPatternAddDouble(pattern, FC_PIXEL_SIZE, size);
		if (bold)
			FcPatternAddInteger(pattern, FC_WEIGHT, FC_WEIGHT_BOLD);
		FcConfigSubstitute(NULL, pattern, FcMatchPattern);
		XftDefaultSubstitute(xw.dpy, xw.scr, pattern);
		match = FcFontMatch(NULL, pattern, &result);
		FcPatternDestroy(pattern);
		if (!match)
			return f;
		if (f)
			XftFontClose(xw.dpy, f);
		if (!(f = XftFontOpenPattern(xw.dpy, match))) {
			FcPatternDestroy(match);
			return NULL;
		}
		if (!XftCharExists(xw.dpy, f, beh))
			return f;
		XftTextExtents32(xw.dpy, f, &beh, 1, &ext);
		if (ext.xOff <= 0 || ext.xOff == win.cw)
			return f;
		size = size * win.cw / ext.xOff;
	}
	return f;
}

static XftFont *
rtlfontfor(Rune u, int mode)
{
	int bold = !!(mode & ATTR_BOLD);

	if (!rtltried[bold]) {
		rtltried[bold] = 1;
		rtlfonts[bold] = rtlfontload(bold);
	}
	return rtlfonts[bold] && XftCharExists(xw.dpy, rtlfonts[bold], u)
		? rtlfonts[bold] : NULL;
}

static void
rtlfontunload(void)
{
	int i;

	for (i = 0; i < 2; i++) {
		if (rtlfonts[i])
			XftFontClose(xw.dpy, rtlfonts[i]);
		rtlfonts[i] = NULL;
		rtltried[i] = 0;
	}
}

/* Vowel marks and other combining characters, over the letters just drawn. */
static void
drawmarks(const Glyph *cells, int n, int x, int y, Color *fg)
{
	XftGlyphFontSpec spec;
	const Rune *m;
	XGlyphInfo ext;
	Glyph g;
	int i, mid;

	for (i = 0; i < n; i++) {
		if (!cells[i].mark || cells[i].mode & ATTR_WDUMMY)
			continue;
		for (m = tmarks(cells[i].mark); *m; m++) {
			if (BIDIINVIS(*m))
				continue;
			g = cells[i];
			g.u = *m;
			g.mode &= ~ATTR_WIDE;
			if (!xmakeglyphfontspecs(&spec, &g, 1, x + i, y) || !spec.glyph)
				continue;
			/* some fonts place it over the cell on the left */
			XftGlyphExtents(xw.dpy, spec.font, &spec.glyph, 1, &ext);
			mid = ext.width / 2 - ext.x;
			if (!BETWEEN(mid, 0, win.cw))
				spec.x += win.cw / 2 - mid;
			XftDrawGlyphFontSpec(xw.draw, fg, &spec, 1);
		}
	}
}
