/* Windows for the Dock (macbar/Dock.qml), through wlr-foreign-toplevel-management.
 *
 * The Dock sees every window with its app id, title and state, may focus,
 * minimise, restore and close it, and tells where the icon of its app is
 * (set_rectangle): that is where the genie goes. Minimised means "has no tags",
 * so hidden scratchpads count as well.
 *
 * Flow: dockadd() at map, dockupdate() from printstatus(), dockremove() at unmap. */

static struct wlr_foreign_toplevel_manager_v1 *dockmgr;

static void
dockactivate(struct wl_listener *listener, void *data)
{
	Client *c = wl_container_of(listener, c, dock.activate);

	if (locked || !c->mon)
		return;
	if (!c->tags) {
		restore(c);
		missionclose(c);
		return;
	}
	selmon = c->mon;
	if (!VISIBLEON(c, selmon))
		viewmon(selmon, c->tags & -c->tags);
	focusclient(c, NULL, 1);
	arrange(selmon);
	missionclose(c);
}

static void
dockminimize(struct wl_listener *listener, void *data)
{
	Client *c = wl_container_of(listener, c, dock.minimize);
	struct wlr_foreign_toplevel_handle_v1_minimized_event *event = data;

	if (locked)
		return;
	if (event->minimized)
		minimize(c);
	else if (!c->tags)
		restore(c);
}

static void
dockfullscreen(struct wl_listener *listener, void *data)
{
	Client *c = wl_container_of(listener, c, dock.fullscreen);
	struct wlr_foreign_toplevel_handle_v1_fullscreen_event *event = data;

	if (!locked && c->tags && c->isfullscreen != event->fullscreen)
		setfullscreen(c, event->fullscreen);
}

static void
dockclose(struct wl_listener *listener, void *data)
{
	Client *c = wl_container_of(listener, c, dock.close);
	client_send_close(c);
}

static void
dockrectangle(struct wl_listener *listener, void *data)
{
	Client *c = wl_container_of(listener, c, dock.rectangle);
	struct wlr_foreign_toplevel_handle_v1_set_rectangle_event *event = data;
	LayerSurface *l = NULL;

	c->dock.icon = (struct wlr_box){0};
	if (toplevel_from_wlr_surface(event->surface, NULL, &l) == LayerShell && l)
		c->dock.icon = (struct wlr_box){l->x + event->x, l->y + event->y,
			event->width, event->height};
}

static void
dockupdate(void)
{
	/* wlroots only sends what is different */
	Client *c, *top = selmon ? focustop(selmon) : NULL;
	Monitor *m;
	const char *id;

	wl_list_for_each(c, &clients, link) {
		if (!c->dock.handle)
			continue;
		id = client_get_appid(c);
		if (!c->dock.handle->app_id || strcmp(c->dock.handle->app_id, id))
			wlr_foreign_toplevel_handle_v1_set_app_id(c->dock.handle, id);
		wlr_foreign_toplevel_handle_v1_set_activated(c->dock.handle, c == top);
		wlr_foreign_toplevel_handle_v1_set_minimized(c->dock.handle, !c->tags);
		wlr_foreign_toplevel_handle_v1_set_fullscreen(c->dock.handle, c->isfullscreen);
		/* "on this output" means on a tag that is shown: the Dock hides only those */
		wl_list_for_each(m, &mons, link) {
			if (VISIBLEON(c, m))
				wlr_foreign_toplevel_handle_v1_output_enter(c->dock.handle, m->wlr_output);
			else
				wlr_foreign_toplevel_handle_v1_output_leave(c->dock.handle, m->wlr_output);
		}
	}
}

static void
dockadd(Client *c)
{
	if (!(c->dock.handle = wlr_foreign_toplevel_handle_v1_create(dockmgr)))
		return;
	wlr_foreign_toplevel_handle_v1_set_app_id(c->dock.handle, client_get_appid(c));
	wlr_foreign_toplevel_handle_v1_set_title(c->dock.handle, client_get_title(c));
	LISTEN(&c->dock.handle->events.request_activate, &c->dock.activate, dockactivate);
	LISTEN(&c->dock.handle->events.request_minimize, &c->dock.minimize, dockminimize);
	LISTEN(&c->dock.handle->events.request_fullscreen, &c->dock.fullscreen, dockfullscreen);
	LISTEN(&c->dock.handle->events.request_close, &c->dock.close, dockclose);
	LISTEN(&c->dock.handle->events.set_rectangle, &c->dock.rectangle, dockrectangle);
}

static void
dockremove(Client *c)
{
	if (!c->dock.handle)
		return;
	wl_list_remove(&c->dock.activate.link);
	wl_list_remove(&c->dock.minimize.link);
	wl_list_remove(&c->dock.fullscreen.link);
	wl_list_remove(&c->dock.close.link);
	wl_list_remove(&c->dock.rectangle.link);
	wlr_foreign_toplevel_handle_v1_destroy(c->dock.handle);
	memset(&c->dock, 0, sizeof(c->dock));
}
