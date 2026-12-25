/* Every tag has its own layout, master size and master count.
 *
 * The monitor holds the values in use (lt, sellt, mfact, nmaster), as in plain
 * dwl; m->tags keeps those of the other tags. tagsync() swaps them after a
 * change of the shown tags; arrange() calls it, so no way there is forgotten.
 * With several tags on the screen the one that was there first counts, and a
 * full screen space counts as its desktop. Knob in config.h: taglayouts. */

static void
taginit(Monitor *m)
{
	/* all tags start with the values of the monitor rule */
	int i;

	for (i = 0; i < TAGCOUNT; i++) {
		const Layout *lt = taglayouts[i] ? taglayouts[i] : m->lt[0];
		m->tags[i] = (TagState){
			/* the other one is for setlayout without a layout */
			.lt = {lt, &layouts[LENGTH(layouts) > 1 && lt != &layouts[1]]},
			.mfact = m->mfact, .nmaster = m->nmaster,
		};
	}
	m->curtag = 0;
	m->lt[0] = m->tags[0].lt[0];
	m->lt[1] = m->tags[0].lt[1];
}

static void
tagsync(Monitor *m)
{
	uint32_t shown = deskof(m->tagset[m->seltags]);
	TagState *t = &m->tags[m->curtag];

	if (!shown || shown & 1u << m->curtag)
		return;
	*t = (TagState){{m->lt[0], m->lt[1]}, m->sellt, m->mfact, m->nmaster};
	t = &m->tags[m->curtag = __builtin_ctz(shown)];
	m->lt[0] = t->lt[0];
	m->lt[1] = t->lt[1];
	m->sellt = t->sellt;
	m->mfact = t->mfact;
	m->nmaster = t->nmaster;
	strncpy(m->ltsymbol, m->lt[m->sellt]->symbol, LENGTH(m->ltsymbol) - 1);
}

static const Layout *
layoutof(Client *c)
{
	/* The layout c is in, also while its tag is not on the screen */
	Monitor *m = c->mon;
	uint32_t tags = c->tags ? deskof(c->tags) : 0;
	TagState *t;

	if (!tags || VISIBLEON(c, m) || tags & 1u << m->curtag)
		return m->lt[m->sellt];
	t = &m->tags[__builtin_ctz(tags)];
	return t->lt[t->sellt];
}
