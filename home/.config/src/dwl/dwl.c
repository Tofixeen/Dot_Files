/*
 * See LICENSE file for copyright and license details.
 */
#include <getopt.h>
#include <libinput.h>
#include <limits.h>
#include <linux/input-event-codes.h>
#include <math.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <strings.h>
#include <sys/wait.h>
#include <time.h>
#include <fcntl.h>
#include <unistd.h>
#include <wayland-server-core.h>
#include <drm_fourcc.h>
#include <wlr/backend.h>
#include <wlr/interfaces/wlr_buffer.h>
#include <wlr/backend/libinput.h>
#include <wlr/render/allocator.h>
#include <wlr/render/wlr_renderer.h>
#include <wlr/types/wlr_alpha_modifier_v1.h>
#include <wlr/types/wlr_compositor.h>
#include <wlr/types/wlr_cursor.h>
#include <wlr/types/wlr_cursor_shape_v1.h>
#include <wlr/types/wlr_data_control_v1.h>
#include <wlr/types/wlr_data_device.h>
#include <wlr/types/wlr_drm.h>
#include <wlr/types/wlr_export_dmabuf_v1.h>
#include <wlr/types/wlr_ext_data_control_v1.h>
#include <wlr/types/wlr_ext_image_capture_source_v1.h>
#include <wlr/types/wlr_ext_image_copy_capture_v1.h>
#include <wlr/types/wlr_ext_foreign_toplevel_list_v1.h>
#include <wlr/types/wlr_foreign_toplevel_management_v1.h>
#include <wlr/types/wlr_fractional_scale_v1.h>
#include <wlr/types/wlr_gamma_control_v1.h>
#include <wlr/types/wlr_idle_inhibit_v1.h>
#include <wlr/types/wlr_idle_notify_v1.h>
#include <wlr/types/wlr_input_device.h>
#include <wlr/types/wlr_keyboard.h>
#include <wlr/types/wlr_keyboard_group.h>
#include <wlr/interfaces/wlr_keyboard.h>
#include <wlr/types/wlr_layer_shell_v1.h>
#include <wlr/types/wlr_linux_dmabuf_v1.h>
#include <wlr/types/wlr_linux_drm_syncobj_v1.h>
#include <wlr/types/wlr_output.h>
#include <wlr/types/wlr_output_layout.h>
#include <wlr/types/wlr_output_management_v1.h>
#include <wlr/types/wlr_output_power_management_v1.h>
#include <wlr/types/wlr_output_swapchain_manager.h>
#include <wlr/types/wlr_pointer.h>
#include <wlr/types/wlr_pointer_constraints_v1.h>
#include <wlr/types/wlr_pointer_gestures_v1.h>
#include <wlr/types/wlr_presentation_time.h>
#include <wlr/types/wlr_primary_selection.h>
#include <wlr/types/wlr_primary_selection_v1.h>
#include <wlr/types/wlr_relative_pointer_v1.h>
#include <scenefx/render/fx_renderer/fx_renderer.h>
#include <scenefx/types/wlr_scene.h>
#include <wlr/types/wlr_screencopy_v1.h>
#include <wlr/types/wlr_seat.h>
#include <wlr/types/wlr_server_decoration.h>
#include <wlr/types/wlr_session_lock_v1.h>
#include <wlr/types/wlr_single_pixel_buffer_v1.h>
#include <wlr/types/wlr_subcompositor.h>
#include <wlr/types/wlr_tablet_pad.h>
#include <wlr/types/wlr_tablet_tool.h>
#include <wlr/types/wlr_tablet_v2.h>
#include <wlr/types/wlr_viewporter.h>
#include <wlr/types/wlr_virtual_keyboard_v1.h>
#include <wlr/types/wlr_virtual_pointer_v1.h>
#include <wlr/types/wlr_xcursor_manager.h>
#include <wlr/types/wlr_xdg_activation_v1.h>
#include <wlr/types/wlr_xdg_decoration_v1.h>
#include <wlr/types/wlr_xdg_foreign_registry.h>
#include <wlr/types/wlr_xdg_foreign_v1.h>
#include <wlr/types/wlr_xdg_foreign_v2.h>
#include <wlr/types/wlr_xdg_output_v1.h>
#include <wlr/types/wlr_xdg_shell.h>
#include <wlr/util/log.h>
#include <wlr/util/region.h>
#include <xkbcommon/xkbcommon.h>
#ifdef XWAYLAND
#include <wlr/xwayland.h>
#include <xcb/xcb.h>
#include <xcb/xcb_icccm.h>
#endif

#include "xdg-shell-protocol.h"
#include "dwl-ipc-unstable-v2-protocol.h"
#include "util.h"

/* macros */
#define CLEANMASK(mask)         (mask & ~WLR_MODIFIER_CAPS)
#define VISIBLEON(C, M)         ((M) && (C)->mon == (M) && ((C)->tags & (M)->tagset[(M)->seltags]))
#define TAGMASK                 ((1u << TAGCOUNT) - 1)
#define SPACEMASK               (0x7fffffffu & ~TAGMASK) /* full screen windows, see space.h */
#define LISTEN(E, L, H)         wl_signal_add((E), ((L)->notify = (H), (L)))

/* enums */
enum { CurNormal, CurPressed, CurMove, CurResize }; /* cursor */
enum { XDGShell, LayerShell, X11 }; /* client types */
enum { LyrBg, LyrBottom, LyrShadow, LyrTile, LyrFloat, LyrGenie, LyrTop, LyrFS, LyrUnmanaged, LyrOverlay,
	LyrIMPopup, LyrBlock, NUM_LAYERS }; /* scene layers */
enum { AxisUp, AxisRight, AxisDown, AxisLeft };

typedef union {
	int i;
	uint32_t ui;
	float f;
	const void *v;
} Arg;

typedef struct {
	unsigned int mod;
	unsigned int dir;
	void (*func)(const Arg *);
	const Arg arg;
} Axis;

typedef struct {
	unsigned int mod;
	unsigned int button;
	void (*func)(const Arg *);
	const Arg arg;
} Button;

typedef struct Monitor Monitor;
typedef struct Genie Genie;
typedef struct {
	/* Must keep this field first */
	unsigned int type; /* XDGShell or X11* */

	Monitor *mon;
	struct wlr_scene_tree *scene;
	struct wlr_scene_rect *border; /* rounded frame, hollow inside */
	struct wlr_scene_buffer *title, *buttons, *name; /* see title.h */
	struct wlr_buffer *titlepic[3]; /* what these show */
	struct wlr_scene_shadow *shadow; /* of tiled windows: in LyrShadow */
	struct wlr_scene_blur *blur; /* translucent windows only */
	uintptr_t behind; /* the pictures behind a live blur, see behindmoves() */
	double behindsince, behindlast; /* ms, first and last of a row of changes */
	int behindbusy;
	const float *bcolor;
	struct {
		int active, out, fade;
		int tox; /* leaves towards geom.x + tox */
		struct wlr_box cur; /* what is shown now */
		struct wlr_box geom; /* geom the scene was last placed for */
		struct wlr_scene_tree *snap; /* scaled picture of the contents */
		struct wlr_scene_tree *old; /* contents before the resize, fades out */
		struct wlr_box oldsize; /* size of the contents in old */
		struct wlr_box oldinner; /* and how far the subsurfaces in it reach */
		struct wlr_box oldpart[64]; /* its buffers, unscaled; Floorp can have dozens of tiles */
		size_t nold;
		int oldbw, bw; /* border width in old, and in the last frame */
		int oldtop, top; /* the same with the title bar: where the contents begin */
		double oldstart; /* ms, when the resize began */
		double newstart; /* ms, when the contents of the new size came, or 0 */
		double start, fadestart; /* ms */
		Genie *genie; /* shown instead of the window, see genie.h */
		double freq, damp; /* spring: rad/ms and damping ratio */
		double d[4], v[4]; /* x y w h: distance to go at start, speed (px/ms) */
	} anim;
	struct wlr_scene_tree *scene_surface;
	struct wlr_scene_tree *popups; /* menus, relative to the contents */
	unsigned int minimized; /* its tags, while minimised */
	unsigned int minseq; /* restore the last minimised first */
	/* full screen, see space.h */
	uint32_t space, spaceseq; /* its own tag, 0 = none; order of the spaces */
	uint32_t home, desk, before; /* tags for afterwards, desktop it came from, view before that */
	int stay; /* does not slide with the others */
	struct wlr_scene_rect *back; /* black, behind the contents */
	struct wl_list link;
	struct wl_list flink;
	struct wlr_box geom; /* layout-relative, includes border */
	struct wlr_box prev; /* layout-relative, includes border */
	struct wlr_box bounds; /* only width and height are used */
	union {
		struct wlr_xdg_surface *xdg;
		struct wlr_xwayland_surface *xwayland;
	} surface;
	struct wlr_xdg_toplevel_decoration_v1 *decoration;
	struct wlr_ext_foreign_toplevel_handle_v1 *foreign_toplevel_handle;
	struct { /* see dock.h */
		struct wlr_foreign_toplevel_handle_v1 *handle;
		struct wlr_box icon; /* of its app in the Dock, empty = none */
		struct wl_listener activate, minimize, fullscreen, close, rectangle;
	} dock;
	struct wlr_scene *image_capture_scene;
	struct wlr_ext_image_capture_source_v1 *image_capture_source;
	struct wlr_scene_tree *image_capture_tree;
	struct wl_listener commit;
	struct wl_listener map;
	struct wl_listener maximize;
	struct wl_listener minimize;
	struct wl_listener move;
	struct wl_listener unmap;
	struct wl_listener destroy;
	struct wl_listener set_title;
	struct wl_listener fullscreen;
	struct wl_listener set_decoration_mode;
	struct wl_listener destroy_decoration;
#ifdef XWAYLAND
	struct wl_listener activate;
	struct wl_listener associate;
	struct wl_listener dissociate;
	struct wl_listener configure;
	struct wl_listener set_geometry;
	struct wl_listener set_hints;
#endif
	unsigned int bw;
	int th; /* height of the title bar */
	int ownbar; /* draws the three buttons in its own toolbar, see title.h */
	uint32_t tags;
	int isfloating, isurgent, isfullscreen, iscentered;
	char scratchkey;
	float cfact;
} Client;

typedef struct {
	struct wl_list link;
	struct wl_resource *resource;
	Monitor *mon;
} DwlIpcOutput;

typedef struct {
	uint32_t mod;
	xkb_keysym_t keysym;
	void (*func)(const Arg *);
	const Arg arg;
} Key;

typedef struct {
	struct wlr_keyboard_group *wlr_group;
	struct wlr_keyboard *virtual_keyboard;

	xkb_keysym_t keysyms[2];
	uint32_t mods;
	struct wl_event_source *key_repeat_source;

	struct wl_listener modifiers;
	struct wl_listener key;
	struct wl_listener destroy;
} KeyboardGroup;

typedef struct {
	/* Must keep this field first */
	unsigned int type; /* LayerShell */

	Monitor *mon;
	struct wlr_scene_tree *scene;
	struct wlr_scene_tree *popups;
	struct wlr_scene_layer_surface_v1 *scene_layer;
	struct wl_list link;
	int mapped;
	struct wlr_layer_surface_v1 *layer_surface;
	struct wlr_scene_blur *blur; /* NULL unless listed in glasslayers */
	struct wlr_scene_shadow *shadow; /* notifications only */
	int fading, x, y; /* fade-in state and resting position */
	int wallpaper; /* crossfades over the previous one, in place */
	int fade; /* fades like the glass ones, but without glass */
	double start;

	struct wl_listener destroy;
	struct wl_listener unmap;
	struct wl_listener surface_commit;
} LayerSurface;

typedef struct {
	const char *symbol;
	void (*arrange)(Monitor *);
} Layout;

/* Last picture of a closed window or menu while it fades out */
typedef struct {
	struct wl_list link;
	Monitor *mon;
	struct wlr_scene_tree *tree;
	struct wlr_scene_blur *blur;
	struct wlr_scene_buffer *mask;
	double start;
	struct wlr_box box, blurbox; /* unscaled */
	struct { struct wlr_scene_buffer *b; struct wlr_box box; } part[64]; /* Floorp draws its page in many tiles */
	int n;
	/* border and shadow of a closed window, so they fade with it */
	struct wlr_scene_rect *border;
	struct wlr_scene_shadow *shadow;
	struct wlr_box frame; /* outer box of the border, unscaled */
	int bw, radius;
	float bcolor[4];
	int still; /* fades without shrinking */
} Ghost;

/* Used to draw the contents of a window at another size */
typedef struct {
	struct wlr_scene_tree *tree;
	struct wl_list *next; /* child of tree to use for the next buffer */
	double sx, sy;
	int bw, top;
	float alpha;
} Snap;

typedef struct { /* what a tag remembers, see pertag.h */
	const Layout *lt[2];
	unsigned int sellt;
	float mfact;
	int nmaster;
} TagState;

struct Monitor {
	struct wl_list link;
	struct wl_list dwl_ipc_outputs;
	struct wlr_output *wlr_output;
	struct wlr_scene_output *scene_output;
	struct wlr_scene_optimized_blur *wallblur; /* cached blurred wallpaper */
	struct wl_listener frame;
	struct wl_listener destroy;
	struct wl_listener request_state;
	struct wl_listener commit_lock_surface;
	struct wl_listener destroy_lock_surface;
	struct wlr_session_lock_surface_v1 *lock_surface;
	struct wlr_box m; /* monitor area, layout-relative */
	struct wlr_box w; /* window area, layout-relative */
	struct wl_list layers[4]; /* LayerSurface.link */
	const Layout *lt[2];
	unsigned int seltags;
	unsigned int sellt;
	uint32_t tagset[2];
	float mfact;
	double blurred; /* ms, last time the wallpaper was blurred during a fade */
	double animtime; /* ms, clock of the last animation frame */
	double bar, barfrom, barstart; /* menu bar: 1 = there, 0 = away, see space.h */
	int barto, dockup;
	struct wl_event_source *docktimer;
	struct wl_event_source *latetimer; /* shows a frame after skipped ones */
	struct wl_event_source *blurtimer; /* live blur again after a video */
	struct wl_event_source *donetimer; /* paces clients while no frame is shown */
	double donenext, committed; /* ms: next frame callback, last commit */
	struct wlr_output_cursor *cur; /* the pointer as last shown */
	struct wlr_buffer *curbuf;
	double curx, cury;
	int gamma_lut_changed;
	int nmaster;
	TagState tags[31]; /* TAGCOUNT of them are used */
	int curtag; /* whose values lt, sellt, mfact and nmaster are */
	char ltsymbol[16];
	int asleep;
};

typedef struct {
	const char *name;
	float mfact;
	int nmaster;
	float scale;
	const Layout *lt;
	enum wl_output_transform rr;
	int x, y;
} MonitorRule;

typedef struct {
	struct wl_list link;
	struct wlr_input_device *device; /* graphics tablet, see penplace() */
	struct wl_listener destroy;
} Pen;

typedef struct {
	struct wlr_pointer_constraint_v1 *constraint;
	struct wl_listener destroy;
} PointerConstraint;

typedef struct {
	struct wl_listener commit;
	struct wl_listener destroy;
} Popup;

typedef struct {
	const char *id;
	const char *title;
	uint32_t tags;
	int isfloating;
	int monitor;
	char scratchkey;
} Rule;

typedef struct {
	struct wlr_scene_tree *scene;

	struct wlr_session_lock_v1 *lock;
	struct wl_listener new_surface;
	struct wl_listener unlock;
	struct wl_listener destroy;
} SessionLock;

/* function declarations */
static void animopen(Client *c);
static void animstart(Client *c, struct wlr_box from, int tox);
static void dropold(Client *c);
static int hasinner(Client *c);
static void keepold(Client *c);
static void placeshadow(Client *c);
static void animframe(Client *c, struct wlr_box b);
static double ease(double start, double now, int ms);
static double settle(double t);
static double stepnow; /* ms, clock of the frame being built */
static struct wlr_box scalebox(struct wlr_box b, double f);
static int animstep(Client *c, double now);
static void applybounds(Client *c, struct wlr_box *bbox);
static void applyrules(Client *c);
static void arrange(Monitor *m);
static void arrangelayer(Monitor *m, struct wl_list *list,
		struct wlr_box *usable_area, int exclusive);
static void arrangelayers(Monitor *m);
static void axisnotify(struct wl_listener *listener, void *data);
static void beginmove(Client *c);
static void buttonpress(struct wl_listener *listener, void *data);
static void capturerequest(struct wl_listener *listener, void *data);
static void chvt(const Arg *arg);
static void checkidleinhibitor(struct wlr_surface *exclude);
static void cleanup(void);
static void cleanupmon(struct wl_listener *listener, void *data);
static void cleanuplisteners(void);
static void closemon(Monitor *m);
static void commitlayersurfacenotify(struct wl_listener *listener, void *data);
static void commitlocksurface(struct wl_listener *listener, void *data);
static void commitnotify(struct wl_listener *listener, void *data);
static void commitpopup(struct wl_listener *listener, void *data);
static void createdecoration(struct wl_listener *listener, void *data);
static void createidleinhibitor(struct wl_listener *listener, void *data);
static void createkeyboard(struct wlr_keyboard *keyboard);
static KeyboardGroup *createkeyboardgroup(void);
static void createlayersurface(struct wl_listener *listener, void *data);
static void createlocksurface(struct wl_listener *listener, void *data);
static void createmon(struct wl_listener *listener, void *data);
static void createnotify(struct wl_listener *listener, void *data);
static void createpointer(struct wlr_pointer *pointer);
static void createpointerconstraint(struct wl_listener *listener, void *data);
static void createpopup(struct wl_listener *listener, void *data);
static void createtablet(struct wlr_tablet *tablet);
static void penadd(struct wlr_input_device *device);
static void penplace(void);
static void pengone(struct wl_listener *listener, void *data);
static void createtabletpad(struct wlr_tablet_pad *pad);
static void cursorconstrain(struct wlr_pointer_constraint_v1 *constraint);
static void cursorframe(struct wl_listener *listener, void *data);
static void cursorwarptohint(void);
static void destroybackend(struct wl_listener *listener, void *data);
static void destroydecoration(struct wl_listener *listener, void *data);
static void destroydrag(struct wl_listener *listener, void *data);
static void destroyidleinhibitor(struct wl_listener *listener, void *data);
static void destroylayersurfacenotify(struct wl_listener *listener, void *data);
static void destroylock(SessionLock *lock, int unlocked);
static void destroylocksurface(struct wl_listener *listener, void *data);
static void destroynotify(struct wl_listener *listener, void *data);
static void destroypointerconstraint(struct wl_listener *listener, void *data);
static void destroypopup(struct wl_listener *listener, void *data);
static void destroysessionlock(struct wl_listener *listener, void *data);
static void destroykeyboardgroup(struct wl_listener *listener, void *data);
static Monitor *dirtomon(enum wlr_direction dir);
static void dwl_ipc_manager_bind(struct wl_client *client, void *data, uint32_t version, uint32_t id);
static void dwl_ipc_manager_destroy(struct wl_resource *resource);
static void dwl_ipc_manager_get_output(struct wl_client *client, struct wl_resource *resource, uint32_t id, struct wl_resource *output);
static void dwl_ipc_manager_release(struct wl_client *client, struct wl_resource *resource);
static void dwl_ipc_output_destroy(struct wl_resource *resource);
static void dwl_ipc_output_printstatus(Monitor *monitor);
static void dwl_ipc_output_printstatus_to(DwlIpcOutput *ipc_output);
static void dwl_ipc_output_set_client_tags(struct wl_client *client, struct wl_resource *resource, uint32_t and_tags, uint32_t xor_tags);
static void dwl_ipc_output_set_layout(struct wl_client *client, struct wl_resource *resource, uint32_t index);
static void dwl_ipc_output_set_tags(struct wl_client *client, struct wl_resource *resource, uint32_t tagmask, uint32_t toggle_tagset);
static void dwl_ipc_output_release(struct wl_client *client, struct wl_resource *resource);
static struct wlr_scene_blur *createblur(struct wlr_scene_tree *parent);
static void focusclient(Client *c, LayerSurface *l, int lift);
static void focusmon(const Arg *arg);
static void focusstack(const Arg *arg);
static Client *focustop(Monitor *m);
static void forgetoffmons(void);
static void fullscreennotify(struct wl_listener *listener, void *data);
static void ghostframe(Client *c, Ghost *g);
static int behindmoves(Client *c);
static int blurtimer(void *data);
static void placeblur(Client *c);
static Ghost *ghostcreate(Monitor *m, struct wlr_scene_tree *from, struct wlr_scene_blur *blur, int masked);
static void ghostdestroy(Ghost *g);
static void dockplace(Client *c);
static void minimize(Client *c);
static void minimizeclient(const Arg *arg);
static void restore(Client *c);
static void restoreclient(const Arg *arg);
static int ghoststep(Ghost *g, double now);
static void gpureset(struct wl_listener *listener, void *data);
static void handlesig(int signo);
static void incnmaster(const Arg *arg);
static void inputdevice(struct wl_listener *listener, void *data);
static const Key *keybinding(uint32_t mods, xkb_keysym_t sym);
static void keypress(struct wl_listener *listener, void *data);
static void keypressmod(struct wl_listener *listener, void *data);
static int keyrepeat(void *data);
static void killclient(const Arg *arg);
static int layerof(Client *c);
static int layerstep(LayerSurface *l, double now);
static void loadtheme(void);
static void locksession(struct wl_listener *listener, void *data);
static void mapnotify(struct wl_listener *listener, void *data);
static void maximizenotify(struct wl_listener *listener, void *data);
static void minimizenotify(struct wl_listener *listener, void *data);
static void monocle(Monitor *m);
static void spiral(Monitor *m);
static void dwindle(Monitor *m);
static void motionabsolute(struct wl_listener *listener, void *data);
static char **monoff(struct wlr_output *wlr_output);
static void monenter(void);
static void motionnotify(uint32_t time, struct wlr_input_device *device, double sx,
		double sy, double sx_unaccel, double sy_unaccel);
static void motionrelative(struct wl_listener *listener, void *data);
static void moveresize(const Arg *arg);
static void outputmgrapply(struct wl_listener *listener, void *data);
static void outputmgrapplyortest(struct wlr_output_configuration_v1 *config, int test);
static void outputmgrtest(struct wl_listener *listener, void *data);
static void pointerfocus(Client *c, LayerSurface* l, struct wlr_surface *surface,
		double sx, double sy, uint32_t time);
static void printstatus(void);
static void powermgrsetmode(struct wl_listener *listener, void *data);
static void quit(const Arg *arg);
static void framedone(Monitor *m);
static int framedonetimer(void *data);
static int powerfps(double ms);
static int lateframe(void *data);
static int nothingnew(Monitor *m, double ms);
static void refocuspointer(void *data);
static void rendermon(struct wl_listener *listener, void *data);
static void requestdecorationmode(struct wl_listener *listener, void *data);
static void requeststartdrag(struct wl_listener *listener, void *data);
static void requestmonstate(struct wl_listener *listener, void *data);
static void requestmove(struct wl_listener *listener, void *data);
static void resize(Client *c, struct wlr_box geo, int interact);
static void roundbuffer(struct wlr_scene_buffer *buffer, int sx, int sy, void *data);
static int retag(Client *c, uint32_t tags);
static void run(char *startup_cmd);
static void setcursor(struct wl_listener *listener, void *data);
static void setcursorshape(struct wl_listener *listener, void *data);
static void sessionactive(struct wl_listener *listener, void *data);
static void setalpha(Client *c, float alpha);
static void setfloating(Client *c, int floating);
static void setfullscreen(Client *c, int fullscreen);
static void cyclelayout(const Arg *arg);
static void setlayout(const Arg *arg);
static void setmfact(const Arg *arg);
static void setmon(Client *c, Monitor *m, uint32_t newtags);
static void setmonoff(struct wlr_output *wlr_output, int off);
static void setpsel(struct wl_listener *listener, void *data);
static void setsel(struct wl_listener *listener, void *data);
static void setup(void);
static void spawn(const Arg *arg);
static void startdrag(struct wl_listener *listener, void *data);
static void tag(const Arg *arg);
static void tagmon(const Arg *arg);
static void tablettoolaxis(struct wl_listener *listener, void *data);
static void tablettoolbutton(struct wl_listener *listener, void *data);
static void tablettoolproximity(struct wl_listener *listener, void *data);
static void tablettooltip(struct wl_listener *listener, void *data);
static void slideview(Monitor *m, uint32_t old, int right);
static int themestep(double now);
static int themesig(int signo, void *data);
static void tile(Monitor *m);
static double spring(Client *c, int i, double t, double *v);
static double timems(void);
/* only referenced if bound in config.h */
__attribute__((unused)) static void togglebar(const Arg *arg);
static void pushdown(const Arg *arg);
static void pushup(const Arg *arg);
static void setcfact(const Arg *arg);
static void spawnscratch(const Arg *arg);
static void togglemission(const Arg *arg);
static void togglepanelcolor(const Arg *arg);
static void togglescratch(const Arg *arg);
static void togglefloating(const Arg *arg);
static void togglefullscreen(const Arg *arg);
static void toggletag(const Arg *arg);
static void toggleview(const Arg *arg);
static void unlocksession(struct wl_listener *listener, void *data);
static void unmaplayersurfacenotify(struct wl_listener *listener, void *data);
static void unmapnotify(struct wl_listener *listener, void *data);
static void updatemons(struct wl_listener *listener, void *data);
static void updatetitle(struct wl_listener *listener, void *data);
static void urgent(struct wl_listener *listener, void *data);
static void view(const Arg *arg);
static void viewmon(Monitor *m, uint32_t tags);
static void virtualkeyboard(struct wl_listener *listener, void *data);
static void virtualpointer(struct wl_listener *listener, void *data);
static Monitor *xytomon(double x, double y);
static void xytonode(double x, double y, struct wlr_surface **psurface,
		Client **pc, LayerSurface **pl, double *nx, double *ny);
static void zoom(const Arg *arg);
static void nextkblayout(const Arg *arg);
static int kblayoutsig(int signo, void *data);
static void unblocksigs(void);

/* variables */
static pid_t child_pid = -1;
static int locked;
static Client *focused_client;
static struct wl_display *dpy;
static struct wl_event_loop *event_loop;
static struct wlr_backend *backend;
static struct wlr_scene *scene;
static struct wlr_scene_tree *layers[NUM_LAYERS];
static struct wlr_scene_tree *drag_icon;
/* Map from ZWLR_LAYER_SHELL_* constants to Lyr* enum */
static const int layermap[] = { LyrBg, LyrBottom, LyrTop, LyrOverlay };
static struct wlr_renderer *drw;
static struct wlr_allocator *alloc;
static struct wlr_compositor *compositor;
static struct wlr_session *session;

static struct wlr_xdg_shell *xdg_shell;
static struct wlr_xdg_activation_v1 *activation;
static struct wlr_xdg_decoration_manager_v1 *xdg_decoration_mgr;
static struct wl_list clients; /* tiling order */
static struct wl_list fstack;  /* focus order */
static struct wlr_idle_notifier_v1 *idle_notifier;
static struct wlr_idle_inhibit_manager_v1 *idle_inhibit_mgr;
static struct wlr_layer_shell_v1 *layer_shell;
static struct wlr_output_manager_v1 *output_mgr;
static struct wlr_virtual_keyboard_manager_v1 *virtual_keyboard_mgr;
static struct wlr_virtual_pointer_manager_v1 *virtual_pointer_mgr;
static struct wl_list pens;
static struct wlr_cursor_shape_manager_v1 *cursor_shape_mgr;
static struct wlr_output_power_manager_v1 *power_mgr;
static struct wlr_ext_foreign_toplevel_list_v1 *foreign_toplevel_list;
static struct wlr_ext_foreign_toplevel_image_capture_source_manager_v1 *ext_foreign_toplevel_image_capture_source_manager_v1;

static struct wlr_pointer_constraints_v1 *pointer_constraints;
static struct wlr_relative_pointer_manager_v1 *relative_pointer_mgr;
static struct wlr_pointer_constraint_v1 *active_constraint;

static struct wlr_cursor *cursor;
static struct wlr_xcursor_manager *cursor_mgr;

static struct wlr_scene_rect *root_bg;
static struct wl_list ghosts;
static struct wlr_session_lock_manager_v1 *session_lock_mgr;
static struct wlr_scene_rect *locked_bg;
static struct wlr_session_lock_v1 *cur_lock;

static struct wlr_seat *seat;
static KeyboardGroup *kb_group;
static unsigned int cursor_mode;
static Client *grabc;
static int grabcx, grabcy; /* client-relative */

static struct wlr_output_layout *output_layout;
static struct wlr_box sgeom;
static struct wl_list mons;
static Monitor *selmon;
static int consumed[KEY_MAX + 1];

static struct wl_array offmons; /* char *, names of outputs turned off by clients */

/* global event handlers */
static struct wl_listener backend_destroy = {.notify = destroybackend};
static struct wl_listener cursor_axis = {.notify = axisnotify};
static struct wl_listener cursor_button = {.notify = buttonpress};
static struct wl_listener cursor_frame = {.notify = cursorframe};
static struct wl_listener cursor_motion = {.notify = motionrelative};
static struct wl_listener cursor_motion_absolute = {.notify = motionabsolute};
static struct wl_listener cursor_tablet_tool_axis = {.notify = tablettoolaxis};
static struct wl_listener cursor_tablet_tool_button = {.notify = tablettoolbutton};
static struct wl_listener cursor_tablet_tool_proximity = {.notify = tablettoolproximity};
static struct wl_listener cursor_tablet_tool_tip = {.notify = tablettooltip};
static struct wl_listener gpu_reset = {.notify = gpureset};
static struct wl_listener layout_change = {.notify = updatemons};
static struct wl_listener new_idle_inhibitor = {.notify = createidleinhibitor};
static struct wl_listener new_input_device = {.notify = inputdevice};
static struct wl_listener new_virtual_keyboard = {.notify = virtualkeyboard};
static struct wl_listener new_virtual_pointer = {.notify = virtualpointer};
static struct wl_listener new_pointer_constraint = {.notify = createpointerconstraint};
static struct wl_listener new_output = {.notify = createmon};
static struct wl_listener new_xdg_toplevel = {.notify = createnotify};
static struct wl_listener new_xdg_popup = {.notify = createpopup};
static struct wl_listener new_xdg_decoration = {.notify = createdecoration};
static struct wl_listener new_layer_surface = {.notify = createlayersurface};
static struct wl_listener output_mgr_apply = {.notify = outputmgrapply};
static struct wl_listener output_mgr_test = {.notify = outputmgrtest};
static struct wl_listener output_power_mgr_set_mode = {.notify = powermgrsetmode};
static struct wl_listener request_activate = {.notify = urgent};
static struct wl_listener request_cursor = {.notify = setcursor};
static struct wl_listener request_set_psel = {.notify = setpsel};
static struct wl_listener request_set_sel = {.notify = setsel};
static struct wl_listener request_set_cursor_shape = {.notify = setcursorshape};
static struct wl_listener request_start_drag = {.notify = requeststartdrag};
static struct wl_listener start_drag = {.notify = startdrag};
static struct wl_listener drag_destroy = {.notify = destroydrag};
static struct wl_listener new_session_lock = {.notify = locksession};
static struct wl_listener session_active = {.notify = sessionactive};
static struct wl_listener new_foreign_toplevel_capture_request = {.notify = capturerequest};

static struct zdwl_ipc_manager_v2_interface dwl_manager_implementation = {.release = dwl_ipc_manager_release, .get_output = dwl_ipc_manager_get_output};
static struct zdwl_ipc_output_v2_interface dwl_output_implementation = {.release = dwl_ipc_output_release, .set_tags = dwl_ipc_output_set_tags, .set_layout = dwl_ipc_output_set_layout, .set_client_tags = dwl_ipc_output_set_client_tags};

#ifdef XWAYLAND
static void activatex11(struct wl_listener *listener, void *data);
static void associatex11(struct wl_listener *listener, void *data);
static void configurex11(struct wl_listener *listener, void *data);
static void createnotifyx11(struct wl_listener *listener, void *data);
static void dissociatex11(struct wl_listener *listener, void *data);
static void setgeometryx11(struct wl_listener *listener, void *data);
static void sethints(struct wl_listener *listener, void *data);
static void xwaylandready(struct wl_listener *listener, void *data);
static struct wl_listener new_xwayland_surface = {.notify = createnotifyx11};
static struct wl_listener xwayland_ready = {.notify = xwaylandready};
static struct wlr_xwayland *xwayland;
#endif

/* configuration, allows nested code to access above variables */
#include "config.h"

/* attempt to encapsulate suck into one file */
/* colours replaced at runtime, blended by themestep() */
static float *const themecolor[] = {focuscolor, bordercolor, rootcolor, glowcolor};
static float themefrom[4][4], themeto[4][4];
static double themestart;
static int themefading;

static void titlepaint(Client *c);
static struct wlr_buffer *picof(struct wlr_scene_buffer *b);

#include "client.h"

#include "ime.h"
#define PI 3.14159265358979323846
#include "panelcolor.h"

/* function implementations */
static void
notinstalled(const char *cmd)
{
	/* In the forked child, after execvp failed: say so on screen */
	char msg[256];
	snprintf(msg, sizeof(msg), "%s is not installed", cmd);
	execlp("notify-send", "notify-send", "-t", "4000", msg, (char *)NULL);
}

static void
bufferalpha(struct wlr_scene_buffer *buffer, int sx, int sy, void *data)
{
	wlr_scene_buffer_set_opacity(buffer, *(float *)data);
}

static void
firstbuffer(struct wlr_scene_buffer *buffer, int sx, int sy, void *data)
{
	struct wlr_scene_buffer **first = data;
	if (!*first)
		*first = buffer;
}

struct wlr_scene_blur *
createblur(struct wlr_scene_tree *parent)
{
	/* Shows the cached blurred wallpaper instead of blurring live content,
	 * so it costs about as much as drawing one textured rectangle.
	 * placeblur() makes it live for windows that lie over others. */
	struct wlr_scene_blur *blur = wlr_scene_blur_create(parent, 0, 0);
	wlr_scene_blur_set_should_only_blur_bottom_layer(blur, 1);
	wlr_scene_node_lower_to_bottom(&blur->node);
	return blur;
}

static bool
noinput(struct wlr_scene_buffer *buffer, double *sx, double *sy)
{
	return false;
}

static void
ghostbuffer(struct wlr_scene_buffer *buffer, int sx, int sy, void *data)
{
	Ghost *g = data;
	struct wlr_scene_buffer *b;
	struct wlr_buffer *pic = picof(buffer);

	if (!pic || !(b = wlr_scene_buffer_create(g->tree, NULL)))
		return;
	wlr_scene_buffer_set_dest_size(b, buffer->dst_width, buffer->dst_height);
	wlr_scene_buffer_set_source_box(b, &buffer->src_box);
	wlr_scene_buffer_set_transform(b, buffer->transform);
	wlr_scene_buffer_set_corner_radii(b, buffer->corners);
	wlr_scene_buffer_set_buffer(b, pic);
	b->point_accepts_input = noinput;
	wlr_scene_node_set_position(&b->node, sx, sy);
	if (g->n < (int)LENGTH(g->part)) {
		g->part[g->n].b = b;
		g->part[g->n++].box = (struct wlr_box){sx, sy, buffer->dst_width, buffer->dst_height};
	}
	if (!g->mask) {
		g->mask = b;
		g->box = (struct wlr_box){sx, sy, buffer->dst_width, buffer->dst_height};
	}
}

Ghost *
ghostcreate(Monitor *m, struct wlr_scene_tree *from, struct wlr_scene_blur *blur, int masked)
{
	Ghost *g;
	int x, y;

	if (!animms || locked || !m || !m->wlr_output->enabled || !from->node.enabled)
		return NULL;
	g = ecalloc(1, sizeof(*g));
	g->mon = m;
	g->start = timems();
	g->tree = wlr_scene_tree_create(from->node.parent);
	wlr_scene_node_place_above(&g->tree->node, &from->node);
	wlr_scene_node_for_each_buffer(&from->node, ghostbuffer, g);
	if (blur && wlr_scene_node_coords(&blur->node, &x, &y)) {
		g->blur = createblur(g->tree);
		wlr_scene_blur_set_should_only_blur_bottom_layer(g->blur, blur->should_only_blur_bottom_layer);
		wlr_scene_blur_set_size(g->blur, blur->width, blur->height);
		wlr_scene_blur_set_corner_radii(g->blur, blur->corners);
		wlr_scene_node_set_position(&g->blur->node, x, y);
		g->blurbox = (struct wlr_box){x, y, blur->width, blur->height};
		if (!masked)
			g->box = g->blurbox;
		if (masked && g->mask)
			wlr_scene_blur_set_transparency_mask_source(g->blur, g->mask);
	}
	wl_list_insert(&ghosts, &g->link);
	wlr_output_schedule_frame(m->wlr_output);
	return g;
}

void
ghostframe(Client *c, Ghost *g)
{
	/* Hand the border and shadow of closing window c to its ghost */
	int gx, gy, x, y;

	if (!g || !c->border || c->isfullscreen
			|| !wlr_scene_node_coords(&g->tree->node, &gx, &gy)
			|| !wlr_scene_node_coords(&c->scene->node, &x, &y))
		return;
	g->bw = c->anim.bw ? c->anim.bw : (int)c->bw;
	g->radius = cornerradius;
	g->frame = (struct wlr_box){x - gx, y - gy, c->border->width, c->border->height};
	memcpy(g->bcolor, c->border->color, sizeof(g->bcolor));
	g->border = c->border;
	wlr_scene_node_reparent(&g->border->node, g->tree);
	wlr_scene_node_lower_to_bottom(&g->border->node);
	c->border = NULL;
	if (shadowblur && c->shadow && c->shadow->node.enabled) {
		g->shadow = c->shadow;
		wlr_scene_node_reparent(&g->shadow->node, g->tree);
		wlr_scene_node_lower_to_bottom(&g->shadow->node);
		c->shadow = NULL;
	}
	/* the box the ghost shrinks around is the whole window */
	g->box = g->frame;
	ghoststep(g, g->start); /* place them before the next frame */
}

void
ghostdestroy(Ghost *g)
{
	wl_list_remove(&g->link);
	wlr_scene_node_destroy(&g->tree->node);
	free(g);
}

int
ghoststep(Ghost *g, double now)
{
	/* Shrink towards the centre while fading out */
	double k = settle(MIN(1.0, MAX(0.0, (now - g->start) / (g->still ? lockms : closems))));
	double f = g->still ? 1.0 : closescale + (1.0 - closescale) * k;
	double cx = g->box.x + g->box.width / 2.0, cy = g->box.y + g->box.height / 2.0;
	float alpha = (float)k;
	struct wlr_box b;
	int i;

	if (k <= 0.0) {
		ghostdestroy(g);
		return 1;
	}
	wlr_scene_node_for_each_buffer(&g->tree->node, bufferalpha, &alpha);
	for (i = 0; i < g->n; i++) {
		b = g->part[i].box;
		wlr_scene_node_set_position(&g->part[i].b->node, (int)lround(cx + (b.x - cx) * f),
				(int)lround(cy + (b.y - cy) * f));
		if (b.width > 0 && b.height > 0)
			wlr_scene_buffer_set_dest_size(g->part[i].b, MAX(1, (int)lround(b.width * f)),
					MAX(1, (int)lround(b.height * f)));
	}
	if (g->border) {
		float col[4] = {g->bcolor[0] * alpha, g->bcolor[1] * alpha, g->bcolor[2] * alpha, g->bcolor[3] * alpha};
		int w = MAX(1 + 2 * g->bw, (int)lround(g->frame.width * f));
		int h = MAX(1 + 2 * g->bw, (int)lround(g->frame.height * f));
		int x = (int)lround(cx + (g->frame.x - cx) * f), y = (int)lround(cy + (g->frame.y - cy) * f);
		wlr_scene_rect_set_color(g->border, col);
		wlr_scene_rect_set_size(g->border, w, h);
		wlr_scene_rect_set_clipped_region(g->border, (struct clipped_region){
			.area = {g->bw, g->bw, w - 2 * g->bw, h - 2 * g->bw},
			.corners = corner_radii_all(g->radius ? g->radius + 1 : 0)});
		wlr_scene_node_set_position(&g->border->node, x, y);
		if (g->shadow) {
			float sc[4] = {shadowcolor[0], shadowcolor[1], shadowcolor[2], shadowcolor[3] * alpha * alpha};
			wlr_scene_shadow_set_color(g->shadow, sc);
			wlr_scene_shadow_set_size(g->shadow, w + 2 * shadowblur, h + 2 * shadowblur);
			wlr_scene_shadow_set_clipped_region(g->shadow, (struct clipped_region){
				.area = {shadowblur, shadowblur - shadowy, w, h},
				.corners = corner_radii_all(g->radius)});
			wlr_scene_node_set_position(&g->shadow->node, x - shadowblur, y + shadowy - shadowblur);
		}
	}
	if (g->blur) {
		b = g->blurbox;
		wlr_scene_blur_set_alpha(g->blur, alpha);
		wlr_scene_blur_set_size(g->blur, MAX(1, (int)lround(b.width * f)),
				MAX(1, (int)lround(b.height * f)));
		wlr_scene_node_set_position(&g->blur->node, (int)lround(cx + (b.x - cx) * f),
				(int)lround(cy + (b.y - cy) * f));
	}
	return 0;
}

static int missionon; /* see mission.h */
static void missionclose(Client *c);
static void missionside(Monitor *m, int right);
static int topup; /* LyrTop is above LyrFS, see space.h */
static int peeking; /* the pointer holds menu bar and title bar in a space */
static int titletop(Client *c);
#include "title.h"
#include "space.h"
#include "pertag.h"
#include "fibonacci.h"
#include "genie.h"
#include "dock.h"
#include "edge.h"
#include "mission.h"
#include "lock.h"

int
layerstep(LayerSurface *l, double now)
{
	/* Menus, bars and notifications drop down from the top */
	double k = ease(l->start, now, l->wallpaper ? wallms : menums);
	double drop = menudrop, side = 0;
	uint32_t edges = l->layer_surface->current.anchor;
	float alpha = (float)(1.0 - k);

	if (l->wallpaper) {
		wlr_scene_node_for_each_buffer(&l->scene->node, bufferalpha, &alpha);
		/* blurring the whole screen is expensive, and nobody sees blurred
		 * content change in steps: every third frame is enough */
		if (k <= 0.0 || now - l->mon->blurred > 45) {
			wlr_scene_optimized_blur_mark_dirty(l->mon->wallblur);
			l->mon->blurred = now;
		}
		return !(l->fading = k > 0.0);
	}

	if ((edges & (ZWLR_LAYER_SURFACE_V1_ANCHOR_TOP
			| ZWLR_LAYER_SURFACE_V1_ANCHOR_BOTTOM)) == ZWLR_LAYER_SURFACE_V1_ANCHOR_BOTTOM)
		drop = -drop; /* the Dock rises */
	if (layeris(l, docklayer) && edges & ZWLR_LAYER_SURFACE_V1_ANCHOR_TOP) {
		side = edges & ZWLR_LAYER_SURFACE_V1_ANCHOR_LEFT ? -drop : drop; /* or comes from its side */
		drop = 0;
	}
	if (l->shadow) { /* banners come from the right, like in macOS */
		drop = 0;
		side = l->layer_surface->surface->current.width * 0.5;
	}
	wlr_scene_node_set_position(&l->scene->node, l->x + (int)lround(side * k), l->y - (int)lround(drop * k));
	wlr_scene_node_for_each_buffer(&l->scene->node, bufferalpha, &alpha);
	if (l->blur)
		wlr_scene_blur_set_alpha(l->blur, alpha);
	if (l->shadow)
		wlr_scene_shadow_set_color(l->shadow, (float[4]){0, 0, 0, noteshadow * alpha});
	return !(l->fading = k > 0.0);
}

double
ease(double start, double now, int ms)
{
	/* Part of the way still to go, 1 -> 0, for fades and menus */
	double t = animms ? (now - start) / ms : 1.0;

	return t >= 1.0 ? 0.0 : settle(MAX(t, 0.0));
}

double
settle(double t)
{
	/* Part still to go of a critically damped spring at rest at the start
	 * (soft start, soft landing, never overshoots), stretched so that it
	 * lands exactly at t = 1. Every fade and slide uses this one curve. */
	const double x = 6.0, end = (1.0 + x) * exp(-x);
	return t >= 1.0 ? 0.0 : ((1.0 + x * t) * exp(-x * t) - end) / (1.0 - end);
}

double
spring(Client *c, int i, double t, double *v)
{
	/* Damped spring (the model macOS animates with): distance still to go
	 * t ms after the start, and the speed at that moment. */
	double z = MIN(c->anim.damp, 1.0) * c->anim.freq, w, a = c->anim.d[i], b, e = exp(-z * t), co, si;

	if (c->anim.damp >= 0.999) { /* critically damped */
		b = c->anim.v[i] + z * a;
		*v = e * (b - z * (a + b * t));
		return e * (a + b * t);
	}
	w = c->anim.freq * sqrt(1.0 - c->anim.damp * c->anim.damp);
	b = (c->anim.v[i] + z * a) / w;
	co = cos(w * t);
	si = sin(w * t);

	*v = e * ((b * w - z * a) * co - (a * w + z * b) * si);
	return e * (a * co + b * si);
}

struct wlr_box
scalebox(struct wlr_box b, double f)
{
	struct wlr_box o = {.width = MAX(1, (int)lround(b.width * f)),
			.height = MAX(1, (int)lround(b.height * f))};
	o.x = b.x + (b.width - o.width) / 2;
	o.y = b.y + (b.height - o.height) / 2;
	return o;
}

void
animopen(Client *c)
{
	struct wlr_box from = scalebox(c->geom, openscale);
	if (!animms || !c->mon || !VISIBLEON(c, c->mon) || c->isfullscreen)
		return;
	c->anim.fade = 1;
	c->anim.fadestart = timems();
	c->anim.active = 0; /* starts at rest */
	animstart(c, from, 0);
	c->anim.damp = opendamp;
}

void
animstart(Client *c, struct wlr_box from, int tox)
{
	double now = timems(), v[4] = {0};
	int i;

	if (!c->mon->wlr_output->enabled) {
		c->anim.fade = 0;
		return;
	}
	/* keep the momentum when a moving window gets a new target */
	if (c->anim.active)
		for (i = 0; i < 4; i++)
			spring(c, i, MAX(0.0, now - c->anim.start), &v[i]);
	memcpy(c->anim.v, v, sizeof(v));
	c->anim.d[0] = from.x - (c->geom.x + tox);
	c->anim.d[1] = from.y - c->geom.y;
	c->anim.d[2] = from.width - c->geom.width;
	c->anim.d[3] = from.height - c->geom.height;
	c->anim.freq = 2.0 * PI / animms;
	c->anim.damp = movedamp;
	c->anim.active = 1;
	c->anim.out = tox != 0;
	c->anim.tox = tox;
	c->anim.start = now;
	animstep(c, now);
	wlr_output_schedule_frame(c->mon->wlr_output);
}

static int
scaled(int from, int len, double f, int *pos)
{
	/* Round both edges, not the length: otherwise the far edge trembles */
	*pos = (int)lround(from * f);
	return MAX(1, (int)lround((from + len) * f) - *pos);
}

static void
snapbuffer(struct wlr_scene_buffer *buffer, int sx, int sy, void *data)
{
	Snap *s = data;
	struct wlr_scene_buffer *b;
	int x, y, w, h;

	if (!buffer->buffer)
		return;
	if (s->next != &s->tree->children) { /* reuse the one of the last frame */
		b = wlr_scene_buffer_from_node(wl_container_of(s->next, (struct wlr_scene_node *)NULL, link));
		s->next = s->next->next;
	} else if ((b = wlr_scene_buffer_create(s->tree, NULL))) {
		b->point_accepts_input = noinput;
	} else {
		return;
	}
	w = scaled(sx - s->bw, buffer->dst_width, s->sx, &x);
	h = scaled(sy - s->top, buffer->dst_height, s->sy, &y);
	wlr_scene_buffer_set_dest_size(b, w, h);
	wlr_scene_buffer_set_source_box(b, &buffer->src_box);
	wlr_scene_buffer_set_transform(b, buffer->transform);
	wlr_scene_buffer_set_corner_radii(b, buffer->corners);
	wlr_scene_buffer_set_opacity(b, s->alpha);
	if (b->buffer != buffer->buffer)
		wlr_scene_buffer_set_buffer(b, buffer->buffer);
	wlr_scene_node_set_position(&b->node, s->bw + x, s->top + y);
}

typedef struct {
	struct wlr_surface *root;
	int w, h;
} Inner;

static void
innerbuffer(struct wlr_scene_buffer *buffer, int sx, int sy, void *data)
{
	Inner *in = data;
	struct wlr_scene_surface *s = wlr_scene_surface_try_from_buffer(buffer);

	if (!s || s->surface == in->root || !buffer->buffer)
		return;
	in->w = MAX(in->w, sx + buffer->dst_width);
	in->h = MAX(in->h, sy + buffer->dst_height);
}

static void
innersize(Client *c, struct wlr_box *g)
{
	/* How far the subsurfaces reach, 0 without any. Floorp draws its page in
	 * them: its outer surface has the new size first, all black where the page
	 * comes some frames later. */
	Inner in = {.root = client_surface(c)};

	wlr_scene_node_for_each_buffer(&c->scene_surface->node, innerbuffer, &in);
	g->width = MAX(0, in.w - (int)c->bw);
	g->height = MAX(0, in.h - (int)c->bw - c->th);
}

static int
hasinner(Client *c)
{
	/* Did subsurfaces fill the window before the resize? */
	return c->anim.oldinner.width >= c->anim.oldsize.width * 0.9
			&& c->anim.oldinner.height >= c->anim.oldsize.height * 0.9;
}

static int
innerready(Client *c, struct wlr_box *g)
{
	/* Have the window and its subsurfaces the size that was asked for last? */
	int w = c->geom.width - 2 * (int)c->bw, h = c->geom.height - 2 * (int)c->bw - c->th;
	struct wlr_xdg_surface *x = client_is_x11(c) ? NULL : c->surface.xdg;
	struct wlr_box i;

	/* it may still have an earlier size to go through */
	if (x && (x->configure_idle || !wl_list_empty(&x->configure_list)
			|| x->current.configure_serial != x->scheduled_serial))
		return 0;
	innersize(c, &i);
	return abs(g->width - w) <= 4 && abs(g->height - h) <= 4
			&& i.width >= w * 0.9 && i.width <= w * 1.1
			&& i.height >= h * 0.9 && i.height <= h * 1.1;
}

static float
oldframe(Client *c, struct wlr_box *in, float alpha)
{
	/* Stretch the old picture to the window of this frame and fade it out, as
	 * soon as there is something new to see below it. Returns the opacity of the
	 * new picture. */
	float k = 1.0f;
	double now = stepnow, sx, sy;
	struct wlr_scene_node *node;
	struct wlr_box *p = c->anim.oldpart, g;
	int x, y, w, h, bw = (int)c->bw;

	client_get_drawn_size(c, &g);
	if (!c->anim.newstart && (now - c->anim.oldstart > (hasinner(c) ? innerwaitms : waitms)
			|| (hasinner(c) ? innerready(c, &g) : g.width != c->anim.oldsize.width
			|| g.height != c->anim.oldsize.height)))
		c->anim.newstart = now + (hasinner(c) ? innerholdms : 0);
	if (c->anim.newstart && now > c->anim.newstart)
		k = (float)ease(c->anim.newstart, now, blendms);
	if (k <= 0.0f) {
		dropold(c);
		return 1.0f;
	}
	sx = in->width / (double)c->anim.oldsize.width;
	sy = in->height / (double)c->anim.oldsize.height;
	wl_list_for_each(node, &c->anim.old->children, link) {
		struct wlr_scene_buffer *b = wlr_scene_buffer_from_node(node);
		w = scaled(p->x - c->anim.oldbw, p->width, sx, &x);
		h = scaled(p->y - c->anim.oldtop, p->height, sy, &y);
		wlr_scene_node_set_position(node, bw + x, bw + c->th + y);
		wlr_scene_buffer_set_dest_size(b, w, h);
		wlr_scene_buffer_set_opacity(b, alpha * k);
		p++;
	}
	/* two layers of glass are darker than one: let the sum stay the same */
	return c->blur->node.enabled ? (1.0f - k) / (1.0f - glassalpha * k) : 1.0f;
}

static void
oldbuffer(struct wlr_scene_buffer *buffer, int sx, int sy, void *data)
{
	Client *c = data;
	struct wlr_scene_buffer *b;

	if (!buffer->buffer || c->anim.nold == LENGTH(c->anim.oldpart)
			|| !(b = wlr_scene_buffer_create(c->anim.old, NULL)))
		return;
	c->anim.oldpart[c->anim.nold++] = (struct wlr_box){sx, sy,
			buffer->dst_width, buffer->dst_height};
	b->point_accepts_input = noinput;
	wlr_scene_buffer_set_dest_size(b, buffer->dst_width, buffer->dst_height);
	wlr_scene_buffer_set_source_box(b, &buffer->src_box);
	wlr_scene_buffer_set_transform(b, buffer->transform);
	wlr_scene_buffer_set_corner_radii(b, buffer->corners);
	wlr_scene_buffer_set_buffer(b, buffer->buffer);
	wlr_scene_node_set_position(&b->node, sx, sy);
}

void
keepold(Client *c)
{
	/* The size is about to change: keep the present picture and blend it into
	 * the new one. Stretching only the new one would make the contents jump in
	 * the first frame. */
	struct wlr_box g;

	if (c->anim.old && hasinner(c)) { /* another size before the last one came: wait anew */
		c->anim.oldstart = timems();
		c->anim.newstart = 0;
		return;
	}
	client_get_drawn_size(c, &g);
	if (c->anim.old || g.width < 1 || g.height < 1
			|| !(c->anim.old = wlr_scene_tree_create(c->scene)))
		return;
	c->anim.oldsize = g;
	innersize(c, &c->anim.oldinner);
	c->anim.oldstart = timems();
	c->anim.oldbw = c->anim.bw;
	c->anim.oldtop = c->anim.top;
	c->anim.nold = 0;
	c->anim.newstart = 0;
	wlr_scene_node_for_each_buffer(&c->scene_surface->node, oldbuffer, c);
	wlr_scene_node_place_above(&c->anim.old->node, &c->scene_surface->node);
}

void
dropold(Client *c)
{
	if (c->anim.old)
		wlr_scene_node_destroy(&c->anim.old->node);
	c->anim.old = NULL;
}

void
placeshadow(Client *c)
{
	/* Shadows of tiled windows lie below all tiled windows: inside their own
	 * window they would darken the neighbours, differently after every change of
	 * the stacking order. Windows that overlap at rest keep their own. */
	Monitor *m = c->mon;
	int shared = m && !c->isfloating && !c->isfullscreen && layoutof(c)->arrange;
	int on = shadowblur > 0 && !c->isfullscreen && c->scene->node.enabled;

	/* a pile of shadows in the same place would be black */
	if (shared && layoutof(c)->arrange == monocle && !c->anim.out)
		on = on && c == focustop(m);
	wlr_scene_node_set_enabled(&c->shadow->node, on);
	wlr_scene_node_reparent(&c->shadow->node, shared ? layers[LyrShadow] : c->scene);
	if (!shared)
		wlr_scene_node_lower_to_bottom(&c->shadow->node);
	wlr_scene_node_set_position(&c->shadow->node, (shared ? c->anim.cur.x : 0) - shadowblur,
			(shared ? c->anim.cur.y : 0) + shadowy - shadowblur);
}

typedef struct {
	struct wlr_box box; /* of the window in front, layout-relative */
	int x, y; /* of the window behind */
	uintptr_t sum;
} Behind;

static void
addbehind(struct wlr_scene_buffer *buffer, int sx, int sy, void *data)
{
	Behind *b = data;
	struct wlr_box i, o = {b->x + sx, b->y + sy, buffer->dst_width, buffer->dst_height};

	/* every new picture comes in another wlr_buffer */
	if (wlr_box_intersection(&i, &b->box, &o))
		b->sum = b->sum * 31 + (uintptr_t)buffer->buffer;
}

static int
isbehind(Client *o, Client *c)
{
	struct wl_list *l, *head;

	if (o->scene->node.parent != c->scene->node.parent)
		return !o->isfloating;
	head = &c->scene->node.parent->children;
	for (l = c->scene->node.link.prev; l != head; l = l->prev)
		if (l == &o->scene->node.link)
			return 1;
	return 0;
}

int
behindmoves(Client *c)
{
	/* Blurring a video anew for each of its pictures costs more than showing
	 * it. True once the windows behind c have changed without a pause for
	 * blurbusyms, until they rest for half a second. */
	Client *o;
	Behind b = {.box = c->anim.cur};
	double ms = timems();

	wl_list_for_each(o, &clients, link)
		if (o != c && o->mon == c->mon && o->scene->node.enabled && isbehind(o, c)) {
			b.x = o->scene->node.x;
			b.y = o->scene->node.y;
			wlr_scene_node_for_each_buffer(&o->scene_surface->node, addbehind, &b);
		}
	if (b.sum != c->behind) {
		if (ms - c->behindlast > 150 && !c->behindbusy)
			c->behindsince = ms;
		c->behind = b.sum;
		c->behindlast = ms;
	}
	if (ms - c->behindlast >= 500)
		c->behindbusy = 0;
	else if (!c->behindbusy && ms - c->behindlast < 150
			&& c->behindlast - c->behindsince > blurbusyms) {
		c->behindbusy = 1;
		wl_event_source_timer_update(c->mon->blurtimer, 600);
	}
	return c->behindbusy;
}

int
blurtimer(void *data)
{
	/* no frame comes by itself after a video stops */
	Monitor *m = data;
	Client *c;
	int busy = 0;

	wl_list_for_each(c, &clients, link)
		if (c->mon == m && c->behindbusy) {
			if (timems() - c->behindlast >= 500) {
				c->behindbusy = 0;
				wlr_output_schedule_frame(m->wlr_output);
			} else {
				busy = 1;
			}
		}
	if (busy)
		wl_event_source_timer_update(m->blurtimer, 600);
	return 0;
}

void
placeblur(Client *c)
{
	/* A window lying over another one blurs what is really behind it. Tiled
	 * windows, and all others over the bare wallpaper, show the cached blur of
	 * the wallpaper: it looks the same there and costs nearly nothing. */
	Monitor *m = c->mon;
	Client *o;
	struct wlr_box b;
	int live = 0;

	if (!c->blur->node.enabled)
		return;
	if (c->isfloating || !layoutof(c)->arrange)
		wl_list_for_each(o, &clients, link)
			if (o != c && o->mon == m && o->scene->node.enabled
					&& wlr_box_intersection(&b, &c->anim.cur, &o->anim.cur)) {
				live = 1;
				break;
			}
	if (live && blurbusyms && c->scene->node.enabled && behindmoves(c))
		live = 0;
	else if (!live)
		c->behindbusy = 0;
	wlr_scene_blur_set_should_only_blur_bottom_layer(c->blur, !live);
}

void
animframe(Client *c, struct wlr_box b)
{
	/* Show c in box b. The client itself is only ever asked for its final
	 * size, so it redraws once; in between its picture is scaled by the GPU. */
	int bw = (int)c->bw, radius = c->isfullscreen ? 0 : cornerradius;
	struct clipped_region inner = {
		.area = {bw, bw, MAX(1, b.width - 2 * bw), MAX(1, b.height - 2 * bw)},
		/* reaches a little under the contents, whose radius is the same as the
		 * outer one: smoothing makes the line thinner in the curves otherwise */
		.corners = corner_radii_all(radius ? radius + 1 : 0),
	};
	struct wlr_box g;
	struct wl_list *next;
	float alpha = c->anim.genie ? 0.0f
		: c->anim.fade ? (float)(1.0 - ease(c->anim.fadestart, stepnow, fadems)) : 1.0f;
	Snap s = {.bw = bw, .top = bw + c->th, .alpha = alpha};
	struct wlr_box content = {bw, s.top, inner.area.width, MAX(1, inner.area.height - c->th)};

	c->anim.cur = b;
	c->anim.bw = bw;
	c->anim.top = s.top;
	wlr_scene_node_set_enabled(&c->back->node, c->isfullscreen);
	if (c->isfullscreen && c->mon) { /* xdg-shell: nothing may show through */
		double a = (double)b.width * b.height / MAX(1.0, (double)c->mon->m.width * c->mon->m.height);
		float bg[4];
		int i;
		a = MIN(1.0, a * a);
		for (i = 0; i < 4; i++)
			bg[i] = fullscreen_bg[i] * (float)a;
		wlr_scene_rect_set_color(c->back, bg);
		wlr_scene_rect_set_size(c->back, b.width, b.height);
	}
	wlr_scene_node_set_position(&c->scene->node, b.x, b.y);
	wlr_scene_rect_set_size(c->border, b.width, b.height);
	wlr_scene_rect_set_corner_radius(c->border, radius);
	wlr_scene_rect_set_clipped_region(c->border, inner);
	wlr_scene_blur_set_size(c->blur, inner.area.width, inner.area.height);
	wlr_scene_blur_set_corner_radii(c->blur, corner_radii_all(radius));
	wlr_scene_node_set_position(&c->blur->node, bw, bw);
	wlr_scene_shadow_set_size(c->shadow, b.width + 2 * shadowblur, b.height + 2 * shadowblur);
	placeshadow(c);
	wlr_scene_shadow_set_clipped_region(c->shadow, (struct clipped_region){
		.area = {shadowblur, shadowblur - shadowy, b.width, b.height},
		.corners = corner_radii_all(radius),
	});

	/* the contents may have a new size since the last frame */
	wlr_scene_node_for_each_buffer(&c->scene_surface->node, roundbuffer, c);
	client_get_drawn_size(c, &g);
	if ((c->anim.old || b.width != c->geom.width || b.height != c->geom.height)
			&& g.width > 0 && g.height > 0 && !c->anim.snap
			&& (c->anim.snap = wlr_scene_tree_create(c->scene)))
		/* below the hidden window: that one must count as visible, or the
		 * client is told to stop drawing */
		wlr_scene_node_place_below(&c->anim.snap->node, &c->scene_surface->node);
	else if (c->anim.snap && (!c->anim.active || g.width < 1 || g.height < 1)) {
		wlr_scene_node_destroy(&c->anim.snap->node);
		c->anim.snap = NULL;
	}
	setalpha(c, alpha);
	titleframe(c, inner.area.width, alpha);
	if (c->anim.old)
		s.alpha *= oldframe(c, &content, alpha);
	if (!c->anim.snap)
		return;
	s.tree = c->anim.snap;
	s.next = s.tree->children.next;
	s.sx = content.width / (double)MAX(1, MIN(g.width, c->geom.width - 2 * bw));
	s.sy = content.height / (double)MAX(1, MIN(g.height, c->geom.height - 2 * bw - c->th));
	wlr_scene_node_for_each_buffer(&c->scene_surface->node, snapbuffer, &s);
	for (; s.next != &s.tree->children; s.next = next) {
		next = s.next->next;
		wlr_scene_node_destroy(wl_container_of(s.next, (struct wlr_scene_node *)NULL, link));
	}
}

int
animstep(Client *c, double now)
{
	/* Place c for this frame. Returns 1 once the animation has finished. */
	struct wlr_box b = c->geom;
	double t = MAX(0.0, now - c->anim.start), o[4], v;
	int i, rest = t > 0.0;

	stepnow = now;
	for (i = 0; i < 4 && t < 3.0 * animms; i++) {
		o[i] = spring(c, i, t, &v);
		/* the last pixels take long and nobody sees them */
		if (fabs(o[i]) > 1.5 || fabs(v) > 0.03)
			rest = 0;
	}
	if (c->anim.fade && now - c->anim.fadestart < fadems)
		rest = 0;
	if (c->anim.old && now < HUGE_VAL) /* still blending, or waiting for the client */
		rest = 0;
	if (rest || (t >= 3.0 * animms && !(c->anim.old && hasinner(c) && now < HUGE_VAL
			&& now - c->anim.oldstart < innerwaitms + innerholdms + 2 * blendms))) {
		c->anim.active = c->anim.fade = 0;
		dropold(c);
		if (c->anim.out)
			wlr_scene_node_set_enabled(&c->scene->node, 0);
		c->anim.out = 0;
		animframe(c, c->geom);
		return 1;
	}
	b.x += c->anim.tox + (int)lround(o[0]);
	b.y += (int)lround(o[1]);
	/* round the far edges as one number, so that an edge at rest stays put */
	b.width = MAX(1 + 2 * (int)c->bw, c->geom.x + c->geom.width + c->anim.tox
			+ (int)lround(o[0] + o[2]) - b.x);
	b.height = MAX(1 + 2 * (int)c->bw + c->th, c->geom.y + c->geom.height
			+ (int)lround(o[1] + o[3]) - b.y);
	/* same picture as the last frame: nothing to draw, unless the client drew,
	 * which makes its hidden full-size picture visible again */
	if (c->anim.fade || c->anim.snap || c->anim.old || !wlr_box_equal(&b, &c->anim.cur))
		animframe(c, b);
	return 0;
}

void
applybounds(Client *c, struct wlr_box *bbox)
{
	/* set minimum client size to 1 */
	c->geom.width = MAX(1 + 2 * (int)c->bw, c->geom.width);
	c->geom.height = MAX(1 + 2 * (int)c->bw + c->th, c->geom.height);

	if (!c->isfullscreen) {
		struct wlr_box min = {0}, max = {0};
		client_get_size_hints(c, &max, &min);
		c->geom.width = MAX(min.width + 2 * (int)c->bw, c->geom.width);
		c->geom.height = MAX(min.height + 2 * (int)c->bw + c->th, c->geom.height);
		/* Some clients set their max size to INT_MAX, which does not violate the
		 * protocol but it's unnecessary, as they can set their max size to zero. */
		if (max.width > 0 && 2 * (int)c->bw <= INT_MAX - max.width) /* Checks for overflow */
			c->geom.width = MIN(max.width + 2 * (int)c->bw, c->geom.width);
		if (max.height > 0 && 2 * (int)c->bw + c->th <= INT_MAX - max.height) /* Checks for overflow */
			c->geom.height = MIN(max.height + 2 * (int)c->bw + c->th, c->geom.height);
	}

	if (c->geom.x >= bbox->x + bbox->width)
		c->geom.x = bbox->x + bbox->width - c->geom.width;
	if (c->geom.y >= bbox->y + bbox->height)
		c->geom.y = bbox->y + bbox->height - c->geom.height;
	if (c->geom.x + c->geom.width <= bbox->x)
		c->geom.x = bbox->x;
	if (c->geom.y + c->geom.height <= bbox->y)
		c->geom.y = bbox->y;
}

void
applyrules(Client *c)
{
	/* rule matching */
	const char *appid, *title, *instance;
	uint32_t newtags = 0;
	int i;
	const Rule *r;
	Monitor *mon = selmon, *m;
	size_t j;
	int over;

	c->scratchkey = 0;
	appid = client_get_appid(c);
	instance = client_get_instance(c);
	title = client_get_title(c);

	for (r = rules; r < END(rules); r++) {
		if ((!r->title || (title && strstr(title, r->title)))
				&& (!r->id || (appid && strstr(appid, r->id)) || (instance && strstr(instance, r->id)))) {
			c->isfloating = r->isfloating;
			c->scratchkey = r->scratchkey;
			newtags |= r->tags;
			i = 0;
			wl_list_for_each(m, &mons, link) {
				if (r->monitor == i++)
					mon = m;
			}
		}
	}

	c->isfloating |= over = client_is_float_type(c);
	if (title && (strstr(title, "Open File") || strstr(title, "Save File") ||
			strstr(title, "Open Folder") || strstr(title, "Choose Files") ||
			strstr(title, "File Upload") || strstr(title, "Enter name of file") ||
			strstr(title, "Save As") || strstr(title, "Open") ||
			strstr(title, "Save") || strstr(title, "File Chooser"))) {
		c->isfloating = over = 1;
	}
	if (appid && (strstr(appid, "portal") || strstr(appid, "filechooser") ||
			strstr(appid, "FileChooser") || strstr(appid, "zenity"))) {
		c->isfloating = over = 1;
	}
	/* Beside a full screen window only dialogs and the like: go to the desktop */
	for (j = 0; j < LENGTH(overspace); j++)
		over |= appid && strstr(appid, overspace[j]);
	if (!newtags && !over && !c->scratchkey && !c->isfullscreen && spaceshown(mon)
			&& client_surface(c)->mapped) {
		viewmon(mon, deskof(mon->tagset[mon->seltags]));
		wl_list_remove(&c->flink); /* it still is the one to focus */
		wl_list_insert(&fstack, &c->flink);
	}
	setmon(c, mon, newtags);
}

int
layerof(Client *c)
{
	/* Full screen windows and their dialogs on top. In the floating layout all
	 * others share a layer, so that "real" floating ones are not always on top */
	return c->isfullscreen || c->tags & SPACEMASK ? LyrFS
		: c->isfloating && c->mon && layoutof(c)->arrange ? LyrFloat : LyrTile;
}

void
arrange(Monitor *m)
{
	Client *c;

	tagsync(m);
	if (!m->wlr_output->enabled)
		return;

	wl_list_for_each(c, &clients, link) {
		if (c->mon == m) {
			if (VISIBLEON(c, m) && c->anim.out)
				animstart(c, c->anim.cur, 0);
			wlr_scene_node_set_enabled(&c->scene->node, VISIBLEON(c, m) || c->anim.out);
			client_set_suspended(c, !VISIBLEON(c, m)
					&& (!c->image_capture_source
					|| wl_list_empty(&c->image_capture_source->resources)));
		}
	}

	strncpy(m->ltsymbol, m->lt[m->sellt]->symbol, LENGTH(m->ltsymbol));

	/* does nothing for windows that are in the right layer already */
	wl_list_for_each(c, &clients, link)
		if (c->mon == m)
			wlr_scene_node_reparent(&c->scene->node, layers[layerof(c)]);

	if (m->lt[m->sellt]->arrange)
		m->lt[m->sellt]->arrange(m);
	missionsync();
	spacebar(m);
	motionnotify(0, NULL, 0, 0, 0, 0);
	checkidleinhibitor(NULL);
}

void
arrangelayer(Monitor *m, struct wl_list *list, struct wlr_box *usable_area, int exclusive)
{
	LayerSurface *l;
	struct wlr_box full_area = m->m;

	wl_list_for_each(l, list, link) {
		struct wlr_layer_surface_v1 *layer_surface = l->layer_surface;

		if (!layer_surface->initialized)
			continue;

		if (exclusive != (layer_surface->current.exclusive_zone > 0))
			continue;

		/* keep inkpane's overlay off the bar so the bar stays clickable */
		if (layer_surface->namespace && strncasecmp(layer_surface->namespace, "inkpane", 7) == 0) {
			struct wlr_box ua = *usable_area;
			wlr_scene_layer_surface_v1_configure(l->scene_layer, &ua, &ua);
		} else
		wlr_scene_layer_surface_v1_configure(l->scene_layer, &full_area, usable_area);
		l->x = l->scene->node.x;
		l->y = l->scene->node.y;
		if (l->fading)
			layerstep(l, timems());
		wlr_scene_node_set_position(&l->popups->node, l->x, l->y);
	}
}

void
arrangelayers(Monitor *m)
{
	int i;
	struct wlr_box usable_area = m->m;
	LayerSurface *l;
	uint32_t layers_above_shell[] = {
		ZWLR_LAYER_SHELL_V1_LAYER_OVERLAY,
		ZWLR_LAYER_SHELL_V1_LAYER_TOP,
	};
	if (!m->wlr_output->enabled)
		return;

	/* Arrange exclusive surfaces from top->bottom */
	for (i = 3; i >= 0; i--)
		arrangelayer(m, &m->layers[i], &usable_area, 1);

	if (!wlr_box_equal(&usable_area, &m->w)) {
		m->w = usable_area;
		arrange(m);
	}

	/* Arrange non-exclusive surfaces from top->bottom */
	for (i = 3; i >= 0; i--)
		arrangelayer(m, &m->layers[i], &usable_area, 0);
	spacebar(m);

	/* Find topmost keyboard interactive layer that has indicated it wants
	 * exclusive access to the keyboard, if such a layer exists */
	for (i = 0; i < (int)LENGTH(layers_above_shell); i++) {
		wl_list_for_each_reverse(l, &m->layers[layers_above_shell[i]], link) {
			if (locked ||
					l->layer_surface->current.keyboard_interactive != ZWLR_LAYER_SURFACE_V1_KEYBOARD_INTERACTIVITY_EXCLUSIVE ||
					!l->mapped)
				continue;
			focusclient(NULL, l, 0);
			return;
		}
	}
}

void
axisnotify(struct wl_listener *listener, void *data)
{
	/* This event is forwarded by the cursor when a pointer emits an axis event,
	 * for example when you move the scroll wheel. */
	struct wlr_pointer_axis_event *event = data;
	const Axis *a;
	unsigned int adir;
	struct wlr_keyboard *keyboard;
	uint32_t mods;

	wlr_idle_notifier_v1_notify_activity(idle_notifier, seat);

	if (!locked) {
		if (event->orientation == WL_POINTER_AXIS_VERTICAL_SCROLL)
			adir = event->delta > 0 ? AxisDown : AxisUp;
		else
			adir = event->delta > 0 ? AxisRight : AxisLeft;
		keyboard = wlr_seat_get_keyboard(seat);
		mods = keyboard ? wlr_keyboard_get_modifiers(keyboard) : 0;
		for (a = axes; a < END(axes); a++) {
			if (CLEANMASK(mods) == CLEANMASK(a->mod) && adir == a->dir && a->func) {
				a->func(&a->arg);
				return;
			}
		}
	}

	/* Notify the client with pointer focus of the axis event. */
	wlr_seat_pointer_notify_axis(seat,
			event->time_msec, event->orientation, event->delta,
			event->delta_discrete, event->source, event->relative_direction);
}

void
beginmove(Client *c)
{
	grabc = c;
	cursor_mode = CurMove;
	grabcx = (int)round(cursor->x) - c->geom.x;
	grabcy = (int)round(cursor->y) - c->geom.y;
	wlr_cursor_set_xcursor(cursor, cursor_mgr, "all-scroll");
}

void
buttonpress(struct wl_listener *listener, void *data)
{
	struct wlr_pointer_button_event *event = data;
	struct wlr_keyboard *keyboard;
	uint32_t mods, edges;
	Client *c = NULL;
	LayerSurface *l = NULL;
	struct wlr_surface *under = NULL; /* NULL on a title bar */
	const Button *b;

	wlr_idle_notifier_v1_notify_activity(idle_notifier, seat);

	switch (event->state) {
	case WL_POINTER_BUTTON_STATE_PRESSED:
		cursor_mode = CurPressed;
		selmon = xytomon(cursor->x, cursor->y);
		if (locked)
			break;

		keyboard = wlr_seat_get_keyboard(seat);
		mods = keyboard ? wlr_keyboard_get_modifiers(keyboard) : 0;
		if (missionpress())
			return;
		if (event->button == BTN_LEFT && !CLEANMASK(mods) && (c = edgeat(&edges))) {
			focusclient(c, NULL, 1);
			edgegrab(c, edges);
			return;
		}

		/* Change focus if the button was _pressed_ over a client
		   or a layer surface with on-demand keyboard interactivity */
		xytonode(cursor->x, cursor->y, &under, &c, &l, NULL, NULL);
		if (c && (!client_is_unmanaged(c) || client_wants_focus(c))) {
			focusclient(c, NULL, 1);
		} else if (l && l->layer_surface->current.keyboard_interactive) {
			focusclient(NULL, l, 0);
		}

		for (b = buttons; b < END(buttons); b++) {
			if (CLEANMASK(mods) == CLEANMASK(b->mod) &&
					event->button == b->button && b->func) {
				b->func(&b->arg);
				return;
			}
		}
		if (c && !under && event->button == BTN_LEFT && titledown(c))
			return;
		break;
	case WL_POINTER_BUTTON_STATE_RELEASED:
		if (titlepress && event->button == BTN_LEFT) {
			cursor_mode = CurNormal;
			titleup();
			return;
		}
		/* If you released any buttons, we exit interactive move/resize mode. */
		if (!locked && cursor_mode != CurNormal && cursor_mode != CurPressed) {
			cursor_mode = CurNormal;
			wlr_seat_pointer_notify_button(seat, event->time_msec, event->button, event->state);
			/* Update the cursor */
			wlr_seat_pointer_clear_focus(seat);
			motionnotify(0, NULL, 0, 0, 0, 0);
			/* Drop the window off on its new monitor */
			selmon = xytomon(cursor->x, cursor->y);
			setmon(grabc, selmon, 0);
			grabc = NULL;
			return;
		}
		cursor_mode = CurNormal;
		break;
	}
	/* If the event wasn't handled by the compositor, notify the client with
	 * pointer focus that a button press has occurred */
	wlr_seat_pointer_notify_button(seat,
			event->time_msec, event->button, event->state);
}

void
capturerequest(struct wl_listener *listener, void *data)
{
	struct wlr_ext_foreign_toplevel_image_capture_source_manager_v1_request *request = data;
	Client *view = request->toplevel_handle->data;

	if (!view->image_capture_source) {
		view->image_capture_source = wlr_ext_image_capture_source_v1_create_with_scene_node(
				&view->image_capture_scene->tree.node, event_loop, alloc, drw);
		if (!view->image_capture_source)
			return;
	}

	wlr_ext_foreign_toplevel_image_capture_source_manager_v1_request_accept(
		request, view->image_capture_source);

	client_set_suspended(view, 0);
}

void
chvt(const Arg *arg)
{
	wlr_session_change_vt(session, arg->ui);
}

void
checkidleinhibitor(struct wlr_surface *exclude)
{
	int inhibited = 0, unused_lx, unused_ly;
	struct wlr_idle_inhibitor_v1 *inhibitor;
	wl_list_for_each(inhibitor, &idle_inhibit_mgr->inhibitors, link) {
		struct wlr_surface *surface = wlr_surface_get_root_surface(inhibitor->surface);
		struct wlr_scene_tree *tree = surface->data;
		/* Only one inhibitor is being destroyed: its surface may have others */
		if (exclude == inhibitor->surface) {
			exclude = NULL;
			continue;
		}
		if (bypass_surface_visibility || (!tree
				|| wlr_scene_node_coords(&tree->node, &unused_lx, &unused_ly))) {
			inhibited = 1;
			break;
		}
	}

	wlr_idle_notifier_v1_set_inhibited(idle_notifier, inhibited);
}

void
cleanup(void)
{
	char **name;

	cleanuplisteners();
#ifdef XWAYLAND
	wlr_xwayland_destroy(xwayland);
	xwayland = NULL;
#endif
	wl_display_destroy_clients(dpy);
	if (child_pid > 0) {
		kill(-child_pid, SIGTERM);
		waitpid(child_pid, NULL, 0);
	}
	wlr_xcursor_manager_destroy(cursor_mgr);

	destroykeyboardgroup(&kb_group->destroy, NULL);

	input_method_relay_finish(input_method_relay);
	input_method_relay = NULL;

	/* If it's not destroyed manually, it will cause a use-after-free of wlr_seat.
	 * Destroy it until it's fixed on the wlroots side */
	if (backend)
		wlr_backend_destroy(backend);

	wl_array_for_each(name, &offmons)
		free(*name);
	wl_array_release(&offmons);

	wl_display_destroy(dpy);
	/* Destroy after the wayland display (when the monitors are already destroyed)
	   to avoid destroying them with an invalid scene output. */
	wlr_scene_node_destroy(&scene->tree.node);
}

void
cleanupmon(struct wl_listener *listener, void *data)
{
	Monitor *m = wl_container_of(listener, m, destroy);
	LayerSurface *l, *tmp;
	Ghost *g, *gtmp;
	Genie *ge, *getmp;
	Pen *pen;
	struct wlr_virtual_pointer_v1 *pointer;
	size_t i;

	DwlIpcOutput *ipc_output, *ipc_output_tmp;

	/* The bar still owns these: only cut them off, it releases them itself */
	wl_list_for_each_safe(ipc_output, ipc_output_tmp, &m->dwl_ipc_outputs, link) {
		wl_resource_set_user_data(ipc_output->resource, NULL);
		wl_list_remove(&ipc_output->link);
		free(ipc_output);
	}

	/* wlr_cursor doesn't forget the output of the devices mapped to it */
	wl_list_for_each(pen, &pens, link)
		wlr_cursor_map_input_to_output(cursor, pen->device, NULL); /* updatemons() maps them again */
	wl_list_for_each(pointer, &virtual_pointer_mgr->virtual_pointers, link) {
		if (pointer->pointer.base.data == m->wlr_output)
			wlr_cursor_map_input_to_output(cursor, &pointer->pointer.base, NULL);
	}

	/* Destroy the scene output first: a client that the layer surfaces
	 * destroyed below uncover would be sent wl_surface.enter for it */
	wlr_scene_output_destroy(m->scene_output);

	/* m->layers[i] are intentionally not unlinked */
	for (i = 0; i < LENGTH(m->layers); i++) {
		wl_list_for_each_safe(l, tmp, &m->layers[i], link)
			wlr_layer_surface_v1_destroy(l->layer_surface);
	}
	/* after the layer surfaces: they leave ghosts as well */
	wl_list_for_each_safe(g, gtmp, &ghosts, link)
		if (g->mon == m)
			ghostdestroy(g);
	wl_list_for_each_safe(ge, getmp, &genies, link)
		if (ge->mon == m)
			genieend(ge);

	wl_list_remove(&m->destroy.link);
	wl_list_remove(&m->frame.link);
	wl_list_remove(&m->link);
	wl_list_remove(&m->request_state.link);
	if (m->lock_surface)
		destroylocksurface(&m->destroy_lock_surface, NULL);
	m->wlr_output->data = NULL;
	wlr_output_layout_remove(output_layout, m->wlr_output);

	closemon(m);
	wl_event_source_remove(m->docktimer);
	wl_event_source_remove(m->latetimer);
	wl_event_source_remove(m->blurtimer);
	wl_event_source_remove(m->donetimer);
	wlr_scene_node_destroy(&m->wallblur->node);
	free(m);
}

void
cleanuplisteners(void)
{
	size_t i;

	for (i = 0; i < LENGTH(gesturelisteners); i++)
		wl_list_remove(&gesturelisteners[i].link);
	wl_list_remove(&cursor_axis.link);
	wl_list_remove(&cursor_button.link);
	wl_list_remove(&cursor_frame.link);
	wl_list_remove(&cursor_motion.link);
	wl_list_remove(&cursor_motion_absolute.link);
	wl_list_remove(&cursor_tablet_tool_axis.link);
	wl_list_remove(&cursor_tablet_tool_button.link);
	wl_list_remove(&cursor_tablet_tool_proximity.link);
	wl_list_remove(&cursor_tablet_tool_tip.link);
	wl_list_remove(&gpu_reset.link);
	wl_list_remove(&new_idle_inhibitor.link);
	wl_list_remove(&layout_change.link);
	wl_list_remove(&new_input_device.link);
	wl_list_remove(&backend_destroy.link);
	wl_list_remove(&new_virtual_keyboard.link);
	wl_list_remove(&new_virtual_pointer.link);
	wl_list_remove(&new_pointer_constraint.link);
	wl_list_remove(&new_output.link);
	wl_list_remove(&new_xdg_toplevel.link);
	wl_list_remove(&new_xdg_decoration.link);
	wl_list_remove(&new_xdg_popup.link);
	wl_list_remove(&new_layer_surface.link);
	wl_list_remove(&output_mgr_apply.link);
	wl_list_remove(&output_mgr_test.link);
	wl_list_remove(&output_power_mgr_set_mode.link);
	wl_list_remove(&request_activate.link);
	wl_list_remove(&request_cursor.link);
	wl_list_remove(&request_set_psel.link);
	wl_list_remove(&request_set_sel.link);
	wl_list_remove(&request_set_cursor_shape.link);
	wl_list_remove(&request_start_drag.link);
	wl_list_remove(&start_drag.link);
	wl_list_remove(&new_session_lock.link);
	if (session)
		wl_list_remove(&session_active.link);
	wl_list_remove(&new_foreign_toplevel_capture_request.link);
#ifdef XWAYLAND
	if (xwayland) {
		wl_list_remove(&new_xwayland_surface.link);
		wl_list_remove(&xwayland_ready.link);
	}
#endif
}

void
closemon(Monitor *m)
{
	/* update selmon if needed and
	 * move closed monitor's clients to the focused one */
	Client *c;
	Monitor *o;
	int i;

	missionkill();
	if (m == selmon || wl_list_empty(&mons)) {
		selmon = NULL;
		wl_list_for_each(o, &mons, link) {
			/* don't switch to disabled mons */
			if (o->wlr_output->enabled) {
				selmon = o;
				break;
			}
		}
	}

	wl_list_for_each(c, &clients, link) {
		if (c->mon == m)
			setmon(c, selmon, c->tags);
	}
	for (i = 0; i < 2; i++) /* the spaces went along */
		if (m->tagset[i] & SPACEMASK && !((c = spaceowner(m->tagset[i])) && (c->mon == m || !c->mon)))
			m->tagset[i] = 1;
	focusclient(focustop(selmon), NULL, 1);
	printstatus();
}

void
commitlayersurfacenotify(struct wl_listener *listener, void *data)
{
	LayerSurface *l = wl_container_of(listener, l, surface_commit);
	struct wlr_layer_surface_v1 *layer_surface = l->layer_surface;
	struct wlr_scene_tree *scene_layer = layers[layermap[layer_surface->current.layer]];
	struct wlr_layer_surface_v1_state old_state;

	if (l->layer_surface->initial_commit) {
		client_set_scale(layer_surface->surface, l->mon->wlr_output->scale);

		/* Temporarily set the layer's current state to pending
		 * so that we can easily arrange it */
		old_state = l->layer_surface->current;
		l->layer_surface->current = l->layer_surface->pending;
		arrangelayers(l->mon);
		l->layer_surface->current = old_state;
		return;
	}

	if (layer_surface->current.layer == ZWLR_LAYER_SHELL_V1_LAYER_BACKGROUND)
		wlr_scene_optimized_blur_mark_dirty(l->mon->wallblur);
	if (l->blur) {
		struct wlr_scene_buffer *mask = NULL;
		wlr_scene_blur_set_size(l->blur, layer_surface->surface->current.width,
				layer_surface->surface->current.height);
		if (!wlr_scene_blur_get_transparency_mask_source(l->blur)) {
			wlr_scene_node_for_each_buffer(&l->scene->node, firstbuffer, &mask);
			if (mask)
				wlr_scene_blur_set_transparency_mask_source(l->blur, mask);
		}
	}
	if (l->shadow) {
		int w = layer_surface->surface->current.width;
		int h = layer_surface->surface->current.height - noteinset;

		wlr_scene_node_set_enabled(&l->shadow->node, w > 0 && h > 0);
		if (w > 0 && h > 0) {
			wlr_scene_shadow_set_size(l->shadow, w + 2 * shadowblur, h + 2 * shadowblur);
			wlr_scene_shadow_set_clipped_region(l->shadow, (struct clipped_region){
				.area = {shadowblur, shadowblur - shadowy, w, h},
				.corners = corner_radii_all(noteradius)});
			wlr_scene_node_set_position(&l->shadow->node, -shadowblur, noteinset + shadowy - shadowblur);
		}
	}
	if ((l->blur || l->fade || l->wallpaper) && animms && !l->mapped && layer_surface->surface->mapped) {
		l->fading = 1;
		l->start = timems();
		layerstep(l, l->start);
		wlr_output_schedule_frame(l->mon->wlr_output);
	}

	if (layer_surface->current.committed == 0 && l->mapped == layer_surface->surface->mapped)
		return;
	l->mapped = layer_surface->surface->mapped;
	wlr_scene_node_set_enabled(&l->scene->node, l->mapped);

	if (scene_layer != l->scene->node.parent) {
		wlr_scene_node_reparent(&l->scene->node, scene_layer);
		wl_list_remove(&l->link);
		wl_list_insert(&l->mon->layers[layer_surface->current.layer], &l->link);
		wlr_scene_node_reparent(&l->popups->node, (layer_surface->current.layer
				< ZWLR_LAYER_SHELL_V1_LAYER_TOP ? layers[LyrTop] : scene_layer));
	}

	arrangelayers(l->mon);
	spacebar(l->mon);
	/* A layer surface that no longer wants the keyboard gives it back */
	if (layer_surface->surface == seat->keyboard_state.focused_surface
			&& !layer_surface->current.keyboard_interactive)
		focusclient(focustop(selmon), NULL, 1);
	/* Give pointer focus to a surface mapped under the cursor without waiting
	 * for the cursor to move, once the scene graph has handled this commit */
	wl_event_loop_add_idle(event_loop, refocuspointer, NULL);
}

void
commitlocksurface(struct wl_listener *listener, void *data)
{
	Monitor *m = wl_container_of(listener, m, commit_lock_surface);

	if (!m->lock_surface->surface->mapped)
		return;

	wl_list_remove(&m->commit_lock_surface.link);
	wl_list_init(&m->commit_lock_surface.link);
	lockdrawn();

	motionnotify(0, NULL, 0, 0, 0, 0);
}

void
commitnotify(struct wl_listener *listener, void *data)
{
	Client *c = wl_container_of(listener, c, commit);

	if (c->surface.xdg->initial_commit) {
		/*
		 * Get the monitor this client will be rendered on
		 * Note that if the user set a rule in which the client is placed on
		 * a different monitor based on its title, this will likely select
		 * a wrong monitor.
		 */
		applyrules(c);
		if (c->mon) {
			client_set_scale(client_surface(c), c->mon->wlr_output->scale);
		}
		setmon(c, NULL, 0); /* Make sure to reapply rules in mapnotify() */

		wlr_xdg_toplevel_set_wm_capabilities(c->surface.xdg->toplevel,
				WLR_XDG_TOPLEVEL_WM_CAPABILITIES_FULLSCREEN
				| WLR_XDG_TOPLEVEL_WM_CAPABILITIES_MAXIMIZE
				| WLR_XDG_TOPLEVEL_WM_CAPABILITIES_MINIMIZE);
		if (c->decoration)
			requestdecorationmode(&c->set_decoration_mode, c->decoration);
		wlr_xdg_toplevel_set_size(c->surface.xdg->toplevel, 0, 0);
		if (!c->isfloating)
			client_set_tiled(c, WLR_EDGE_TOP | WLR_EDGE_BOTTOM | WLR_EDGE_LEFT |
					WLR_EDGE_RIGHT);
		return;
	}

	if (c->isfloating && !c->isfullscreen && c->mon && !c->iscentered) {
		c->geom.x = c->mon->w.x + (c->mon->w.width - c->geom.width) / 2;
		c->geom.y = c->mon->w.y + (c->mon->w.height - c->geom.height) / 2;
		c->iscentered = 1;
	}

	resize(c, c->geom, (c->isfloating && !c->isfullscreen));
}

void
commitpopup(struct wl_listener *listener, void *data)
{
	struct wlr_surface *surface = data;
	struct wlr_xdg_popup *popup = wlr_xdg_popup_try_from_wlr_surface(surface);
	Popup *p = wl_container_of(listener, p, commit);
	LayerSurface *l = NULL;
	Client *c = NULL;
	struct wlr_box box;
	int type = -1;

	if (!popup->base->initial_commit)
		return;

	type = toplevel_from_wlr_surface(popup->base->surface, &c, &l);
	if (!popup->parent || type < 0)
		return;
	/* The parent has no scene tree until it is mapped (a toplevel) or has
	 * made its initial commit (a popup) */
	if (!popup->parent->data || (l && !l->mon) || (c && !c->mon)) {
		wlr_xdg_popup_destroy(popup);
		return;
	}
	popup->base->surface->data = wlr_scene_xdg_surface_create(c && popup->parent
			== client_surface(c) ? c->popups : popup->parent->data, popup->base);
	box = type == LayerShell ? l->mon->m : c->mon->w;
	box.x -= (type == LayerShell ? l->scene->node.x
			: c->geom.x + (int)c->bw - c->surface.xdg->geometry.x);
	box.y -= (type == LayerShell ? l->scene->node.y
			: c->geom.y + (int)c->bw + c->th - c->surface.xdg->geometry.y);
	wlr_xdg_popup_unconstrain_from_box(popup, &box);
	destroypopup(&p->destroy, NULL);
}

void
createdecoration(struct wl_listener *listener, void *data)
{
	struct wlr_xdg_toplevel_decoration_v1 *deco = data;
	Client *c = deco->toplevel->base->data;
	c->decoration = deco;

	LISTEN(&deco->events.request_mode, &c->set_decoration_mode, requestdecorationmode);
	LISTEN(&deco->events.destroy, &c->destroy_decoration, destroydecoration);

	requestdecorationmode(&c->set_decoration_mode, deco);
}

void
createidleinhibitor(struct wl_listener *listener, void *data)
{
	struct wlr_idle_inhibitor_v1 *idle_inhibitor = data;
	struct wl_listener *destroy = ecalloc(1, sizeof(*destroy));
	LISTEN(&idle_inhibitor->events.destroy, destroy, destroyidleinhibitor);

	checkidleinhibitor(NULL);
}

void
createkeyboard(struct wlr_keyboard *keyboard)
{
	/* Set the keymap to match the group keymap */
	wlr_keyboard_set_keymap(keyboard, kb_group->wlr_group->keyboard.keymap);

	/* Add the new keyboard to the group */
	wlr_keyboard_group_add_keyboard(kb_group->wlr_group, keyboard);
}

KeyboardGroup *
createkeyboardgroup(void)
{
	KeyboardGroup *group = ecalloc(1, sizeof(*group));
	struct xkb_context *context;
	struct xkb_keymap *keymap;

	group->wlr_group = wlr_keyboard_group_create();
	group->wlr_group->data = group;

	/* Prepare an XKB keymap and assign it to the keyboard group. */
	context = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
	if (!(keymap = xkb_keymap_new_from_names(context, &xkb_rules,
				XKB_KEYMAP_COMPILE_NO_FLAGS)))
		die("failed to compile keymap");

	wlr_keyboard_set_keymap(&group->wlr_group->keyboard, keymap);
	xkb_keymap_unref(keymap);
	xkb_context_unref(context);

	wlr_keyboard_set_repeat_info(&group->wlr_group->keyboard, repeat_rate, repeat_delay);

	/* Set up listeners for keyboard events */
	LISTEN(&group->wlr_group->keyboard.events.key, &group->key, keypress);
	LISTEN(&group->wlr_group->keyboard.events.modifiers, &group->modifiers, keypressmod);

	group->key_repeat_source = wl_event_loop_add_timer(event_loop, keyrepeat, group);

	/* A seat can only have one keyboard, but this is a limitation of the
	 * Wayland protocol - not wlroots. We assign all connected keyboards to the
	 * same wlr_keyboard_group, which provides a single wlr_keyboard interface for
	 * all of them. Set this combined wlr_keyboard as the seat keyboard.
	 */
	wlr_seat_set_keyboard(seat, &group->wlr_group->keyboard);
	return group;
}

void
createlayersurface(struct wl_listener *listener, void *data)
{
	struct wlr_layer_surface_v1 *layer_surface = data;
	LayerSurface *l;
	size_t i;
	struct wlr_surface *surface = layer_surface->surface;
	struct wlr_scene_tree *scene_layer = layers[layermap[layer_surface->pending.layer]];

	if (!layer_surface->output
			&& !(layer_surface->output = selmon ? selmon->wlr_output : NULL)) {
		wlr_layer_surface_v1_destroy(layer_surface);
		return;
	}

	l = layer_surface->data = ecalloc(1, sizeof(*l));
	l->type = LayerShell;
	LISTEN(&surface->events.commit, &l->surface_commit, commitlayersurfacenotify);
	LISTEN(&surface->events.unmap, &l->unmap, unmaplayersurfacenotify);
	LISTEN(&layer_surface->events.destroy, &l->destroy, destroylayersurfacenotify);

	l->layer_surface = layer_surface;
	l->mon = layer_surface->output->data;
	l->scene_layer = wlr_scene_layer_surface_v1_create(scene_layer, layer_surface);
	l->scene = l->scene_layer->tree;
	l->popups = surface->data = wlr_scene_tree_create(layer_surface->current.layer
			< ZWLR_LAYER_SHELL_V1_LAYER_TOP ? layers[LyrTop] : scene_layer);
	l->scene->node.data = l->popups->node.data = l;
	for (i = 0; blurradius && i < LENGTH(glasslayers); i++)
		if (layer_surface->namespace && !strcmp(layer_surface->namespace, glasslayers[i]))
			l->blur = createblur(l->scene);
	for (i = 0; l->blur && i < LENGTH(liveglasslayers); i++)
		if (!strcmp(layer_surface->namespace, liveglasslayers[i]))
			wlr_scene_blur_set_should_only_blur_bottom_layer(l->blur, 0);

	if (shadowblur && layer_surface->namespace && !strcmp(layer_surface->namespace, notelayer)) {
		l->shadow = wlr_scene_shadow_create(l->scene, 0, 0, noteradius, shadowblur,
				(float[4]){0, 0, 0, noteshadow});
		wlr_scene_node_lower_to_bottom(&l->shadow->node);
	}

	l->fade = layer_surface->namespace && !strcmp(layer_surface->namespace, fadelayer);
	l->wallpaper = layer_surface->namespace && !strcmp(layer_surface->namespace, "wallpaper");

	wl_list_insert(&l->mon->layers[layer_surface->pending.layer],&l->link);
	wlr_surface_send_enter(surface, layer_surface->output);
}

void
createlocksurface(struct wl_listener *listener, void *data)
{
	SessionLock *lock = wl_container_of(listener, lock, new_surface);
	struct wlr_session_lock_surface_v1 *lock_surface = data;
	Monitor *m = lock_surface->output->data;
	struct wlr_scene_tree *scene_tree = lock_surface->surface->data
			= wlr_scene_subsurface_tree_create(lock->scene, lock_surface->surface);
	m->lock_surface = lock_surface;

	wlr_scene_node_set_position(&scene_tree->node, m->m.x, m->m.y);
	wlr_session_lock_surface_v1_configure(lock_surface, m->m.width, m->m.height);

	LISTEN(&lock_surface->events.destroy, &m->destroy_lock_surface, destroylocksurface);
	LISTEN(&lock_surface->surface->events.commit, &m->commit_lock_surface, commitlocksurface);

	if (m == selmon)
		client_notify_enter(lock_surface->surface, wlr_seat_get_keyboard(seat));
}

void
createmon(struct wl_listener *listener, void *data)
{
	/* This event is raised by the backend when a new output (aka a display or
	 * monitor) becomes available. */
	struct wlr_output *wlr_output = data;
	const MonitorRule *r;
	size_t i;
	struct wlr_output_state state;
	Monitor *m;

	if (!wlr_output_init_render(wlr_output, alloc, drw))
		return;

	m = wlr_output->data = ecalloc(1, sizeof(*m));
	m->wlr_output = wlr_output;

	wl_list_init(&m->dwl_ipc_outputs);

	for (i = 0; i < LENGTH(m->layers); i++)
		wl_list_init(&m->layers[i]);

	wlr_output_state_init(&state);
	/* Initialize monitor state using configured rules */
	m->tagset[0] = m->tagset[1] = 1;
	m->bar = m->barto = 1;
	for (r = monrules; r < END(monrules); r++) {
		if (!r->name || strstr(wlr_output->name, r->name)) {
			m->m.x = r->x;
			m->m.y = r->y;
			m->mfact = r->mfact;
			m->nmaster = r->nmaster;
			m->lt[0] = r->lt;
			taginit(m);
			strncpy(m->ltsymbol, m->lt[m->sellt]->symbol, LENGTH(m->ltsymbol));
			wlr_output_state_set_scale(&state, r->scale);
			wlr_output_state_set_transform(&state, r->rr);
			break;
		}
	}

	/* The mode is a tuple of (width, height, refresh rate), and each
	 * monitor supports only a specific set of modes. We just pick the
	 * monitor's preferred mode; a more sophisticated compositor would let
	 * the user configure it. */
	/* Set up event listeners */
	m->donetimer = wl_event_loop_add_timer(event_loop, framedonetimer, m);
	m->docktimer = wl_event_loop_add_timer(event_loop, docktimer, m);
	m->latetimer = wl_event_loop_add_timer(event_loop, lateframe, m);
	m->blurtimer = wl_event_loop_add_timer(event_loop, blurtimer, m);
	LISTEN(&wlr_output->events.frame, &m->frame, rendermon);
	LISTEN(&wlr_output->events.destroy, &m->destroy, cleanupmon);
	LISTEN(&wlr_output->events.request_state, &m->request_state, requestmonstate);

	/* Some monitors disconnect when they are turned off and reconnect shortly
	 * after, so keep outputs that were turned off disabled. */
	if (!monoff(wlr_output)) {
		if (!(state.committed & WLR_OUTPUT_STATE_MODE))
			wlr_output_state_set_mode(&state, wlr_output_preferred_mode(wlr_output));
		wlr_output_state_set_enabled(&state, 1);
	}
	wlr_output_commit_state(wlr_output, &state);
	wlr_output_state_finish(&state);

	wl_list_insert(&mons, &m->link);
	printstatus();

	/* updatemons() will resize and set correct position */
	m->wallblur = wlr_scene_optimized_blur_create(&scene->tree, 0, 0);
	wlr_scene_node_place_above(&m->wallblur->node, &layers[LyrBg]->node);

	/* Adds this to the output layout in the order it was configured.
	 *
	 * The output layout utility automatically adds a wl_output global to the
	 * display, which Wayland clients can see to find out information about the
	 * output (such as DPI, scale factor, manufacturer, etc).
	 */
	m->scene_output = wlr_scene_output_create(scene, wlr_output);

	if (!wlr_output->enabled) {
		updatemons(NULL, NULL);
		return;
	}

	if (m->m.x == -1 && m->m.y == -1)
		wlr_output_layout_add_auto(output_layout, wlr_output);
	else
		wlr_output_layout_add(output_layout, wlr_output, m->m.x, m->m.y);
}

void
createnotify(struct wl_listener *listener, void *data)
{
	/* This event is raised when a client creates a new toplevel (application window). */
	struct wlr_xdg_toplevel *toplevel = data;
	Client *c = NULL;

	/* Allocate a Client for this surface */
	c = toplevel->base->data = ecalloc(1, sizeof(*c));
	c->surface.xdg = toplevel->base;
	c->bw = borderpx;
	c->cfact = 1.0f;
	c->scratchkey = 0;

	LISTEN(&toplevel->base->surface->events.commit, &c->commit, commitnotify);
	LISTEN(&toplevel->base->surface->events.map, &c->map, mapnotify);
	LISTEN(&toplevel->base->surface->events.unmap, &c->unmap, unmapnotify);
	LISTEN(&toplevel->events.destroy, &c->destroy, destroynotify);
	LISTEN(&toplevel->events.request_fullscreen, &c->fullscreen, fullscreennotify);
	LISTEN(&toplevel->events.request_maximize, &c->maximize, maximizenotify);
	LISTEN(&toplevel->events.request_minimize, &c->minimize, minimizenotify);
	LISTEN(&toplevel->events.request_move, &c->move, requestmove);
	LISTEN(&toplevel->events.set_title, &c->set_title, updatetitle);
}

void
createpointer(struct wlr_pointer *pointer)
{
	struct libinput_device *device;
	if (wlr_input_device_is_libinput(&pointer->base)
			&& (device = wlr_libinput_get_device_handle(&pointer->base))) {

		if (libinput_device_config_tap_get_finger_count(device)) {
			libinput_device_config_tap_set_enabled(device, tap_to_click);
			libinput_device_config_tap_set_drag_enabled(device, tap_and_drag);
			libinput_device_config_tap_set_drag_lock_enabled(device, drag_lock);
			libinput_device_config_tap_set_button_map(device, button_map);
		}

		if (libinput_device_config_scroll_has_natural_scroll(device))
			libinput_device_config_scroll_set_natural_scroll_enabled(device, natural_scrolling);

		if (libinput_device_config_dwt_is_available(device))
			libinput_device_config_dwt_set_enabled(device, disable_while_typing);

		if (libinput_device_config_left_handed_is_available(device))
			libinput_device_config_left_handed_set(device, left_handed);

		if (libinput_device_config_middle_emulation_is_available(device))
			libinput_device_config_middle_emulation_set_enabled(device, middle_button_emulation);

		if (libinput_device_config_scroll_get_methods(device) != LIBINPUT_CONFIG_SCROLL_NO_SCROLL)
			libinput_device_config_scroll_set_method(device, scroll_method);

		if (libinput_device_config_click_get_methods(device) != LIBINPUT_CONFIG_CLICK_METHOD_NONE)
			libinput_device_config_click_set_method(device, click_method);

		if (libinput_device_config_send_events_get_modes(device))
			libinput_device_config_send_events_set_mode(device, send_events_mode);

		if (libinput_device_config_accel_is_available(device)) {
			libinput_device_config_accel_set_profile(device, accel_profile);
			libinput_device_config_accel_set_speed(device, accel_speed);
		}
	}

	wlr_cursor_attach_input_device(cursor, &pointer->base);
	/* OpenTabletDriver's Absolute Mode is a mouse that jumps to places */
	if (pointer->base.name && !strcmp(pointer->base.name, "OpenTabletDriver Virtual Tablet"))
		penadd(&pointer->base);
}

void
createpointerconstraint(struct wl_listener *listener, void *data)
{
	PointerConstraint *pointer_constraint = ecalloc(1, sizeof(*pointer_constraint));
	pointer_constraint->constraint = data;
	LISTEN(&pointer_constraint->constraint->events.destroy,
			&pointer_constraint->destroy, destroypointerconstraint);
}

void
createpopup(struct wl_listener *listener, void *data)
{
	/* This event is raised when a client (either xdg-shell or layer-shell)
	 * creates a new popup. */
	struct wlr_xdg_popup *popup = data;
	Popup *p = ecalloc(1, sizeof(*p));
	LISTEN(&popup->base->surface->events.commit, &p->commit, commitpopup);
	LISTEN(&popup->events.destroy, &p->destroy, destroypopup);
}

void
pengone(struct wl_listener *listener, void *data)
{
	Pen *p = wl_container_of(listener, p, destroy);
	wl_list_remove(&p->link);
	wl_list_remove(&p->destroy.link);
	free(p);
}

void
penplace(void)
{
	/* Graphics tablets reach all of the laptop's screen (penscreen) and no other one.
	 * Without that screen: all there are */
	struct wlr_output *o = NULL;
	Monitor *m;
	Pen *p;

	wl_list_for_each(m, &mons, link)
		if (!strncmp(m->wlr_output->name, penscreen, strlen(penscreen))
				&& wlr_output_layout_get(output_layout, m->wlr_output))
			o = m->wlr_output;
	wl_list_for_each(p, &pens, link)
		wlr_cursor_map_input_to_output(cursor, p->device, o);
}

void
penadd(struct wlr_input_device *device)
{
	Pen *p = ecalloc(1, sizeof(*p));
	p->device = device;
	wl_list_insert(&pens, &p->link);
	LISTEN(&device->events.destroy, &p->destroy, pengone);
	penplace();
}

void
createtablet(struct wlr_tablet *tablet)
{
	wlr_cursor_attach_input_device(cursor, &tablet->base);
	penadd(&tablet->base);
}

void
createtabletpad(struct wlr_tablet_pad *pad)
{
	/* Tablet pad buttons can be handled if needed, or left to libinput */
}

void
tablettoolaxis(struct wl_listener *listener, void *data)
{
	struct wlr_tablet_tool_axis_event *event = data;

	if ((event->updated_axes & (WLR_TABLET_TOOL_AXIS_X | WLR_TABLET_TOOL_AXIS_Y)) == 0)
		return;

	wlr_cursor_warp_absolute(cursor, &event->tablet->base, event->x, event->y);
	motionnotify(event->time_msec, NULL, 0, 0, 0, 0);
	wlr_seat_pointer_notify_frame(seat);
}

void
tablettooltip(struct wl_listener *listener, void *data)
{
	struct wlr_tablet_tool_tip_event *event = data;
	struct wlr_pointer_button_event btn_event = {
		.pointer = NULL,
		.time_msec = event->time_msec,
		.button = BTN_LEFT,
		.state = (event->state == WLR_TABLET_TOOL_TIP_DOWN)
			? WL_POINTER_BUTTON_STATE_PRESSED
			: WL_POINTER_BUTTON_STATE_RELEASED,
	};
	buttonpress(listener, &btn_event);
	wlr_seat_pointer_notify_frame(seat);
}

void
tablettoolbutton(struct wl_listener *listener, void *data)
{
	struct wlr_tablet_tool_button_event *event = data;
	uint32_t btn;
	struct wlr_pointer_button_event btn_event;

	if (event->button == BTN_STYLUS)
		btn = BTN_RIGHT;
	else if (event->button == BTN_STYLUS2)
		btn = BTN_MIDDLE;
	else
		btn = event->button;

	btn_event.pointer = NULL;
	btn_event.time_msec = event->time_msec;
	btn_event.button = btn;
	btn_event.state = (event->state == WLR_BUTTON_PRESSED)
		? WL_POINTER_BUTTON_STATE_PRESSED
		: WL_POINTER_BUTTON_STATE_RELEASED;

	buttonpress(listener, &btn_event);
	wlr_seat_pointer_notify_frame(seat);
}

void
tablettoolproximity(struct wl_listener *listener, void *data)
{
	struct wlr_tablet_tool_proximity_event *event = data;

	if (event->state == WLR_TABLET_TOOL_PROXIMITY_OUT)
		return;

	wlr_cursor_warp_absolute(cursor, &event->tablet->base, event->x, event->y);
	motionnotify(event->time_msec, NULL, 0, 0, 0, 0);
	wlr_seat_pointer_notify_frame(seat);
}


void
cursorconstrain(struct wlr_pointer_constraint_v1 *constraint)
{
	struct wlr_pointer_constraint_v1 *old = active_constraint;
	if (old == constraint)
		return;

	/* Set first: deactivating a oneshot constraint destroys it, and
	 * destroypointerconstraint() would warp the cursor back to its hint */
	active_constraint = constraint;
	if (old)
		wlr_pointer_constraint_v1_send_deactivated(old);
	if (constraint)
		wlr_pointer_constraint_v1_send_activated(constraint);
}

void
cursorframe(struct wl_listener *listener, void *data)
{
	/* This event is forwarded by the cursor when a pointer emits a frame
	 * event. Frame events are sent after regular pointer events to group
	 * multiple events together. For instance, two axis events may happen at the
	 * same time, in which case a frame event won't be sent in between. */
	/* Notify the client with pointer focus of the frame event. */
	wlr_seat_pointer_notify_frame(seat);
}

void
cursorwarptohint(void)
{
	Client *c = NULL;
	double sx = active_constraint->current.cursor_hint.x;
	double sy = active_constraint->current.cursor_hint.y;

	toplevel_from_wlr_surface(active_constraint->surface, &c, NULL);
	if (c && active_constraint->current.cursor_hint.enabled) {
		wlr_cursor_warp(cursor, NULL, sx + c->geom.x + c->bw, sy + c->geom.y + c->bw + c->th);
		wlr_seat_pointer_warp(active_constraint->seat, sx, sy);
	}
}

void
destroybackend(struct wl_listener *listener, void *data)
{
	/* wlroots destroys the backend itself when the session goes away (e.g.
	 * seatd stopped at shutdown), and asserts that its listeners are gone */
	wl_list_remove(&new_output.link);
	wl_list_init(&new_output.link);
	wl_list_remove(&new_input_device.link);
	wl_list_init(&new_input_device.link);
	wl_list_remove(&backend_destroy.link);
	wl_list_init(&backend_destroy.link);
	backend = NULL;
	quit(NULL);
}

void
destroydecoration(struct wl_listener *listener, void *data)
{
	Client *c = wl_container_of(listener, c, destroy_decoration);
	c->decoration = NULL;

	wl_list_remove(&c->destroy_decoration.link);
	wl_list_remove(&c->set_decoration_mode.link);
}

void
destroydrag(struct wl_listener *listener, void *data)
{
	Client *c = NULL;

	/* Focus enter isn't sent during drag, so the focus didn't follow the
	 * pointer: give it now to the client the drag ended on */
	if (sloppyfocus)
		xytonode(cursor->x, cursor->y, NULL, &c, NULL, NULL, NULL);
	focusclient(c && !client_is_unmanaged(c) ? c : focustop(selmon), NULL, 1);
	motionnotify(0, NULL, 0, 0, 0, 0);
	wl_list_remove(&listener->link);
}

void
destroyidleinhibitor(struct wl_listener *listener, void *data)
{
	/* `data` is the wlr_surface of the idle inhibitor being destroyed,
	 * at this point the idle inhibitor is still in the list of the manager */
	checkidleinhibitor(data);
	wl_list_remove(&listener->link);
	free(listener);
}

void
destroylayersurfacenotify(struct wl_listener *listener, void *data)
{
	LayerSurface *l = wl_container_of(listener, l, destroy);

	wl_list_remove(&l->link);
	wl_list_remove(&l->destroy.link);
	wl_list_remove(&l->unmap.link);
	wl_list_remove(&l->surface_commit.link);
	wlr_scene_node_destroy(&l->scene->node);
	wlr_scene_node_destroy(&l->popups->node);
	/* The wl_surface can outlive its role, e.g. with an idle inhibitor */
	l->layer_surface->surface->data = NULL;
	free(l);
}

void
destroylock(SessionLock *lock, int unlock)
{
	Monitor *m;

	wlr_seat_keyboard_notify_clear_focus(seat);
	wl_event_source_timer_update(locktimer, 0);
	lockfade = LockIdle;
	if ((locked = !unlock)) {
		wlr_scene_node_set_enabled(&locked_bg->node, 1);
		goto destroy;
	}

	unlockfade(lock);
	wlr_scene_node_set_enabled(&locked_bg->node, 0);
	/* The lock surfaces are destroyed after this: don't give them the pointer */
	wlr_scene_node_set_enabled(&lock->scene->node, 0);

	/* Give the keyboard back to a layer surface that wants it exclusively,
	 * which focusclient() then leaves it to */
	wl_list_for_each(m, &mons, link)
		arrangelayers(m);
	focusclient(focustop(selmon), NULL, 0);
	motionnotify(0, NULL, 0, 0, 0, 0);

destroy:
	wl_list_remove(&lock->new_surface.link);
	wl_list_remove(&lock->unlock.link);
	wl_list_remove(&lock->destroy.link);

	wlr_scene_node_destroy(&lock->scene->node);
	cur_lock = NULL;
	free(lock);
}

void
destroylocksurface(struct wl_listener *listener, void *data)
{
	Monitor *m = wl_container_of(listener, m, destroy_lock_surface);
	struct wlr_session_lock_surface_v1 *surface, *lock_surface = m->lock_surface;

	m->lock_surface = NULL;
	lock_surface->surface->data = NULL;
	wl_list_remove(&m->destroy_lock_surface.link);
	wl_list_remove(&m->commit_lock_surface.link);

	if (lock_surface->surface != seat->keyboard_state.focused_surface)
		return;

	if (!locked) {
		focusclient(focustop(selmon), NULL, 1);
		return;
	}

	/* The surface being destroyed is still in the list */
	if (cur_lock) {
		wl_list_for_each(surface, &cur_lock->surfaces, link) {
			if (surface != lock_surface) {
				client_notify_enter(surface->surface, wlr_seat_get_keyboard(seat));
				return;
			}
		}
	}
	wlr_seat_keyboard_clear_focus(seat);
}

void
destroynotify(struct wl_listener *listener, void *data)
{
	/* Called when the xdg_toplevel is destroyed. */
	Client *c = wl_container_of(listener, c, destroy);
	wl_list_remove(&c->destroy.link);
	wl_list_remove(&c->set_title.link);
	wl_list_remove(&c->fullscreen.link);
#ifdef XWAYLAND
	if (c->type != XDGShell) {
		wl_list_remove(&c->activate.link);
		wl_list_remove(&c->associate.link);
		wl_list_remove(&c->configure.link);
		wl_list_remove(&c->dissociate.link);
		wl_list_remove(&c->set_geometry.link);
		wl_list_remove(&c->set_hints.link);
	} else
#endif
	{
		wl_list_remove(&c->commit.link);
		wl_list_remove(&c->map.link);
		wl_list_remove(&c->unmap.link);
		wl_list_remove(&c->maximize.link);
		wl_list_remove(&c->minimize.link);
		wl_list_remove(&c->move.link);
		if (c->decoration) {
			wl_list_remove(&c->set_decoration_mode.link);
			wl_list_remove(&c->destroy_decoration.link);
		}
	}
	free(c);
}

void
destroypointerconstraint(struct wl_listener *listener, void *data)
{
	PointerConstraint *pointer_constraint = wl_container_of(listener, pointer_constraint, destroy);

	if (active_constraint == pointer_constraint->constraint) {
		cursorwarptohint();
		active_constraint = NULL;
	}

	wl_list_remove(&pointer_constraint->destroy.link);
	free(pointer_constraint);
}

void
destroypopup(struct wl_listener *listener, void *data)
{
	Popup *p = wl_container_of(listener, p, destroy);
	wl_list_remove(&p->commit.link);
	wl_list_remove(&p->destroy.link);
	free(p);
}

void
destroysessionlock(struct wl_listener *listener, void *data)
{
	SessionLock *lock = wl_container_of(listener, lock, destroy);
	destroylock(lock, 0);
}

void
destroykeyboardgroup(struct wl_listener *listener, void *data)
{
	KeyboardGroup *group = wl_container_of(listener, group, destroy);
	wl_event_source_remove(group->key_repeat_source);
	wl_list_remove(&group->key.link);
	wl_list_remove(&group->modifiers.link);
	wl_list_remove(&group->destroy.link);
	wlr_keyboard_group_destroy(group->wlr_group);
	free(group);
}

Monitor *
dirtomon(enum wlr_direction dir)
{
	struct wlr_output *next;
	if (!wlr_output_layout_get(output_layout, selmon->wlr_output))
		return selmon;
	if ((next = wlr_output_layout_adjacent_output(output_layout,
			dir, selmon->wlr_output, selmon->m.x, selmon->m.y)))
		return next->data;
	if ((next = wlr_output_layout_farthest_output(output_layout,
			dir ^ (WLR_DIRECTION_LEFT | WLR_DIRECTION_RIGHT |
					WLR_DIRECTION_UP | WLR_DIRECTION_DOWN),
			selmon->wlr_output, selmon->m.x, selmon->m.y)))
		return next->data;
	return selmon;
}

void
dwl_ipc_manager_bind(struct wl_client *client, void *data, uint32_t version, uint32_t id)
{
	struct wl_resource *manager_resource = wl_resource_create(client, &zdwl_ipc_manager_v2_interface, version, id);
	if (!manager_resource) {
		wl_client_post_no_memory(client);
		return;
	}
	wl_resource_set_implementation(manager_resource, &dwl_manager_implementation, NULL, dwl_ipc_manager_destroy);

	zdwl_ipc_manager_v2_send_tags(manager_resource, TAGCOUNT);

	for (unsigned int i = 0; i < LENGTH(layouts); i++)
		zdwl_ipc_manager_v2_send_layout(manager_resource, layouts[i].symbol);
}

void
dwl_ipc_manager_destroy(struct wl_resource *resource)
{
	/* No state to destroy */
}

void
dwl_ipc_manager_get_output(struct wl_client *client, struct wl_resource *resource, uint32_t id, struct wl_resource *output)
{
	DwlIpcOutput *ipc_output;
	struct wlr_output *o = wlr_output_from_resource(output);
	Monitor *monitor = o ? o->data : NULL;
	struct wl_resource *output_resource = wl_resource_create(client, &zdwl_ipc_output_v2_interface, wl_resource_get_version(resource), id);
	if (!output_resource)
		return;
	if (!monitor) { /* unplugged a moment ago */
		wl_resource_set_implementation(output_resource, &dwl_output_implementation, NULL, dwl_ipc_output_destroy);
		return;
	}

	ipc_output = ecalloc(1, sizeof(*ipc_output));
	ipc_output->resource = output_resource;
	ipc_output->mon = monitor;
	wl_resource_set_implementation(output_resource, &dwl_output_implementation, ipc_output, dwl_ipc_output_destroy);
	wl_list_insert(&monitor->dwl_ipc_outputs, &ipc_output->link);
	dwl_ipc_output_printstatus_to(ipc_output);
}

void
dwl_ipc_manager_release(struct wl_client *client, struct wl_resource *resource)
{
	wl_resource_destroy(resource);
}

static void
dwl_ipc_output_destroy(struct wl_resource *resource)
{
	DwlIpcOutput *ipc_output = wl_resource_get_user_data(resource);
	if (!ipc_output) /* its monitor is gone */
		return;
	wl_list_remove(&ipc_output->link);
	free(ipc_output);
}

void
dwl_ipc_output_printstatus(Monitor *monitor)
{
	DwlIpcOutput *ipc_output;
	wl_list_for_each(ipc_output, &monitor->dwl_ipc_outputs, link)
		dwl_ipc_output_printstatus_to(ipc_output);
}

void
dwl_ipc_output_printstatus_to(DwlIpcOutput *ipc_output)
{
	Monitor *monitor = ipc_output->mon;
	Client *c, *focused;
	int tagmask, state, numclients, is_focused_client, tag;
	const char *title, *appid;
	char disp_ltsymbol[32];
	focused = focustop(monitor);
	zdwl_ipc_output_v2_send_active(ipc_output->resource, monitor == selmon);

	for (tag = 0 ; tag < TAGCOUNT; tag++) {
		numclients = state = is_focused_client = 0;
		tagmask = 1 << tag;
		if ((tagmask & deskof(monitor->tagset[monitor->seltags])) != 0)
			state |= ZDWL_IPC_OUTPUT_V2_TAG_STATE_ACTIVE;

		wl_list_for_each(c, &clients, link) {
			if (c->mon != monitor)
				continue;
			if (!(c->tags & tagmask))
				continue;
			if (c == focused)
				is_focused_client = 1;
			if (c->isurgent)
				state |= ZDWL_IPC_OUTPUT_V2_TAG_STATE_URGENT;

			numclients++;
		}
		zdwl_ipc_output_v2_send_tag(ipc_output->resource, tag, state, numclients, is_focused_client);
	}
	title = focused ? client_get_title(focused) : "";
	appid = focused ? client_get_appid(focused) : "";

	if (focused && focused->isfloating && monitor->lt[monitor->sellt]->arrange) {
		snprintf(disp_ltsymbol, sizeof(disp_ltsymbol), "%s ~", monitor->ltsymbol);
	} else {
		snprintf(disp_ltsymbol, sizeof(disp_ltsymbol), "%s", monitor->ltsymbol);
	}

	zdwl_ipc_output_v2_send_layout(ipc_output->resource, monitor->lt[monitor->sellt] - layouts);
	zdwl_ipc_output_v2_send_title(ipc_output->resource, title);
	zdwl_ipc_output_v2_send_appid(ipc_output->resource, appid);
	zdwl_ipc_output_v2_send_layout_symbol(ipc_output->resource, disp_ltsymbol);
	if (wl_resource_get_version(ipc_output->resource) >= ZDWL_IPC_OUTPUT_V2_FULLSCREEN_SINCE_VERSION) {
		zdwl_ipc_output_v2_send_fullscreen(ipc_output->resource, !!spaceshown(monitor));
	}
	if (wl_resource_get_version(ipc_output->resource) >= ZDWL_IPC_OUTPUT_V2_FLOATING_SINCE_VERSION) {
		zdwl_ipc_output_v2_send_floating(ipc_output->resource, focused ? focused->isfloating : 0);
	}
	if (wl_resource_get_version(ipc_output->resource) >= ZDWL_IPC_OUTPUT_V2_FULLSCREEN_SINCE_VERSION) {
		zdwl_ipc_output_v2_send_focused_geometry(ipc_output->resource,
										   focused ? focused->geom.x : 0,
										   focused ? focused->geom.y : 0,
										   focused ? focused->geom.width : 0,
										   focused ? focused->geom.height : 0);
	}
	zdwl_ipc_output_v2_send_frame(ipc_output->resource);
}

void
dwl_ipc_output_set_client_tags(struct wl_client *client, struct wl_resource *resource, uint32_t and_tags, uint32_t xor_tags)
{
	DwlIpcOutput *ipc_output;
	Monitor *monitor;
	Client *selected_client;
	unsigned int newtags = 0;

	ipc_output = wl_resource_get_user_data(resource);
	if (!ipc_output)
		return;

	monitor = ipc_output->mon;
	selected_client = focustop(monitor);
	if (!selected_client)
		return;

	newtags = (selected_client->tags & and_tags) ^ xor_tags;
	if (!(newtags &= TAGMASK) || retag(selected_client, newtags))
		return;

	selected_client->tags = newtags;
	if (selmon == monitor)
		focusclient(focustop(monitor), NULL, 1);
	arrange(monitor);
	printstatus();
}

void
dwl_ipc_output_set_layout(struct wl_client *client, struct wl_resource *resource, uint32_t index)
{
	DwlIpcOutput *ipc_output;
	Monitor *monitor;

	ipc_output = wl_resource_get_user_data(resource);
	if (!ipc_output)
		return;

	monitor = ipc_output->mon;
	if (index >= LENGTH(layouts))
		return;
	if (index != monitor->lt[monitor->sellt] - layouts)
		monitor->sellt ^= 1;

	monitor->lt[monitor->sellt] = &layouts[index];
	arrange(monitor);
	printstatus();
}

void
dwl_ipc_output_set_tags(struct wl_client *client, struct wl_resource *resource, uint32_t tagmask, uint32_t toggle_tagset)
{
	DwlIpcOutput *ipc_output;
	Monitor *monitor;
	unsigned int newtags = tagmask & TAGMASK;
	uint32_t old;
	int right;

	ipc_output = wl_resource_get_user_data(resource);
	if (!ipc_output)
		return;
	monitor = ipc_output->mon;

	if (!newtags || newtags == monitor->tagset[monitor->seltags])
		return;
	old = monitor->tagset[monitor->seltags];
	right = spaceorder(newtags) > spaceorder(old);
	missionside(monitor, right);
	if (toggle_tagset)
		monitor->seltags ^= 1;

	monitor->tagset[monitor->seltags] = newtags;
	tagsync(monitor);
	if (selmon == monitor)
		focusclient(focustop(monitor), NULL, 1);
	arrange(monitor);
	slideview(monitor, old, right); /* clicks in the bar slide like the keys do */
	printstatus();
}

void
dwl_ipc_output_release(struct wl_client *client, struct wl_resource *resource)
{
	wl_resource_destroy(resource);
}

void
focusclient(Client *c, LayerSurface *l, int lift)
{
	struct wlr_surface *surface, *old = seat->keyboard_state.focused_surface;
	int unused_lx, unused_ly, old_client_type;
	Client *old_c = NULL;
	LayerSurface *old_l = NULL;

	if (locked)
		return;

	/* Raise client in stacking order if requested */
	if (c && lift) {
		wlr_scene_node_raise_to_top(&c->scene->node);
		spaceraise(c);
	}

	if (c && client_surface(c) == old)
		return;

	if ((old_client_type = toplevel_from_wlr_surface(old, &old_c, &old_l)) == XDGShell) {
		struct wlr_xdg_popup *popup, *tmp;
		wl_list_for_each_safe(popup, tmp, &old_c->surface.xdg->popups, link)
			wlr_xdg_popup_destroy(popup);
	}

	/* Put the new client atop the focus stack and select its monitor */
	if (c && !client_is_unmanaged(c)) {
		wl_list_remove(&c->flink);
		wl_list_insert(&fstack, &c->flink);
		selmon = c->mon;
		c->isurgent = 0;

		/* Don't change border color if there is an exclusive focus or we are
		 * handling a drag operation */
		if (!(old_l && old_l->layer_surface->current.keyboard_interactive == ZWLR_LAYER_SURFACE_V1_KEYBOARD_INTERACTIVITY_EXCLUSIVE)
				&& !seat->drag)
			client_set_border_color(c, focuscolor);
	}

	/* If an overlay is focused, don't focus or activate the client,
	 * but only update its position in fstack to render its border with focuscolor
	 * and focus it after the overlay is closed. */
	if (!l && old && (!c || client_surface(c) != old)
			&& old_client_type == LayerShell && wlr_scene_node_coords(
				&old_l->scene->node, &unused_lx, &unused_ly)
			&& old_l->layer_surface->current.layer >= ZWLR_LAYER_SHELL_V1_LAYER_TOP
			&& old_l->layer_surface->current.keyboard_interactive == ZWLR_LAYER_SURFACE_V1_KEYBOARD_INTERACTIVITY_EXCLUSIVE)
		return;

	if (focused_client && focused_client != c && !(c && client_is_unmanaged(c))) {
		struct wlr_surface *s = client_surface(focused_client);
		if (c)
			client_set_border_color(focused_client, bordercolor);
		if (s && s->mapped)
			client_activate_surface(s, 0);
		focused_client = NULL;
	}
	printstatus();

	if (!c && !l) {
		/* With no client, all we have left is to clear focus */
		input_method_relay_set_focus(input_method_relay, NULL);
		wlr_seat_keyboard_notify_clear_focus(seat);
		return;
	}

	surface = c ? client_surface(c) : l->layer_surface->surface;
	input_method_relay_set_focus(input_method_relay, surface);
	client_notify_enter(surface, wlr_seat_get_keyboard(seat));

	if (l)
		return;

	client_activate_surface(surface, 1);
	motionnotify(0, NULL, 0, 0, 0, 0);

	if (!client_is_unmanaged(c))
		focused_client = c;
}

void
focusmon(const Arg *arg)
{
	int i = 0, nmons = wl_list_length(&mons);
	if (!selmon)
		return;
	if (nmons) {
		do /* don't switch to disabled mons */
			selmon = dirtomon(arg->i);
		while (!selmon->wlr_output->enabled && i++ < nmons);
	}
	focusclient(focustop(selmon), NULL, 1);
}

void
focusstack(const Arg *arg)
{
	/* Focus the next or previous client (in tiling order) on selmon */
	Client *c, *sel = focustop(selmon);
	if (!sel || (sel->isfullscreen && !client_has_children(sel)))
		return;
	if (arg->i > 0) {
		wl_list_for_each(c, &sel->link, link) {
			if (&c->link == &clients)
				continue; /* wrap past the sentinel node */
			if (VISIBLEON(c, selmon))
				break; /* found it */
		}
	} else {
		wl_list_for_each_reverse(c, &sel->link, link) {
			if (&c->link == &clients)
				continue; /* wrap past the sentinel node */
			if (VISIBLEON(c, selmon))
				break; /* found it */
		}
	}
	/* If only one client is visible on selmon, then c == sel */
	focusclient(c, NULL, 1);
}

/* We probably should change the name of this: it sounds like it
 * will focus the topmost client of this mon, when actually will
 * only return that client */
Client *
focustop(Monitor *m)
{
	/* Not the full screen window first, as upstream does: all that shares its
	 * space (dialogs, scratchpads, satty) lies above it */
	Client *c;
	wl_list_for_each(c, &fstack, flink) {
		if (VISIBLEON(c, m))
			return c;
	}
	return NULL;
}

void
forgetoffmons(void)
{
	/* Forget the outputs that were unplugged while off, or they would stay
	 * off when plugged in again */
	char **name, **kept = offmons.data;
	Monitor *m;

	wl_array_for_each(name, &offmons) {
		wl_list_for_each(m, &mons, link)
			if (!strcmp(*name, m->wlr_output->name))
				break;
		if (&m->link != &mons)
			*kept++ = *name;
		else
			free(*name);
	}
	offmons.size = (char *)kept - (char *)offmons.data;
}

void
fullscreennotify(struct wl_listener *listener, void *data)
{
	Client *c = wl_container_of(listener, c, fullscreen);
	setfullscreen(c, client_wants_fullscreen(c));
}

void
gpureset(struct wl_listener *listener, void *data)
{
	struct wlr_renderer *old_drw = drw;
	struct wlr_allocator *old_alloc = alloc;
	struct Monitor *m;
	if (!(drw = fx_renderer_create(backend)))
		die("couldn't recreate renderer");

	if (!(alloc = wlr_allocator_autocreate(backend, drw)))
		die("couldn't recreate allocator");

	wl_list_remove(&gpu_reset.link);
	wl_signal_add(&drw->events.lost, &gpu_reset);

	wlr_compositor_set_renderer(compositor, drw);

	wl_list_for_each(m, &mons, link) {
		wlr_output_init_render(m->wlr_output, alloc, drw);
	}

	wlr_allocator_destroy(old_alloc);
	wlr_renderer_destroy(old_drw);
}

void
handlesig(int signo)
{
	if (signo == SIGCHLD)
		while (waitpid(-1, NULL, WNOHANG) > 0);
	else if (signo == SIGINT || signo == SIGTERM)
		quit(NULL);
}

void
incnmaster(const Arg *arg)
{
	if (!arg || !selmon)
		return;
	selmon->nmaster = MAX(selmon->nmaster + arg->i, 0);
	arrange(selmon);
}

void
inputdevice(struct wl_listener *listener, void *data)
{
	/* This event is raised by the backend when a new input device becomes
	 * available. */
	struct wlr_input_device *device = data;
	uint32_t caps;

	switch (device->type) {
	case WLR_INPUT_DEVICE_KEYBOARD:
		createkeyboard(wlr_keyboard_from_input_device(device));
		break;
	case WLR_INPUT_DEVICE_POINTER:
		createpointer(wlr_pointer_from_input_device(device));
		break;
	case WLR_INPUT_DEVICE_TABLET:
		createtablet(wlr_tablet_from_input_device(device));
		break;
	case WLR_INPUT_DEVICE_TABLET_PAD:
		createtabletpad(wlr_tablet_pad_from_input_device(device));
		break;
	default:
		/* TODO handle other input device types */
		break;
	}

	/* We need to let the wlr_seat know what our capabilities are, which is
	 * communiciated to the client. In dwl we always have a cursor, even if
	 * there are no pointer devices, so we always include that capability. */
	/* TODO do we actually require a cursor? */
	caps = WL_SEAT_CAPABILITY_POINTER;
	if (!wl_list_empty(&kb_group->wlr_group->devices))
		caps |= WL_SEAT_CAPABILITY_KEYBOARD;
	wlr_seat_set_capabilities(seat, caps);
}

const Key *
keybinding(uint32_t mods, xkb_keysym_t sym)
{
	/*
	 * Here we handle compositor keybindings. This is when the compositor is
	 * processing keys, rather than passing them on to the client for its own
	 * processing.
	 */
	const Key *k;
	if (locked && !lockedkey(mods, sym))
		return NULL;
	for (k = keys; k < END(keys); k++) {
		if (CLEANMASK(mods) == CLEANMASK(k->mod) && sym == k->keysym && k->func)
			return k;
	}
	return NULL;
}

void
keypress(struct wl_listener *listener, void *data)
{
	/* This event is raised when a key is pressed or released. */
	KeyboardGroup *group = wl_container_of(listener, group, key);
	struct wlr_keyboard_key_event *event = data;

	/* Translate libinput keycode -> xkbcommon */
	uint32_t keycode = event->keycode + 8;
	struct wlr_keyboard *kb = &group->wlr_group->keyboard;
	xkb_layout_index_t layout = xkb_state_key_get_layout(kb->xkb_state, keycode);
	int handled = 0;

	// Get the keysyms for level 0 (normal) and level 1 (shifted)
	// Only one keysym for each level:
	// multiple keysyms per keycode don't really exist in the real world
	for (int i = 0; i < 2; i++)
		group->keysyms[i] = keymap_get_one_sym_by_level(kb->keymap, keycode, layout, i);
	group->mods = wlr_keyboard_get_modifiers(&group->wlr_group->keyboard);

	wlr_idle_notifier_v1_notify_activity(idle_notifier, seat);

	/* On _press_ attempt to process a compositor keybinding. While locked,
	 * keybinding() only knows the volume, brightness and media keys. */
	if (event->state == WL_KEYBOARD_KEY_STATE_PRESSED) {
		if (!locked && missionkeys() && !CLEANMASK(group->mods) && missionkey(group->keysyms[0])) {
			consumed[event->keycode] = 1;
			wl_event_source_timer_update(group->key_repeat_source, 0);
			return;
		}
		for (int i = 0; i < 2; i++) {
			const Key *key = keybinding(group->mods, group->keysyms[i]);
			if (key) {
				if (event->keycode < LENGTH(consumed))
					consumed[event->keycode] = 1;
				key->func(&key->arg);
				handled = 1;
				break;
			}
		}
		/* Fallback: if layout != 0 and key was not handled, check layout 0 (e.g. latin layout for shortcuts) */
		if (!handled && layout != 0) {
			for (int i = 0; i < 2; i++) {
				xkb_keysym_t sym0 = keymap_get_one_sym_by_level(kb->keymap, keycode, 0, i);
				const Key *key = keybinding(group->mods, sym0);
				if (key) {
					consumed[event->keycode] = 1;
					key->func(&key->arg);
					handled = 1;
					break;
				}
			}
		}
	}

	/* the overview keeps what is typed away from the hidden windows */
	if (!handled && event->state == WL_KEYBOARD_KEY_STATE_PRESSED && missionkeys())
		consumed[event->keycode] = 1;

	if (handled && group->wlr_group->keyboard.repeat_info.delay > 0)
		wl_event_source_timer_update(group->key_repeat_source,
				group->wlr_group->keyboard.repeat_info.delay);
	else
		wl_event_source_timer_update(group->key_repeat_source, 0);

	if (handled)
		return;

	if (event->keycode < LENGTH(consumed) && consumed[event->keycode]) {
		if (event->state == WL_KEYBOARD_KEY_STATE_RELEASED)
			consumed[event->keycode] = 0;
		return; /* Don't pass to the client the release event of a handled key-press */
	}

	if (input_method_keyboard_grab_forward_key(group, event))
		return;
	wlr_seat_set_keyboard(seat, &group->wlr_group->keyboard);
	/* Pass unhandled keycodes along to the client. */
	wlr_seat_keyboard_notify_key(seat, event->time_msec,
			event->keycode, event->state);
}

void
keypressmod(struct wl_listener *listener, void *data)
{
	/* This event is raised when a modifier key, such as shift or alt, is
	 * pressed. We simply communicate this to the client. */
	KeyboardGroup *group = wl_container_of(listener, group, modifiers);
	struct wlr_keyboard *kb;

	if (input_method_keyboard_grab_forward_modifiers(group))
		return;

	wlr_seat_set_keyboard(seat, &group->wlr_group->keyboard);
	/* Send modifiers to the client. */
	wlr_seat_keyboard_notify_modifiers(seat,
			&group->wlr_group->keyboard.modifiers);

	/* Update current keyboard layout cache for statusbar */
	kb = &group->wlr_group->keyboard;
	if (kb && kb->xkb_state && kb->keymap) {
		xkb_layout_index_t active_layout = xkb_state_serialize_layout(kb->xkb_state, XKB_STATE_LAYOUT_EFFECTIVE);
		const char *name = xkb_keymap_layout_get_name(kb->keymap, active_layout);
		static int last = -1;
		int cur = (name && strstr(name, "Arabic")) ? 1 : 0;
		if (cur != last) {
			FILE *fp = fopen("/home/tofix/.cache/current_kb_layout", "w");
			last = cur;
			if (fp) {
				fprintf(fp, cur ? "ara\n" : "us\n");
				fclose(fp);
			}
			{
				static const char *refresh[] = {"pkill", "-RTMIN+8", "-x", "waybar", NULL};
				Arg a = {.v = refresh};
				spawn(&a);
			}
		}
	}
}

int
keyrepeat(void *data)
{
	KeyboardGroup *group = data;
	/* a vt switch takes the keyboard mid-press and the release never arrives */
	if (group->wlr_group->keyboard.repeat_info.rate <= 0
			|| (session && !session->active))
		return 0;

	wl_event_source_timer_update(group->key_repeat_source,
			1000 / group->wlr_group->keyboard.repeat_info.rate);

	for (int i = 0; i < 2; i++) {
		const Key *key = keybinding(group->mods, group->keysyms[i]);
		if (key) {
			key->func(&key->arg);
			return 0;
		}
	}

	return 0;
}

void
killclient(const Arg *arg)
{
	Client *sel = focustop(selmon);
	if (sel)
		client_send_close(sel);
}

void
locksession(struct wl_listener *listener, void *data)
{
	struct wlr_session_lock_v1 *session_lock = data;
	SessionLock *lock;
	int again = locked; /* the last lock screen died: no look at the desktop */
	missionkill();
	if (cur_lock) {
		wlr_session_lock_v1_destroy(session_lock);
		return;
	}
	lock = session_lock->data = ecalloc(1, sizeof(*lock));
	/* The keyboard grab of a popup or of a drag would keep the focus from
	 * changing, and focusclient() leaves it to a layer surface that has it
	 * exclusively */
	wlr_seat_keyboard_end_grab(seat);
	focusclient(NULL, NULL, 0);
	input_method_relay_set_focus(input_method_relay, NULL);
	wlr_seat_keyboard_notify_clear_focus(seat);

	lock->scene = wlr_scene_tree_create(layers[LyrBlock]);
	cur_lock = lock->lock = session_lock;
	locked = 1;

	/* Cancel any interactive move/resize and take the pointer focus away
	 * from the clients below the lock screen */
	cursor_mode = CurNormal;
	grabc = NULL;
	titlepress = NULL;
	motionnotify(0, NULL, 0, 0, 0, 0);

	LISTEN(&session_lock->events.new_surface, &lock->new_surface, createlocksurface);
	LISTEN(&session_lock->events.destroy, &lock->destroy, destroysessionlock);
	LISTEN(&session_lock->events.unlock, &lock->unlock, unlocksession);

	lockbegin(!again);
}

void
mapnotify(struct wl_listener *listener, void *data)
{
	/* Called when the surface is mapped, or ready to display on-screen. */
	Client *p = NULL;
	Client *c = wl_container_of(listener, c, map);

	struct wlr_ext_foreign_toplevel_handle_v1_state foreign_toplevel_state = {
		.app_id = client_get_appid(c),
		.title = client_get_title(c),
	};

	/* Create scene tree for this client and its border */
	c->scene = client_surface(c)->data = wlr_scene_tree_create(layers[LyrTile]);
	/* Enabled later by a call to arrange() */
	wlr_scene_node_set_enabled(&c->scene->node, client_is_unmanaged(c));
	c->scene_surface = c->type == XDGShell
			? wlr_scene_xdg_surface_create(c->scene, c->surface.xdg)
			: wlr_scene_subsurface_tree_create(c->scene, client_surface(c));
	c->scene->node.data = c->scene_surface->node.data = c;

	client_get_geometry(c, &c->geom);

	/* Handle unmanaged clients first so we can return prior create borders */
	if (client_is_unmanaged(c)) {
		/* Unmanaged clients always are floating */
		wlr_scene_node_reparent(&c->scene->node, layers[LyrUnmanaged]);
		wlr_scene_node_set_position(&c->scene->node, c->geom.x, c->geom.y);
		if (client_wants_focus(c))
			focusclient(c, NULL, 1);
		return;
	}

	c->bcolor = c->isurgent ? urgentcolor : bordercolor;
	c->border = wlr_scene_rect_create(c->scene, 0, 0, c->bcolor);
	c->border->node.data = c;
	c->shadow = wlr_scene_shadow_create(c->scene, 0, 0, cornerradius,
			shadowblur, shadowcolor);
	wlr_scene_node_set_enabled(&c->shadow->node, 0);
	c->back = wlr_scene_rect_create(c->scene, 0, 0, fullscreen_bg);
	wlr_scene_node_set_enabled(&c->back->node, 0);
	/* keep both under the window contents */
	c->blur = createblur(c->scene);
	wlr_scene_node_lower_to_bottom(&c->back->node);
	wlr_scene_node_lower_to_bottom(&c->border->node);
	wlr_scene_node_lower_to_bottom(&c->shadow->node);

	titlecreate(c);
	c->popups = wlr_scene_tree_create(c->scene); /* above the title bar */

	/* Initialize client geometry with room for border and title bar */
	c->ownbar = titleown(c);
	c->th = titleheight(c);
	c->geom.width += 2 * c->bw;
	c->geom.height += 2 * c->bw + (c->isfullscreen && !c->ownbar ? titlepx : c->th);
	/* X11 clients set the fullscreen state before mapping, with no request */
	if (client_is_x11(c))
		c->isfullscreen = client_wants_fullscreen(c);

	/* Insert this client into client lists. */
	if (clients.prev)
		wl_list_insert(clients.prev, &c->link);
	else
		wl_list_insert(&clients, &c->link);
	wl_list_insert(&fstack, &c->flink);

	c->foreign_toplevel_handle = wlr_ext_foreign_toplevel_handle_v1_create(
			foreign_toplevel_list, &foreign_toplevel_state);
	c->foreign_toplevel_handle->data = c;
	dockadd(c);
	c->image_capture_scene = wlr_scene_create();
	c->image_capture_scene->restack_xwayland_surfaces = 0;
	c->image_capture_tree = c->type == XDGShell
			? wlr_scene_xdg_surface_create(&c->image_capture_scene->tree, c->surface.xdg)
			: wlr_scene_subsurface_tree_create(&c->image_capture_scene->tree, client_surface(c));


	/* Set initial monitor, tags, floating status, and focus:
	 * we always consider floating, clients that have parent and thus
	 * we set the same tags and monitor as its parent.
	 * If there is no parent, apply rules */
	if ((p = client_get_parent(c))) {
		c->isfloating = 1;
		/* An unmanaged parent has no monitor */
		setmon(c, p->mon ? p->mon : selmon, p->tags);
	} else {
		applyrules(c);
	}
	/* alwayscenter, in the floating layout too. A window that starts full screen
	 * gets this place once it leaves full screen */
	if (c->mon && (c->isfloating || !layoutof(c)->arrange)) {
		struct wlr_box *g = c->isfullscreen ? &c->prev : &c->geom;
		if (g->width > c->mon->w.width * 4 / 5 && g->height > c->mon->w.height * 4 / 5) {
			g->width = (int)(c->mon->w.width * floatw);
			g->height = (int)(c->mon->w.height * floath);
		}
		g->x = c->mon->w.x + (c->mon->w.width - g->width) / 2;
		g->y = c->mon->w.y + (c->mon->w.height - g->height) / 2;
		c->iscentered = 1;
		/* popups of the bar hang under its right end */
		if (client_get_instance(c) && !strcmp(client_get_instance(c), "barpop")) {
			g->x = c->mon->w.x + c->mon->w.width - g->width - 8;
			g->y = c->mon->w.y + 6;
		}
		if (!c->isfullscreen)
			resize(c, c->geom, 0);
	}
	animopen(c);
	printstatus();
	if (!client_is_unmanaged(c))
		missionclose(NULL); /* started from the Dock: go and see it */
}

void
maximizenotify(struct wl_listener *listener, void *data)
{
	/* This event is raised when a client would like to maximize itself,
	 * typically because the user clicked on the maximize button on
	 * client-side decorations. dwl doesn't support maximization, but
	 * to conform to xdg-shell protocol we still must send a configure.
	 * wlr_xdg_surface_schedule_configure() is used to send an empty reply. */
	Client *c = wl_container_of(listener, c, maximize);
	/* the green button of windows with their own title bar */
	if (c->ownbar && client_surface(c)->mapped && !c->minimized && !c->isfullscreen
			&& c->surface.xdg->toplevel->requested.maximized)
		setfullscreen(c, 1);
	/* always answer, now that dwl says it can maximize */
	if (c->surface.xdg->initialized)
		wlr_xdg_surface_schedule_configure(c->surface.xdg);
}

void
minimizenotify(struct wl_listener *listener, void *data)
{
	/* the yellow button of windows with their own title bar */
	Client *c = wl_container_of(listener, c, minimize);
	if (c->ownbar && client_surface(c)->mapped && !c->minimized
			&& c->surface.xdg->toplevel->requested.minimized)
		minimize(c);
}

void
monocle(Monitor *m)
{
	Client *c;
	int gap, n = 0;

	wl_list_for_each(c, &clients, link)
		if (VISIBLEON(c, m) && !c->isfloating && !c->isfullscreen)
			n++;
	gap = n == 1 ? onegappx : gappx;

	wl_list_for_each(c, &clients, link) {
		if (!VISIBLEON(c, m) || c->isfloating || c->isfullscreen)
			continue;
		resize(c, (struct wlr_box){.x = m->w.x + gap, .y = m->w.y + gap,
			.width = m->w.width - 2 * gap, .height = m->w.height - 2 * gap}, 0);
	}
	if (n)
		snprintf(m->ltsymbol, LENGTH(m->ltsymbol), "[%d]", n);
	if ((c = focustop(m)))
		wlr_scene_node_raise_to_top(&c->scene->node);
}

void
motionabsolute(struct wl_listener *listener, void *data)
{
	/* This event is forwarded by the cursor when a pointer emits an _absolute_
	 * motion event, from 0..1 on each axis. This happens, for example, when
	 * wlroots is running under a Wayland window rather than KMS+DRM, and you
	 * move the mouse over the window. You could enter the window from any edge,
	 * so we have to warp the mouse there. Also, some hardware emits these events. */
	struct wlr_pointer_motion_absolute_event *event = data;
	double lx, ly, dx, dy;

	if (!event->time_msec) /* this is 0 with virtual pointers */
		wlr_cursor_warp_absolute(cursor, &event->pointer->base, event->x, event->y);

	wlr_cursor_absolute_to_layout_coords(cursor, &event->pointer->base, event->x, event->y, &lx, &ly);
	dx = lx - cursor->x;
	dy = ly - cursor->y;
	motionnotify(event->time_msec, &event->pointer->base, dx, dy, dx, dy);
}

char **
monoff(struct wlr_output *wlr_output)
{
	char **name;
	wl_array_for_each(name, &offmons) {
		if (!strcmp(*name, wlr_output->name))
			return name;
	}
	return NULL;
}

void
monenter(void)
{
	/* The pointer went to another monitor: that one gets the shortcuts, the
	 * launcher and the Dock, and its top window the keyboard. Only at the
	 * crossing, so focusmon() keeps what it chose while the pointer rests. */
	static Monitor *at;
	Monitor *m = xytomon(cursor->x, cursor->y);

	if (!m || m == at || locked || missionon || seat->drag
			|| active_constraint || cursor_mode != CurNormal)
		return;
	at = m;
	if (m == selmon)
		return;
	selmon = m;
	focusclient(focustop(m), NULL, 0);
	printstatus();
}

void
motionnotify(uint32_t time, struct wlr_input_device *device, double dx, double dy,
		double dx_unaccel, double dy_unaccel)
{
	int nx, ny;
	uint32_t edges;
	double sx = 0, sy = 0, sx_confined, sy_confined;
	Client *c = NULL, *w = NULL;
	LayerSurface *l = NULL, *focusedl = NULL;
	struct wlr_surface *surface = NULL;

	/* time is 0 in internal calls meant to restore pointer focus. */
	if (time) {
		wlr_relative_pointer_manager_v1_send_relative_motion(
				relative_pointer_mgr, seat, (uint64_t)time * 1000,
				dx, dy, dx_unaccel, dy_unaccel);

		/* Only the constraint of the surface with the pointer is active */
		cursorconstrain(wlr_pointer_constraints_v1_constraint_for_surface(
				pointer_constraints, seat->pointer_state.focused_surface, seat));

		if (active_constraint && cursor_mode != CurResize && cursor_mode != CurMove) {
			toplevel_from_wlr_surface(active_constraint->surface, &c, NULL);
			if (c && active_constraint->surface == seat->pointer_state.focused_surface) {
				sx = cursor->x - c->geom.x - c->bw;
				sy = cursor->y - c->geom.y - c->bw - c->th;
				if (wlr_region_confine(&active_constraint->region, sx, sy,
						sx + dx, sy + dy, &sx_confined, &sy_confined)) {
					dx = sx_confined - sx;
					dy = sy_confined - sy;
				}

				if (active_constraint->type == WLR_POINTER_CONSTRAINT_V1_LOCKED)
					return;
			}
		}

		edgehold(time, &dx, &dy);
		wlr_cursor_move(cursor, device, dx, dy);
		spaceedge(); /* bar or Dock may come above the window */
		missionmotion();
		wlr_idle_notifier_v1_notify_activity(idle_notifier, seat);

		/* Update selmon (even while dragging a window) */
		if (sloppyfocus)
			selmon = xytomon(cursor->x, cursor->y);
		else if (monfollow)
			monenter();
	}

	/* Update drag icon's position */
	wlr_scene_node_set_position(&drag_icon->node, (int)round(cursor->x), (int)round(cursor->y));

	/* If we are currently grabbing the mouse, handle and return */
	if (cursor_mode == CurMove) {
		if (!selmon)
			return;
		/* Move the grabbed client to the new position. */
		nx = (int)round(cursor->x) - grabcx;
		ny = (int)round(cursor->y) - grabcy;
		if (abs(selmon->w.x - nx) < (int)snap)
			nx = selmon->w.x;
		else if (abs((selmon->w.x + selmon->w.width) - (nx + grabc->geom.width)) < (int)snap)
			nx = selmon->w.x + selmon->w.width - grabc->geom.width;
		if (abs(selmon->w.y - ny) < (int)snap)
			ny = selmon->w.y;
		else if (abs((selmon->w.y + selmon->w.height) - (ny + grabc->geom.height)) < (int)snap)
			ny = selmon->w.y + selmon->w.height - grabc->geom.height;
		resize(grabc, (struct wlr_box){.x = nx, .y = ny,
			.width = grabc->geom.width, .height = grabc->geom.height}, 1);
		grabc->iscentered = 1;
		return;
	} else if (cursor_mode == CurResize) {
		edgedrag();
		return;
	}

	/* On the edge of a floating window: resize cursor, nothing for the client */
	if (cursor_mode == CurNormal && !missionon && edgeat(&edges)) {
		titlemotion(NULL);
		edgecursor(edges);
		pointerfocus(NULL, NULL, NULL, 0, 0, time);
		return;
	}

	/* Find the client under the pointer and send the event along. */
	xytonode(cursor->x, cursor->y, &surface, &c, &l, &sx, &sy);
	titlemotion(surface ? NULL : c);

	if (cursor_mode == CurPressed && !seat->drag
			&& surface != seat->pointer_state.focused_surface
			&& toplevel_from_wlr_surface(seat->pointer_state.focused_surface, &w, &focusedl) >= 0) {
		c = w;
		surface = seat->pointer_state.focused_surface;
		sx = cursor->x - (focusedl ? focusedl->scene->node.x : w->geom.x + (int)w->bw);
		sy = cursor->y - (focusedl ? focusedl->scene->node.y : w->geom.y + (int)w->bw + w->th);
	}

	/* If there's no client surface under the cursor, set the cursor image to a
	 * default. This is what makes the cursor image appear when you move it
	 * off of a client or over its border. */
	if (!surface && !seat->drag)
		wlr_cursor_set_xcursor(cursor, cursor_mgr, "default");

	pointerfocus(c, l, surface, sx, sy, time);

	/* The pointer may be on another surface now (moved or warped there) */
	cursorconstrain(wlr_pointer_constraints_v1_constraint_for_surface(
			pointer_constraints, seat->pointer_state.focused_surface, seat));
}

void
motionrelative(struct wl_listener *listener, void *data)
{
	/* This event is forwarded by the cursor when a pointer emits a _relative_
	 * pointer motion event (i.e. a delta) */
	struct wlr_pointer_motion_event *event = data;
	/* The cursor doesn't move unless we tell it to. The cursor automatically
	 * handles constraining the motion to the output layout, as well as any
	 * special configuration applied for the specific input device which
	 * generated the event. You can pass NULL for the device if you want to move
	 * the cursor around without any input. */
	motionnotify(event->time_msec, &event->pointer->base, event->delta_x, event->delta_y,
			event->unaccel_dx, event->unaccel_dy);
}

void
moveresize(const Arg *arg)
{
	if (cursor_mode != CurNormal && cursor_mode != CurPressed)
		return;
	xytonode(cursor->x, cursor->y, NULL, &grabc, NULL, NULL, NULL);
	if (!grabc || client_is_unmanaged(grabc) || grabc->isfullscreen || !grabc->mon)
		return;

	/* Float the window and tell motionnotify to grab it */
	if (grabc->mon->lt[grabc->mon->sellt]->arrange)
		setfloating(grabc, 1);
	switch (arg->ui) {
	case CurMove:
		beginmove(grabc);
		break;
	case CurResize:
		cursor_mode = CurResize;
		/* Doesn't work for X11 output - the next absolute motion event
		 * returns the cursor to where it started */
		wlr_cursor_warp_closest(cursor, NULL,
				grabc->geom.x + grabc->geom.width,
				grabc->geom.y + grabc->geom.height);
		edgegrab(grabc, WLR_EDGE_RIGHT | WLR_EDGE_BOTTOM);
		break;
	}
}

void
outputmgrapply(struct wl_listener *listener, void *data)
{
	struct wlr_output_configuration_v1 *config = data;
	outputmgrapplyortest(config, 0);
}

void
outputmgrapplyortest(struct wlr_output_configuration_v1 *config, int test)
{
	/*
	 * Called when a client such as wlr-randr requests a change in output
	 * configuration. This is only one way that the layout can be changed,
	 * so any Monitor information should be updated by updatemons() after an
	 * output_layout.change event, not here.
	 */
	struct wlr_output_configuration_head_v1 *config_head;
	size_t states_len, i;
	struct wlr_output_swapchain_manager swapchain_manager;
	struct wlr_backend_output_state *states =
		wlr_output_configuration_v1_build_state(config, &states_len);
	int ok = 0, moved = 0;

	if (!states) {
		wlr_output_configuration_v1_send_failed(config);
		return;
	}
	if (!test && lockfade) /* a frame is built below, before updatemons() */
		lockshow();

	/* Outputs that reconnected while off were never modeset, so clients
	 * enabling them without choosing a mode request a 0x0 custom mode */
	for (i = 0; i < states_len; i++) {
		struct wlr_output_state *state = &states[i].base;
		if (state->enabled && state->mode_type == WLR_OUTPUT_STATE_MODE_CUSTOM
				&& !state->custom_mode.width && !state->custom_mode.height)
			wlr_output_state_set_mode(state, wlr_output_preferred_mode(states[i].output));
	}

	wlr_output_swapchain_manager_init(&swapchain_manager, backend);

	ok = wlr_output_swapchain_manager_prepare(&swapchain_manager, states, states_len);
	if (!ok || test)
		goto out;

	for (i = 0; i < states_len; i++) {
		Monitor *m = states[i].output->data;
		struct wlr_scene_output_state_options opts = {
			.swapchain = wlr_output_swapchain_manager_get_swapchain(
					&swapchain_manager, states[i].output),
		};
		if (!(ok = wlr_scene_output_build_state(m->scene_output, &states[i].base, &opts)))
			goto out;
	}

	if (!(ok = wlr_backend_commit(backend, states, states_len)))
		goto out;

	wlr_output_swapchain_manager_apply(&swapchain_manager);

	wl_list_for_each(config_head, &config->heads, link) {
		struct wlr_output *wlr_output = config_head->state.output;
		Monitor *m = wlr_output->data;

		/* Ensure displays previously disabled by wlr-output-power-management-v1
		 * are properly handled*/
		m->asleep = 0;
		setmonoff(wlr_output, !config_head->state.enabled);

		moved |= config_head->state.enabled
				&& (m->m.x != config_head->state.x || m->m.y != config_head->state.y
					|| !wlr_output_layout_get(output_layout, wlr_output));
	}

	/* Don't move monitors if no position would change. This avoids
	 * wlroots marking the outputs as manually configured. If one moves, all
	 * get their place: wlroots shifts the others out of its way otherwise.
	 * wlr_output_layout_add does not like disabled outputs */
	wl_list_for_each(config_head, &config->heads, link)
		if (moved && config_head->state.enabled)
			wlr_output_layout_add(output_layout, config_head->state.output,
					config_head->state.x, config_head->state.y);

out:
	wlr_output_swapchain_manager_finish(&swapchain_manager);
	for (i = 0; i < states_len; i++)
		wlr_output_state_finish(&states[i].base);

	free(states);

	if (ok)
		wlr_output_configuration_v1_send_succeeded(config);
	else
		wlr_output_configuration_v1_send_failed(config);
	wlr_output_configuration_v1_destroy(config);

	/* https://codeberg.org/dwl/dwl/issues/577 */
	updatemons(NULL, NULL);
}

void
outputmgrtest(struct wl_listener *listener, void *data)
{
	struct wlr_output_configuration_v1 *config = data;
	outputmgrapplyortest(config, 1);
}

void
pointerfocus(Client *c, LayerSurface *l, struct wlr_surface *surface, double sx, double sy,
		uint32_t time)
{
	struct timespec now;

	/* The keyboard focus can't change during a drag, see destroydrag() */
	if (surface != seat->pointer_state.focused_surface && sloppyfocus && time
			&& !seat->drag) {
		if (c && (!client_is_unmanaged(c) || client_wants_focus(c))) {
			focusclient(c, NULL, 0);
		} else if (l && l->layer_surface->current.keyboard_interactive) {
			focusclient(NULL, l, 0);
		}
	}

	/* If surface is NULL, clear pointer focus */
	if (!surface) {
		wlr_seat_pointer_notify_clear_focus(seat);
		return;
	}

	if (!time) {
		clock_gettime(CLOCK_MONOTONIC, &now);
		time = now.tv_sec * 1000 + now.tv_nsec / 1000000;
	}

	/* Let the client know that the mouse cursor has entered one
	 * of its surfaces, and make keyboard focus follow if desired.
	 * wlroots makes this a no-op if surface is already focused */
	wlr_seat_pointer_notify_enter(seat, surface, sx, sy);
	wlr_seat_pointer_notify_motion(seat, time, sx, sy);
}

void
printstatus(void)
{
	Monitor *m = NULL;

	wl_list_for_each(m, &mons, link)
		dwl_ipc_output_printstatus(m);
	dockupdate();
}

void
powermgrsetmode(struct wl_listener *listener, void *data)
{
	struct wlr_output_power_v1_set_mode_event *event = data;
	struct wlr_output_state state = {0};
	Monitor *m = event->output->data;

	if (!m)
		return;

	if (event->mode)
		forgetoffmons();
	m->gamma_lut_changed = 1; /* Reapply gamma LUT when re-enabling the output */
	wlr_output_state_set_enabled(&state, event->mode);
	/* The output was reconnected while off and was never modeset */
	if (event->mode && !m->wlr_output->current_mode)
		wlr_output_state_set_mode(&state, wlr_output_preferred_mode(m->wlr_output));
	setmonoff(m->wlr_output, !event->mode);
	if (event->mode && m->asleep)
		veildrop(m);
	wlr_output_commit_state(m->wlr_output, &state);

	m->asleep = !event->mode;
	updatemons(NULL, NULL);
}

void
quit(const Arg *arg)
{
	wl_display_terminate(dpy);
}

int
powerfps(double ms)
{
	/* Looked up again at most every 5 s, and only while something is drawn, so
	 * it never wakes the CPU by itself */
	static double checked = -1e9;
	static int fps;
	char mode[16] = "";
	int fd;

	if (ms - checked < 5000)
		return fps;
	checked = ms;
	if ((fd = open(powermodefile, O_RDONLY | O_CLOEXEC)) >= 0) {
		if (read(fd, mode, sizeof(mode) - 1) < 0)
			mode[0] = '\0';
		close(fd);
	}
	return fps = !strncmp(mode, "saver", 5) ? saverfps
			: !strncmp(mode, "battery", 7) ? batteryfps : 0;
}

void
framedone(Monitor *m)
{
	/* Tell clients to draw their next frame, at most once per refresh. */
	double ms = timems(), period = m->wlr_output->refresh > 0 ? 1e6 / m->wlr_output->refresh : 1e3 / 60;
	struct timespec now;
	int fps = powerfps(ms);

	if (fps > 0)
		period = MAX(period, 1e3 / fps);
	if (ms < m->donenext - 3 && m->donenext - ms < 2 * period) {
		wl_event_source_timer_update(m->donetimer, (int)ceil(m->donenext - ms));
		return;
	}
	wl_event_source_timer_update(m->donetimer, 0);
	/* keep a steady beat, but drift towards the real refresh of the screen */
	m->donenext = period + (fabs(ms - m->donenext) < period / 2
			? m->donenext + 0.1 * (ms - m->donenext) : ms);
	clock_gettime(CLOCK_MONOTONIC, &now);
	wlr_scene_output_send_frame_done(m->scene_output, &now);
	{	/* a window hidden under its genie counts as invisible to
		 * the scene, but it must keep drawing at its new size */
		Genie *g;
		wl_list_for_each(g, &genies, link)
			if (g->in && g->mon == m)
				wlr_surface_send_frame_done(client_surface(g->c), &now);
	}
	missionframes(m, &now);
}

int
framedonetimer(void *data)
{
	framedone(data);
	return 0;
}

int
lateframe(void *data)
{
	Monitor *m = data;
	if (m->wlr_output->enabled)
		wlr_output_schedule_frame(m->wlr_output);
	return 0;
}

int
nothingnew(Monitor *m, double ms)
{
	/* Browsers ask for a frame callback on every refresh, also when they have
	 * no new picture (e.g. 30 fps video), and wlroots answers each request by
	 * drawing and showing the old one again. Those frames can be left out.
	 * Every 50 ms one is let through: screenshots and screen recorders wait for
	 * a commit without saying so. */
	struct wlr_output *o = m->wlr_output;
	struct wlr_output_cursor *cur = o->hardware_cursor;

	return ms - m->committed < 50
		&& !pixman_region32_not_empty(&m->scene_output->WLR_PRIVATE.pending_commit_damage)
		&& !m->scene_output->WLR_PRIVATE.gamma_lut_changed
		&& cur == m->cur && o->cursor_front_buffer == m->curbuf
		&& (!cur || (cur->x == m->curx && cur->y == m->cury));
}

void
refocuspointer(void *data)
{
	motionnotify(0, NULL, 0, 0, 0, 0);
}

void
rendermon(struct wl_listener *listener, void *data)
{
	/* This function is called every time an output is ready to display a frame,
	 * generally at the output's refresh rate (e.g. 60Hz). */
	Monitor *m = wl_container_of(listener, m, frame);
	Client *c;
	Ghost *g, *gtmp;
	Genie *ge, *getmp;
	LayerSurface *l;
	size_t i;
	int animating = 0, finished = 0, barmoves = m->bar != m->barto;
	double ms = timems(), period = m->wlr_output->refresh > 0 ? 1e6 / m->wlr_output->refresh : 1e3 / 60;

	/* advance by whole refresh periods: late wakeups must not cause judder */
	if (fabs(ms - (m->animtime + period)) < period * 0.75)
		ms = m->animtime + period + 0.1 * (ms - (m->animtime + period));
	m->animtime = ms;

	/* many small changes per window: let the scene compute regions once */
	wlr_scene_batch_begin(scene);
	wl_list_for_each(c, &clients, link) {
		if (c->mon != m)
			continue;
		/* cheap when nothing changed. Clients, also their subsurfaces, may have
		 * drawn in a new size after resize() looked at them. */
		if (c->scene->node.enabled)
			wlr_scene_node_for_each_buffer(&c->scene_surface->node, roundbuffer, c);
		placeshadow(c);
		placeblur(c);
		if (!c->anim.active) {
			/* a picture left over an idle window would look like a frozen one */
			if ((c->anim.old || c->anim.snap) && !c->anim.genie) {
				dropold(c);
				animframe(c, c->geom);
			}
			continue;
		}
		if (animstep(c, ms))
			finished = 1;
		else
			animating = 1;
	}
	wl_list_for_each_safe(g, gtmp, &ghosts, link)
		if (g->mon == m && !ghoststep(g, ms))
			animating = 1;
	wl_list_for_each_safe(ge, getmp, &genies, link)
		if (ge->mon == m) {
			if (geniestep(ge, ms))
				finished = 1;
			else
				animating = 1;
		}
	for (i = 0; i < LENGTH(m->layers); i++)
		wl_list_for_each(l, &m->layers[i], link)
			if (l->fading && !layerstep(l, ms))
				animating = 1;
	if (themefading && !themestep(ms))
		animating = 1;
	if (missionstep(ms))
		animating = 1;
	if (!lockstep(ms))
		animating = 1;
	if (spacestep(m, ms))
		animating = 1;
	else if (barmoves)
		finished = 1;
	wlr_scene_batch_end(scene);
	/* windows moved under the pointer: refresh its focus once they rest */
	if (finished && !animating)
		motionnotify(0, NULL, 0, 0, 0, 0);
	/* frames are only requested while something moves */
	if (animating)
		wlr_output_schedule_frame(m->wlr_output);

	if (!wlr_scene_output_needs_frame(m->scene_output)) {
		return;
	}

	if (animating || !nothingnew(m, timems())) {
		m->committed = timems();
		m->cur = m->wlr_output->hardware_cursor;
		m->curbuf = m->wlr_output->cursor_front_buffer;
		m->curx = m->cur ? m->cur->x : 0;
		m->cury = m->cur ? m->cur->y : 0;
		wlr_scene_output_commit(m->scene_output, NULL);
		wl_event_source_timer_update(m->latetimer, 0);
	} else {
		/* Only a commit clears this flag. Left set, wlroots drops the next
		 * request for a frame and the hardware cursor stands still. */
		m->wlr_output->needs_frame = 0;
		/* screenshots may be waiting for a commit: show one a little later */
		wl_event_source_timer_update(m->latetimer, 50);
	}
	framedone(m);
}

void
requestdecorationmode(struct wl_listener *listener, void *data)
{
	Client *c = wl_container_of(listener, c, set_decoration_mode);
	if (c->surface.xdg->initialized)
		wlr_xdg_toplevel_decoration_v1_set_mode(c->decoration,
				WLR_XDG_TOPLEVEL_DECORATION_V1_MODE_SERVER_SIDE);
}

void
requeststartdrag(struct wl_listener *listener, void *data)
{
	struct wlr_seat_request_start_drag_event *event = data;

	if (wlr_seat_validate_pointer_grab_serial(seat, event->origin,
			event->serial))
		wlr_seat_start_pointer_drag(seat, event->drag, event->serial);
	else
		wlr_data_source_destroy(event->drag->source);
}

void
requestmonstate(struct wl_listener *listener, void *data)
{
	struct wlr_output_event_request_state *event = data;
	wlr_output_commit_state(event->output, event->state);
	updatemons(NULL, NULL);
}

void
requestmove(struct wl_listener *listener, void *data)
{
	Client *c = wl_container_of(listener, c, move);
	struct wlr_xdg_toplevel_move_event *event = data;
	struct wlr_surface *focus = seat->pointer_state.focused_surface;

	if (locked || cursor_mode != CurPressed || !c->mon || c->isfullscreen
			|| (!c->isfloating && c->mon->lt[c->mon->sellt]->arrange)
			|| !focus || wlr_surface_get_root_surface(focus) != client_surface(c)
			|| !wlr_seat_validate_pointer_grab_serial(event->seat->seat, focus, event->serial))
		return;
	beginmove(c);
}

void
resize(Client *c, struct wlr_box geo, int interact)
{
	struct wlr_box *bbox;
	struct wlr_box clip;
	pixman_box32_t centre;

	if (!c->mon || !client_surface(c)->mapped)
		return;

	bbox = interact ? &sgeom : &c->mon->w;

	client_set_bounds(c, geo.width, geo.height - c->th);
	c->geom = geo;
	applybounds(c, bbox);

	centre = (pixman_box32_t){c->geom.width / 20, c->geom.height / 20,
			c->geom.width * 19 / 20, c->geom.height * 19 / 20};
	wlr_scene_node_set_enabled(&c->blur->node, blurradius > 0 && !c->isfullscreen
			&& pixman_region32_contains_rectangle(&client_surface(c)->opaque_region,
				&centre) != PIXMAN_REGION_IN);
	wlr_scene_node_set_enabled(&c->border->node, c->bw > 0);
	wlr_scene_node_set_position(&c->scene_surface->node, c->bw, c->bw + c->th);
	wlr_scene_node_set_position(&c->popups->node, c->bw, c->bw + c->th);

	/* Glide and stretch to the new place. This and keepold() do the job of the
	 * "transactions" of upstream (d3fa329, 2c10acd), which are left out here */
	if (!wlr_box_equal(&c->geom, &c->anim.geom)) {
		if (animms && !c->anim.genie && c->scene->node.enabled
				&& VISIBLEON(c, c->mon) && !(c == grabc
				&& (cursor_mode == CurMove || cursor_mode == CurResize))) {
			if (c->anim.cur.width > 0 && (c->geom.width != c->anim.geom.width
					|| c->geom.height != c->anim.geom.height))
				keepold(c);
			animstart(c, c->anim.cur.width > 0 ? c->anim.cur : c->geom, 0);
		} else if (c->anim.active)
			animstep(c, HUGE_VAL);
		c->anim.geom = c->geom;
	}
	if (!c->anim.active)
		animframe(c, c->geom);

	client_set_size(c, c->geom.width - 2 * c->bw, c->geom.height - 2 * c->bw - c->th);
	client_get_clip(c, &clip);
	wlr_scene_subsurface_tree_set_clip(&c->scene_surface->node, &clip);
	wlr_scene_subsurface_tree_set_clip(&c->image_capture_tree->node, &clip);
	wlr_scene_node_for_each_buffer(&c->scene_surface->node, roundbuffer, c);
}

void
roundbuffer(struct wlr_scene_buffer *buffer, int sx, int sy, void *data)
{
	/* Round only the corners of a (sub)surface that touch the window's own
	 * corners, so toolkits that draw through subsurfaces work as well */
	Client *c = data;
	int bw = (int)c->bw, r = c->isfullscreen ? 0 : cornerradius;
	int w = buffer->dst_width, h = buffer->dst_height; /* always set for surfaces */
	int left = sx <= bw, top = !c->th && sy <= bw; /* the title bar has the upper ones */
	int right = sx + w >= c->geom.width - bw, bottom = sy + h >= c->geom.height - bw;

	wlr_scene_buffer_set_corner_radii(buffer, corner_radii_new(
			top && left ? r : 0, top && right ? r : 0,
			bottom && right ? r : 0, bottom && left ? r : 0));
}

void
run(char *startup_cmd)
{
	/* Add a Unix socket to the Wayland display. */
	const char *socket = wl_display_add_socket_auto(dpy);
	if (!socket)
		die("startup: display_add_socket_auto");
	setenv("WAYLAND_DISPLAY", socket, 1);

	/* Start the backend. This will enumerate outputs and inputs, become the DRM
	 * master, etc */
	if (!wlr_backend_start(backend))
		die("startup: backend_start");

	/* Now that the socket exists and the backend is started, run the startup command */
	if (startup_cmd) {
		int piperw[2];
		if (pipe(piperw) < 0)
			die("startup: pipe:");
		if ((child_pid = fork()) < 0)
			die("startup: fork:");
		if (child_pid == 0) {
			setsid();
			dup2(piperw[0], STDIN_FILENO);
			close(piperw[0]);
			close(piperw[1]);
			unblocksigs();
			execl("/bin/sh", "/bin/sh", "-c", startup_cmd, NULL);
			die("startup: execl:");
		}
		dup2(piperw[1], STDOUT_FILENO);
		close(piperw[1]);
		close(piperw[0]);
	}

	/* Mark stdout as non-blocking to avoid the startup script
	 * causing dwl to freeze when a user neither closes stdin
	 * nor consumes standard input in his startup script */

	if (fd_set_nonblock(STDOUT_FILENO) < 0)
		close(STDOUT_FILENO);

	printstatus();

	/* At this point the outputs are initialized, choose initial selmon based on
	 * cursor position, and set default cursor image */
	selmon = xytomon(cursor->x, cursor->y);

	/* TODO hack to get cursor to display in its initial location (100, 100)
	 * instead of (0, 0) and then jumping. Still may not be fully
	 * initialized, as the image/coordinates are not transformed for the
	 * monitor when displayed here */
	wlr_cursor_warp_closest(cursor, NULL, cursor->x, cursor->y);
	wlr_cursor_set_xcursor(cursor, cursor_mgr, "default");

	/* Run the Wayland event loop. This does not return until you exit the
	 * compositor. Starting the backend rigged up all of the necessary event
	 * loop configuration to listen to libinput events, DRM events, generate
	 * frame events at the refresh rate, and so on. */
	wl_display_run(dpy);
}

void
setcursor(struct wl_listener *listener, void *data)
{
	/* This event is raised by the seat when a client provides a cursor image */
	struct wlr_seat_pointer_request_set_cursor_event *event = data;
	/* If we're "grabbing" the cursor, don't use the client's image, we will
	 * restore it after "grabbing" sending a leave event, followed by a enter
	 * event, which will result in the client requesting set the cursor surface */
	if (cursor_mode != CurNormal && cursor_mode != CurPressed)
		return;
	/* This can be sent by any client, so we check to make sure this one
	 * actually has pointer focus first. If so, we can tell the cursor to
	 * use the provided surface as the cursor image. It will set the
	 * hardware cursor on the output that it's currently on and continue to
	 * do so as the cursor moves between outputs. */
	if (event->seat_client == seat->pointer_state.focused_client)
		wlr_cursor_set_surface(cursor, event->surface,
				event->hotspot_x, event->hotspot_y);
}

void
setcursorshape(struct wl_listener *listener, void *data)
{
	struct wlr_cursor_shape_manager_v1_request_set_shape_event *event = data;
	if (cursor_mode != CurNormal && cursor_mode != CurPressed)
		return;
	/* This can be sent by any client, so we check to make sure this one
	 * actually has pointer focus first. If so, we can tell the cursor to
	 * use the provided cursor shape. */
	if (event->seat_client == seat->pointer_state.focused_client)
		wlr_cursor_set_xcursor(cursor, cursor_mgr,
				wlr_cursor_shape_v1_name(event->shape));
}

void
sessionactive(struct wl_listener *listener, void *data)
{
	/* the console resets the display pipe's colors on a VT switch */
	Monitor *m;
	if (!session->active)
		return;
	wl_list_for_each(m, &mons, link)
		applypanelcolor(m->wlr_output);
}

void
setalpha(Client *c, float alpha)
{
	float col[4], hidden = 0.0f;
	int i;

	/* under its genie the window is off: framedone() keeps it drawing */
	wlr_scene_node_set_enabled(&c->scene_surface->node, !c->anim.genie);
	/* while a scaled copy is shown the window itself stays hidden */
	wlr_scene_node_for_each_buffer(&c->scene_surface->node, bufferalpha,
			c->anim.snap ? &hidden : &alpha);
	for (i = 0; i < 4; i++)
		col[i] = c->bcolor[i] * alpha; /* premultiplied */
	wlr_scene_rect_set_color(c->border, col);
	for (i = 0; i < 4; i++)
		col[i] = (c->bcolor == focuscolor ? glowcolor : shadowcolor)[i] * alpha;
	wlr_scene_shadow_set_color(c->shadow, col);
	wlr_scene_blur_set_alpha(c->blur, alpha);
}

void
setfloating(Client *c, int floating)
{
	c->isfloating = floating;
	if (c->isfloating && c->mon && !c->isfullscreen) {
		c->geom.x = c->mon->w.x + (c->mon->w.width - c->geom.width) / 2;
		c->geom.y = c->mon->w.y + (c->mon->w.height - c->geom.height) / 2;
		c->iscentered = 1;
		resize(c, c->geom, 0);
	}
	/* If in floating layout do not change the client's layer */
	if (!c->mon || !client_surface(c)->mapped || !layoutof(c)->arrange)
		return;
	wlr_scene_node_reparent(&c->scene->node, layers[layerof(c)]);
	arrange(c->mon);
	printstatus();
}

void
setfullscreen(Client *c, int fullscreen)
{
	/* Like macOS: into a space of its own and back, see space.h */
	Monitor *m = c->mon;
	uint32_t old = 0;
	int was = c->isfullscreen;

	if (c == titlepeek)
		titlereveal(NULL);
	if (fullscreen && !c->isfullscreen)
		c->prev = c->geom;
	c->isfullscreen = fullscreen;
	if (!m || !client_surface(c)->mapped)
		return;
	if (!fullscreen) {
		old = spacefree(c);
	} else if (!c->space && c->tags) { /* a minimised one gets it in restore() */
		old = m->tagset[m->seltags];
		if (!spaceenter(c))
			c->isfullscreen = fullscreen = 0;
		if (m->tagset[m->seltags] == old)
			old = 0;
	}
	c->bw = fullscreen ? 0 : borderpx;
	c->th = titleheight(c);
	client_set_fullscreen(c, fullscreen);
	wlr_scene_node_reparent(&c->scene->node, layers[layerof(c)]);

	/* restore previous size instead of arrange for floating windows since
	 * client positions are set by the user and cannot be recalculated */
	if (fullscreen || was)
		resize(c, fullscreen ? m->m : c->prev, 0);
	if (old)
		missionside(m, fullscreen);
	arrange(m);
	spaceslide(m, old, fullscreen);
	if (old && m == selmon)
		focusclient(c, NULL, 1);
	printstatus();
}

int
retag(Client *c, uint32_t tags)
{
	/* A full screen window goes there once it leaves its space. 0 = has none */
	if (!c->space)
		return 0;
	c->home = tags;
	c->desk = tags & -tags;
	printstatus();
	return 1;
}

void
cyclelayout(const Arg *arg)
{
	/* go arg->i places on in layouts[], round the end */
	int n = LENGTH(layouts), i;

	if (!selmon)
		return;
	i = (int)(selmon->lt[selmon->sellt] - layouts) + arg->i;
	setlayout(&(Arg){.v = &layouts[(i % n + n) % n]});
}

void
setlayout(const Arg *arg)
{
	if (!selmon)
		return;
	if (!arg || !arg->v || arg->v != selmon->lt[selmon->sellt])
		selmon->sellt ^= 1;
	if (arg && arg->v)
		selmon->lt[selmon->sellt] = (Layout *)arg->v;
	strncpy(selmon->ltsymbol, selmon->lt[selmon->sellt]->symbol, LENGTH(selmon->ltsymbol));
	arrange(selmon);
	printstatus();
}

/* arg > 1.0 will set mfact absolutely */
void
setmfact(const Arg *arg)
{
	float f;

	if (!arg || !selmon || !selmon->lt[selmon->sellt]->arrange)
		return;
	f = arg->f < 1.0f ? arg->f + selmon->mfact : arg->f - 1.0f;
	if (f < 0.1 || f > 0.9)
		return;
	selmon->mfact = f;
	arrange(selmon);
}

void
setmon(Client *c, Monitor *m, uint32_t newtags)
{
	Monitor *oldmon = c->mon;
	int had = !!c->space;

	if (oldmon == m)
		return;
	if (had && oldmon && m) { /* it gets a new space over there */
		spaceclose(c);
		if (newtags & SPACEMASK)
			newtags = c->home;
	}
	c->mon = m;
	if (!had && (!c->isfullscreen || wlr_box_empty(&c->prev)))
		c->prev = c->geom;

	/* Scene graph sends surface leave/enter events on move and resize */
	if (oldmon)
		arrange(oldmon);
	if (m) {
		/* Make sure window actually overlaps with the monitor */
		resize(c, c->geom, 0);
		c->tags = newtags ? newtags : m->tagset[m->seltags]; /* assign tags of target monitor */
		setfullscreen(c, c->isfullscreen); /* This will call arrange(c->mon) */
		setfloating(c, c->isfloating);
	}
	focusclient(focustop(selmon), NULL, 1);
}

void
setmonoff(struct wlr_output *wlr_output, int off)
{
	char **name = monoff(wlr_output), **last;

	if (off && !name && (name = wl_array_add(&offmons, sizeof(*name)))) {
		if (!(*name = strdup(wlr_output->name)))
			offmons.size -= sizeof(*name);
	} else if (!off && name) {
		free(*name);
		last = (char **)((char *)offmons.data + offmons.size) - 1;
		*name = *last;
		offmons.size -= sizeof(*name);
	}
}

void
setpsel(struct wl_listener *listener, void *data)
{
	/* This event is raised by the seat when a client wants to set the selection,
	 * usually when the user copies something. wlroots allows compositors to
	 * ignore such requests if they so choose, but in dwl we always honor them
	 */
	struct wlr_seat_request_set_primary_selection_event *event = data;
	wlr_seat_set_primary_selection(seat, event->source, event->serial);
}

void
setsel(struct wl_listener *listener, void *data)
{
	/* This event is raised by the seat when a client wants to set the selection,
	 * usually when the user copies something. wlroots allows compositors to
	 * ignore such requests if they so choose, but in dwl we always honor them
	 */
	struct wlr_seat_request_set_selection_event *event = data;
	wlr_seat_set_selection(seat, event->source, event->serial);
}

void
setup(void)
{
	struct wlr_xdg_foreign_registry *foreign;
	int drm_fd, i, sig[] = {SIGCHLD, SIGINT, SIGTERM, SIGPIPE};
	struct sigaction sa = {.sa_flags = SA_RESTART, .sa_handler = handlesig};
	sigemptyset(&sa.sa_mask);

	for (i = 0; i < (int)LENGTH(sig); i++)
		sigaction(sig[i], &sa, NULL);

	wlr_log_init(log_level, NULL);

	/* The Wayland display is managed by libwayland. It handles accepting
	 * clients from the Unix socket, managing Wayland globals, and so on. */
	dpy = wl_display_create();
	wl_display_set_default_max_buffer_size(dpy, 1024 * 1024);
	event_loop = wl_display_get_event_loop(dpy);
	/* `pkill -USR1 -x dwl` switches to the next keyboard layout */
	wl_event_loop_add_signal(event_loop, SIGUSR1, kblayoutsig, NULL);
	/* `pkill -USR2 -x dwl` rereads the colors */
	wl_event_loop_add_signal(event_loop, SIGUSR2, themesig, NULL);
	/* Loading the fonts takes 0.1 s and more: now, not in the first animation */
	wlr_buffer_drop(titletext("dwl (0123456789)"));
	loadnight();
	loadswitches();
	wl_list_init(&ghosts);
	wl_list_init(&genies);

	/* The backend is a wlroots feature which abstracts the underlying input and
	 * output hardware. The autocreate option will choose the most suitable
	 * backend based on the current environment, such as opening an X11 window
	 * if an X11 server is running. */
	if (!(backend = wlr_backend_autocreate(event_loop, &session)))
		die("couldn't create backend");
	wl_signal_add(&backend->events.destroy, &backend_destroy);

	/* Initialize the scene graph used to lay out windows */
	scene = wlr_scene_create();
	wlr_scene_set_blur_data(scene, blurpasses, blurradius, 0.02f, 1.0f, 0.95f, 1.5f);
	root_bg = wlr_scene_rect_create(&scene->tree, 0, 0, rootcolor);
	for (i = 0; i < NUM_LAYERS; i++)
		layers[i] = wlr_scene_tree_create(&scene->tree);
	drag_icon = wlr_scene_tree_create(&scene->tree);
	wlr_scene_node_place_below(&drag_icon->node, &layers[LyrBlock]->node);

	/* Autocreates a renderer, either Pixman, GLES2 or Vulkan for us. The user
	 * can also specify a renderer using the WLR_RENDERER env var.
	 * The renderer is responsible for defining the various pixel formats it
	 * supports for shared memory, this configures that for clients. */
	if (session)
		wl_signal_add(&session->events.active, &session_active);
	if (!(drw = fx_renderer_create(backend)))
		die("couldn't create renderer");
	wl_signal_add(&drw->events.lost, &gpu_reset);

	/* Create shm, drm and linux_dmabuf interfaces by ourselves.
	 * The simplest way is to call:
	 *      wlr_renderer_init_wl_display(drw);
	 * but we need to create the linux_dmabuf interface manually to integrate it
	 * with wlr_scene. */
	wlr_renderer_init_wl_shm(drw, dpy);

	if (wlr_renderer_get_texture_formats(drw, WLR_BUFFER_CAP_DMABUF)) {
		wlr_drm_create(dpy, drw);
		wlr_scene_set_linux_dmabuf_v1(scene,
				wlr_linux_dmabuf_v1_create_with_renderer(dpy, 5, drw));
	}

	if ((drm_fd = wlr_renderer_get_drm_fd(drw)) >= 0 && drw->features.timeline
			&& backend->features.timeline)
		wlr_linux_drm_syncobj_manager_v1_create(dpy, 1, drm_fd);

	/* Autocreates an allocator for us.
	 * The allocator is the bridge between the renderer and the backend. It
	 * handles the buffer creation, allowing wlroots to render onto the
	 * screen */
	if (!(alloc = wlr_allocator_autocreate(backend, drw)))
		die("couldn't create allocator");

	/* This creates some hands-off wlroots interfaces. The compositor is
	 * necessary for clients to allocate surfaces and the data device manager
	 * handles the clipboard. Each of these wlroots interfaces has room for you
	 * to dig your fingers in and play with their behavior if you want. Note that
	 * the clients cannot set the selection directly without compositor approval,
	 * see the setsel() function. */
	compositor = wlr_compositor_create(dpy, 6, drw);
	wlr_subcompositor_create(dpy);
	wlr_data_device_manager_create(dpy);
	wlr_export_dmabuf_manager_v1_create(dpy);
	wlr_screencopy_manager_v1_create(dpy);
	/* disabled: xdpw 0.8 sends zero-size damage -> protocol error kills screencast; use wlr-screencopy */
	/* wlr_ext_image_copy_capture_manager_v1_create(dpy, 1); */
	/* also disabled: without the copy-capture manager this makes grim 1.5 segfault (NULL global) */
	/* wlr_ext_output_image_capture_source_manager_v1_create(dpy, 1); */
	wlr_data_control_manager_v1_create(dpy);
	wlr_ext_data_control_manager_v1_create(dpy, 1);
	wlr_primary_selection_v1_device_manager_create(dpy);
	wlr_viewporter_create(dpy);
	wlr_single_pixel_buffer_manager_v1_create(dpy);
	wlr_fractional_scale_manager_v1_create(dpy, 1);
	wlr_presentation_create(dpy, backend, 2);
	wlr_alpha_modifier_v1_create(dpy);

	/* Initializes the interface used to implement urgency hints */
	activation = wlr_xdg_activation_v1_create(dpy);
	wl_signal_add(&activation->events.request_activate, &request_activate);

	wlr_scene_set_gamma_control_manager_v1(scene, wlr_gamma_control_manager_v1_create(dpy));

	power_mgr = wlr_output_power_manager_v1_create(dpy);
	wl_signal_add(&power_mgr->events.set_mode, &output_power_mgr_set_mode);

	/* Creates an output layout, which is a wlroots utility for working with an
	 * arrangement of screens in a physical layout. */
	output_layout = wlr_output_layout_create(dpy);
	wl_signal_add(&output_layout->events.change, &layout_change);

    wlr_xdg_output_manager_v1_create(dpy, output_layout);

	/* Configure a listener to be notified when new outputs are available on the
	 * backend. */
	wl_list_init(&mons);
	wl_signal_add(&backend->events.new_output, &new_output);

	/* Set up our client lists, the xdg-shell and the layer-shell. The xdg-shell is a
	 * Wayland protocol which is used for application windows. For more
	 * detail on shells, refer to the article:
	 *
	 * https://drewdevault.com/2018/07/29/Wayland-shells.html
	 */
	wl_list_init(&clients);
	loadtheme();
	themestep(HUGE_VAL);
	wl_list_init(&fstack);
	wl_list_init(&pens);

	wl_array_init(&offmons);

	xdg_shell = wlr_xdg_shell_create(dpy, 6);
	wl_signal_add(&xdg_shell->events.new_toplevel, &new_xdg_toplevel);
	wl_signal_add(&xdg_shell->events.new_popup, &new_xdg_popup);

	layer_shell = wlr_layer_shell_v1_create(dpy, 4);
	wl_signal_add(&layer_shell->events.new_surface, &new_layer_surface);

	idle_notifier = wlr_idle_notifier_v1_create(dpy);

	idle_inhibit_mgr = wlr_idle_inhibit_v1_create(dpy);
	wl_signal_add(&idle_inhibit_mgr->events.new_inhibitor, &new_idle_inhibitor);

	session_lock_mgr = wlr_session_lock_manager_v1_create(dpy);
	wl_signal_add(&session_lock_mgr->events.new_lock, &new_session_lock);
	/* all of any layout, always: see lock.h */
	locked_bg = wlr_scene_rect_create(layers[LyrBlock], 65536, 65536,
			(float [4]){0.1f, 0.1f, 0.1f, 1.0f});
	wlr_scene_node_set_position(&locked_bg->node, -32768, -32768);
	wlr_scene_node_set_enabled(&locked_bg->node, 0);
	veil = wlr_scene_rect_create(layers[LyrBlock], 0, 0, (float [4]){0, 0, 0, 1});
	veil->accepts_input = false;
	wlr_scene_node_set_enabled(&veil->node, 0);
	locktimer = wl_event_loop_add_timer(event_loop, locktimeout, NULL);

	foreign_toplevel_list = wlr_ext_foreign_toplevel_list_v1_create(dpy,1);
	dockmgr = wlr_foreign_toplevel_manager_v1_create(dpy);
	ext_foreign_toplevel_image_capture_source_manager_v1 =
            wlr_ext_foreign_toplevel_image_capture_source_manager_v1_create(dpy, 1);
	wl_signal_add(&ext_foreign_toplevel_image_capture_source_manager_v1->events.new_request,
			&new_foreign_toplevel_capture_request);

	/* Use decoration protocols to negotiate server-side decorations */
	wlr_server_decoration_manager_set_default_mode(
			wlr_server_decoration_manager_create(dpy),
			WLR_SERVER_DECORATION_MANAGER_MODE_SERVER);
	xdg_decoration_mgr = wlr_xdg_decoration_manager_v1_create(dpy);
	wl_signal_add(&xdg_decoration_mgr->events.new_toplevel_decoration, &new_xdg_decoration);

	pointer_constraints = wlr_pointer_constraints_v1_create(dpy);
	wl_signal_add(&pointer_constraints->events.new_constraint, &new_pointer_constraint);

	relative_pointer_mgr = wlr_relative_pointer_manager_v1_create(dpy);

	/*
	 * Creates a cursor, which is a wlroots utility for tracking the cursor
	 * image shown on screen.
	 */
	cursor = wlr_cursor_create();
	wlr_cursor_attach_output_layout(cursor, output_layout);

	/* Creates an xcursor manager, another wlroots utility which loads up
	 * Xcursor themes to source cursor images from and makes sure that cursor
	 * images are available at all scale factors on the screen (necessary for
	 * HiDPI support). Scaled cursors will be loaded with each output. */
	cursor_mgr = wlr_xcursor_manager_create(NULL, 24);
	setenv("XCURSOR_SIZE", "24", 1);

	/*
	 * wlr_cursor *only* displays an image on screen. It does not move around
	 * when the pointer moves. However, we can attach input devices to it, and
	 * it will generate aggregate events for all of them. In these events, we
	 * can choose how we want to process them, forwarding them to clients and
	 * moving the cursor around. More detail on this process is described in
	 * https://drewdevault.com/2018/07/17/Input-handling-in-wlroots.html
	 *
	 * And more comments are sprinkled throughout the notify functions above.
	 */
	wl_signal_add(&cursor->events.motion, &cursor_motion);
	wl_signal_add(&cursor->events.motion_absolute, &cursor_motion_absolute);
	wl_signal_add(&cursor->events.button, &cursor_button);
	wl_signal_add(&cursor->events.axis, &cursor_axis);
	wl_signal_add(&cursor->events.frame, &cursor_frame);
	gesturesetup();
	wl_signal_add(&cursor->events.tablet_tool_axis, &cursor_tablet_tool_axis);
	wl_signal_add(&cursor->events.tablet_tool_button, &cursor_tablet_tool_button);
	wl_signal_add(&cursor->events.tablet_tool_proximity, &cursor_tablet_tool_proximity);
	wl_signal_add(&cursor->events.tablet_tool_tip, &cursor_tablet_tool_tip);

	cursor_shape_mgr = wlr_cursor_shape_manager_v1_create(dpy, 1);
	wl_signal_add(&cursor_shape_mgr->events.request_set_shape, &request_set_cursor_shape);

	/*
	 * Configures a seat, which is a single "seat" at which a user sits and
	 * operates the computer. This conceptually includes up to one keyboard,
	 * pointer, touch, and drawing tablet device. We also rig up a listener to
	 * let us know when new input devices are available on the backend.
	 */
	wl_signal_add(&backend->events.new_input, &new_input_device);
	virtual_keyboard_mgr = wlr_virtual_keyboard_manager_v1_create(dpy);
	wl_signal_add(&virtual_keyboard_mgr->events.new_virtual_keyboard,
			&new_virtual_keyboard);
	virtual_pointer_mgr = wlr_virtual_pointer_manager_v1_create(dpy);
    wl_signal_add(&virtual_pointer_mgr->events.new_virtual_pointer,
            &new_virtual_pointer);

	seat = wlr_seat_create(dpy, "seat0");
	wl_signal_add(&seat->events.request_set_cursor, &request_cursor);
	wl_signal_add(&seat->events.request_set_selection, &request_set_sel);
	wl_signal_add(&seat->events.request_set_primary_selection, &request_set_psel);
	wl_signal_add(&seat->events.request_start_drag, &request_start_drag);
	wl_signal_add(&seat->events.start_drag, &start_drag);

	kb_group = createkeyboardgroup();
	wl_list_init(&kb_group->destroy.link);

	output_mgr = wlr_output_manager_v1_create(dpy);
	wl_signal_add(&output_mgr->events.apply, &output_mgr_apply);
	wl_signal_add(&output_mgr->events.test, &output_mgr_test);

	input_method_manager = wlr_input_method_manager_v2_create(dpy);
	text_input_manager = wlr_text_input_manager_v3_create(dpy);
	input_method_relay = input_method_relay_create();

	/* windows may belong to those of other programs: Quick Look, portal dialogs */
	foreign = wlr_xdg_foreign_registry_create(dpy);
	wlr_xdg_foreign_v1_create(dpy, foreign);
	wlr_xdg_foreign_v2_create(dpy, foreign);

	wl_global_create(dpy, &zdwl_ipc_manager_v2_interface, 2, NULL, dwl_ipc_manager_bind);

	/* Make sure XWayland clients don't connect to the parent X server,
	 * e.g when running in the x11 backend or the wayland backend and the
	 * compositor has Xwayland support */
	unsetenv("DISPLAY");
#ifdef XWAYLAND
	/*
	 * Initialise the XWayland X server.
	 * It will be started when the first X client is started.
	 */
	if ((xwayland = wlr_xwayland_create(dpy, compositor, 1))) {
		wl_signal_add(&xwayland->events.ready, &xwayland_ready);
		wl_signal_add(&xwayland->events.new_surface, &new_xwayland_surface);

		setenv("DISPLAY", xwayland->display_name, 1);
	} else {
		fprintf(stderr, "failed to setup XWayland X server, continuing without it\n");
	}
#endif
}

void
spawn(const Arg *arg)
{
	if (fork() == 0) {
		unblocksigs();
		dup2(STDERR_FILENO, STDOUT_FILENO);
		setsid();
		execvp(((char **)arg->v)[0], (char **)arg->v);
		notinstalled(((char **)arg->v)[0]);
		die("dwl: execvp %s failed:", ((char **)arg->v)[0]);
	}
}

void
startdrag(struct wl_listener *listener, void *data)
{
	struct wlr_drag *drag = data;

	wl_signal_add(&drag->events.destroy, &drag_destroy);
	if (drag->icon)
		drag->icon->data = &wlr_scene_drag_icon_create(drag_icon, drag->icon)->node;
}

void
tag(const Arg *arg)
{
	Client *sel = focustop(selmon);
	if (!sel || (arg->ui & TAGMASK) == 0 || retag(sel, arg->ui & TAGMASK))
		return;

	sel->tags = arg->ui & TAGMASK;
	focusclient(focustop(selmon), NULL, 1);
	arrange(selmon);
	printstatus();
}

void
tagmon(const Arg *arg)
{
	Client *sel = focustop(selmon);
	if (sel)
		setmon(sel, dirtomon(arg->i), 0);
}


static Client *
nexttiled(Client *sel)
{
	Client *c;
	wl_list_for_each(c, &sel->link, link) {
		if (&c->link == &clients)
			break;
		if (!c->isfloating && VISIBLEON(c, selmon))
			return c;
	}
	return NULL;
}

static Client *
prevtiled(Client *sel)
{
	Client *c;
	wl_list_for_each_reverse(c, &sel->link, link) {
		if (&c->link == &clients)
			break;
		if (!c->isfloating && VISIBLEON(c, selmon))
			return c;
	}
	return NULL;
}

void
pushup(const Arg *arg)
{
	Client *sel = focustop(selmon);
	Client *c;

	if (!sel || sel->isfloating)
		return;
	if ((c = prevtiled(sel))) {
		wl_list_remove(&sel->link);
		wl_list_insert(c->link.prev, &sel->link);
	} else {
		wl_list_remove(&sel->link);
		wl_list_insert(clients.prev, &sel->link);
	}
	focusclient(sel, NULL, 1);
	arrange(selmon);
}

void
pushdown(const Arg *arg)
{
	Client *sel = focustop(selmon);
	Client *c;

	if (!sel || sel->isfloating)
		return;
	if ((c = nexttiled(sel))) {
		wl_list_remove(&sel->link);
		wl_list_insert(&c->link, &sel->link);
	} else {
		wl_list_remove(&sel->link);
		wl_list_insert(&clients, &sel->link);
	}
	focusclient(sel, NULL, 1);
	arrange(selmon);
}

void
setcfact(const Arg *arg)
{
	Client *sel = focustop(selmon);

	if (!arg || !sel || !selmon->lt[selmon->sellt]->arrange)
		return;
	sel->cfact = (float)(arg->f ? sel->cfact + arg->f : 1.0f);
	if (sel->cfact <= 0.1f)
		sel->cfact = 0.1f;
	arrange(selmon);
}

void
spawnscratch(const Arg *arg)
{
	if (fork() == 0) {
		dup2(STDERR_FILENO, STDOUT_FILENO);
		setsid();
		execvp(((char **)arg->v)[1], ((char **)arg->v)+1);
		notinstalled(((char **)arg->v)[1]);
		die("dwl: execvp %s failed:", ((char **)arg->v)[1]);
	}
}

void
loadtheme(void)
{
	/* "focus border root glow" as rrggbbaa, written by scripts/theme */
	char path[PATH_MAX];
	unsigned int hex[4] = {0};
	int n;
	size_t i, j;
	FILE *f;

	for (i = 0; i < LENGTH(themecolor); i++)
		memcpy(themefrom[i], themecolor[i], sizeof(themefrom[i]));
	memcpy(themeto, themefrom, sizeof(themeto));
	snprintf(path, sizeof(path), "%s/.cache/theme/dwl", getenv("HOME"));
	if (!(f = fopen(path, "r")))
		return;
	n = fscanf(f, "%8x %8x %8x %8x", &hex[0], &hex[1], &hex[2], &hex[3]);
	fclose(f);
	if (n < 3)
		return;
	for (i = 0; i < (size_t)n; i++)
		for (j = 0; j < 4; j++)
			themeto[i][j] = (float)((hex[i] >> (24 - 8 * j)) & 0xff) / 255.0f;
	for (j = 0; j < 3; j++) /* the renderer wants premultiplied colours */
		themeto[3][j] *= themeto[3][3];
}

int
themestep(double now)
{
	/* Blend to the colours of the new wallpaper; 1 when done */
	float k = (float)ease(themestart, now, wallms);
	size_t i, j;
	Client *c;

	for (i = 0; i < LENGTH(themecolor); i++)
		for (j = 0; j < 4; j++)
			themecolor[i][j] = themeto[i][j] + (themefrom[i][j] - themeto[i][j]) * k;
	if (root_bg)
		wlr_scene_rect_set_color(root_bg, rootcolor);
	titlecolors();
	wl_list_for_each(c, &clients, link)
		client_set_border_color(c, c->bcolor);
	return !(themefading = k > 0.0f);
}

int
themesig(int signo, void *data)
{
	Monitor *m;
	if (loadswitches() | loadnight()) /* only that has changed */
		return 0;
	loadtheme();
	themestart = timems();
	themefading = 1;
	wl_list_for_each(m, &mons, link)
		if (m->wlr_output->enabled)
			wlr_output_schedule_frame(m->wlr_output);
	return 0;
}

double
timems(void)
{
	struct timespec now;
	clock_gettime(CLOCK_MONOTONIC, &now);
	return (double)now.tv_sec * 1000.0 + (double)now.tv_nsec / 1e6;
}

void
togglepanelcolor(const Arg *arg)
{
	Monitor *m;
	panelcolor_on = !panelcolor_on;
	wl_list_for_each(m, &mons, link)
		applypanelcolor(m->wlr_output);
}

void
togglescratch(const Arg *arg)
{
	Client *c;
	unsigned int found = 0;

	if (!selmon) /* no screen is on: nowhere to show it */
		return;
	wl_list_for_each(c, &clients, link) {
		if (c->scratchkey == ((char **)arg->v)[0][0]) {
			found = 1;
			break;
		}
	}

	if (found) {
		if (VISIBLEON(c, selmon)) {
			genie(c, 0);
			c->tags = 0;
		} else {
			c->tags = selmon->tagset[selmon->seltags];
		}
		if (c->tags != 0) {
			c->mon = selmon;
			if (c->isfloating) {
				c->geom.x = selmon->w.x + (selmon->w.width - c->geom.width) / 2;
				c->geom.y = selmon->w.y + (selmon->w.height - c->geom.height) / 2;
				resize(c, c->geom, 0);
			}
			genie(c, 1);
		}
		focusclient(c->tags == 0 ? focustop(selmon) : c, NULL, 1);
		arrange(selmon);
	} else {
		spawnscratch(arg);
	}
}

void
slideview(Monitor *m, uint32_t old, int right)
{
	/* Slide between tags like macOS Spaces. With several monitors the windows
	 * would cross the neighbouring screen, so switch instantly there. */
	uint32_t new = m->tagset[m->seltags];
	int dx = right ? m->m.width : -m->m.width;
	Client *c;

	if (!old || !animms || missionon || wl_list_length(&mons) != 1)
		return;
	wl_list_for_each(c, &clients, link) {
		if (c->mon != m || c->stay || !(c->tags & old) == !(c->tags & new))
			continue;
		if (c->tags & new) {
			struct wlr_box from = c->geom;
			from.x += dx;
			animstart(c, c->anim.active ? c->anim.cur : from, 0);
		} else {
			wlr_scene_node_set_enabled(&c->scene->node, 1);
			/* a swipe may have moved it already */
			animstart(c, c->anim.cur.width > 0 ? c->anim.cur : c->geom, -dx);
		}
		c->anim.freq = 2.0 * PI / slidems;
		c->anim.damp = 1.0; /* no bounce between tags */
	}
}

void
tile(Monitor *m)
{
	int mw, my, ty, x, y, w, h, gap;
	int i, n = 0;
	float mweight = 0.0f, tweight = 0.0f;
	Client *c;

	wl_list_for_each(c, &clients, link)
		if (VISIBLEON(c, m) && !c->isfloating && !c->isfullscreen)
			n++;
	if (n == 0)
		return;
	gap = n == 1 ? onegappx : gappx;
	x = m->w.x + gap;
	y = m->w.y + gap;
	w = m->w.width - gap; /* each cell ends in a gap */
	h = m->w.height - gap;

	if (n > m->nmaster)
		mw = m->nmaster ? (int)roundf((float)w * m->mfact) : 0;
	else
		mw = w;

	i = 0;
	wl_list_for_each(c, &clients, link) {
		if (!VISIBLEON(c, m) || c->isfloating || c->isfullscreen)
			continue;
		if (i < m->nmaster)
			mweight += c->cfact;
		else
			tweight += c->cfact;
		i++;
	}
	if (mweight <= 0.0f) mweight = 1.0f;
	if (tweight <= 0.0f) tweight = 1.0f;

	i = 0;
	my = ty = 0;
	wl_list_for_each(c, &clients, link) {
		if (!VISIBLEON(c, m) || c->isfloating || c->isfullscreen)
			continue;
		if (i < m->nmaster) {
			int rem = MIN(n, m->nmaster) - i;
			int ch = rem == 1 ? h - my : (int)((c->cfact / mweight) * (float)h);
			resize(c, (struct wlr_box){.x = x, .y = y + my,
				.width = mw - gap, .height = ch - gap}, 0);
			my += c->geom.height + gap;
		} else {
			int rem = n - i;
			int ch = rem == 1 ? h - ty : (int)((c->cfact / tweight) * (float)h);
			resize(c, (struct wlr_box){.x = x + mw, .y = y + ty,
				.width = w - mw - gap, .height = ch - gap}, 0);
			ty += c->geom.height + gap;
		}
		i++;
	}
}

void
togglebar(const Arg *arg) {
	DwlIpcOutput *ipc_output;

	if (!selmon)
		return;
	wl_list_for_each(ipc_output, &selmon->dwl_ipc_outputs, link)
		zdwl_ipc_output_v2_send_toggle_visibility(ipc_output->resource);
}

void
togglefloating(const Arg *arg)
{
	Client *sel = focustop(selmon);
	/* return if fullscreen */
	if (sel && !(sel->tags & SPACEMASK))
		setfloating(sel, !sel->isfloating);
}

void
togglefullscreen(const Arg *arg)
{
	Client *sel = focustop(selmon);
	if (sel)
		setfullscreen(sel, !sel->isfullscreen);
}

void
toggletag(const Arg *arg)
{
	uint32_t newtags;
	Client *sel = focustop(selmon);
	if (!sel || sel->space || !(newtags = (sel->tags & TAGMASK) ^ (arg->ui & TAGMASK)))
		return;

	sel->tags = newtags;
	focusclient(focustop(selmon), NULL, 1);
	arrange(selmon);
	printstatus();
}

void
toggleview(const Arg *arg)
{
	uint32_t newtagset;

	if (spaceshown(selmon)) { /* a space is always alone */
		view(arg);
		return;
	}
	if (!(newtagset = selmon ? selmon->tagset[selmon->seltags] ^ (arg->ui & TAGMASK) : 0))
		return;

	selmon->tagset[selmon->seltags] = newtagset;
	tagsync(selmon);
	focusclient(focustop(selmon), NULL, 1);
	arrange(selmon);
	printstatus();
}

void
unlocksession(struct wl_listener *listener, void *data)
{
	SessionLock *lock = wl_container_of(listener, lock, unlock);
	destroylock(lock, 1);
}

void
unmaplayersurfacenotify(struct wl_listener *listener, void *data)
{
	LayerSurface *l = wl_container_of(listener, l, unmap);
	struct wl_list *prev = l->link.prev;

	if (l->blur || l->fade)
		ghostcreate(l->mon, l->scene, l->blur, 1);
	l->fading = 0;
	l->mapped = 0;
	wlr_scene_node_set_enabled(&l->scene->node, 0);
	/* Arrange the others without this surface: wlroots forgets its configures
	 * right after unmapping it, so it couldn't acknowledge one sent now */
	wl_list_remove(&l->link);
	if (l->layer_surface->output && (l->mon = l->layer_surface->output->data))
		arrangelayers(l->mon);
	wl_list_insert(prev, &l->link);
	if (l->layer_surface->surface == seat->keyboard_state.focused_surface)
		focusclient(focustop(selmon), NULL, 1);
	if (l->mon)
		spacebar(l->mon);
	spaceedge(); /* the pointer may have left the menu bar meanwhile */
	motionnotify(0, NULL, 0, 0, 0, 0);
}

void
unmapnotify(struct wl_listener *listener, void *data)
{
	/* Called when the surface is unmapped, and should no longer be shown. */
	Client *c = wl_container_of(listener, c, unmap);
	if (c == grabc) {
		cursor_mode = CurNormal;
		grabc = NULL;
	}
	if (c == focused_client)
		focused_client = NULL;
	titleforget(c);
	missionforget(c);

	if (!client_is_unmanaged(c)) {
		if (c->anim.genie)
			genieend(c->anim.genie);
		if (c->anim.snap)
			wlr_scene_node_destroy(&c->anim.snap->node);
		c->anim.snap = NULL;
		dropold(c);
		if (c->mon && VISIBLEON(c, c->mon))
			ghostframe(c, ghostcreate(c->mon, c->scene, c->blur->node.enabled ? c->blur : NULL, 0));
		wl_list_remove(&c->link);
		if (c->space)
			spaceclose(c);
		setmon(c, NULL, 0);
		wl_list_remove(&c->flink);
	} else if (client_wants_focus(c)) {
		focusclient(focustop(selmon), NULL, 1);
	}

	if (c->foreign_toplevel_handle) {
		wlr_ext_foreign_toplevel_handle_v1_destroy(c->foreign_toplevel_handle);
		c->foreign_toplevel_handle = NULL;
	}
	dockremove(c);
	wlr_scene_node_destroy(&c->image_capture_scene->tree.node);
	c->image_capture_scene = NULL;
	c->image_capture_source = NULL;
	c->image_capture_tree = NULL;
	c->popups = NULL;
	if (c->shadow) /* may be outside of c->scene */
		wlr_scene_node_destroy(&c->shadow->node);
	c->shadow = NULL;
	memset(&c->anim, 0, sizeof(c->anim));
	wlr_scene_node_destroy(&c->scene->node);
	titledrop(c);
	client_surface(c)->data = NULL;
	printstatus();
	motionnotify(0, NULL, 0, 0, 0, 0);
}

void
updatemons(struct wl_listener *listener, void *data)
{
	/*
	 * Called whenever the output layout changes: adding or removing a
	 * monitor, changing an output's mode or position, etc. This is where
	 * the change officially happens and we update geometry, window
	 * positions, focus, and the stored configuration in wlroots'
	 * output-manager implementation.
	 */
	struct wlr_output_configuration_v1 *config
			= wlr_output_configuration_v1_create();
	Client *c;
	LayerSurface *l, *tmp;
	struct wlr_output_configuration_head_v1 *config_head;
	Monitor *m;
	struct wlr_box old;
	size_t i;

	missionkill();
	if (lockfade)
		lockshow();
	/* First remove from the layout the disabled monitors */
	wl_list_for_each(m, &mons, link) {
		if (m->wlr_output->enabled)
			continue;
		config_head = wlr_output_configuration_head_v1_create(config, m->wlr_output);
		config_head->state.enabled = 0;
		if (m->asleep)
			continue;

		/* Remove this output from the layout to avoid cursor enter inside it */
		wlr_output_layout_remove(output_layout, m->wlr_output);
		/* Its layer surfaces would stay where they are in the layout */
		for (i = 0; i < LENGTH(m->layers); i++) {
			wl_list_for_each_safe(l, tmp, &m->layers[i], link)
				wlr_layer_surface_v1_destroy(l->layer_surface);
		}
		closemon(m);
		m->m = m->w = (struct wlr_box){0};
	}
	/* Insert outputs that need to */
	wl_list_for_each(m, &mons, link) {
		if (m->wlr_output->enabled
				&& !wlr_output_layout_get(output_layout, m->wlr_output))
			wlr_output_layout_add_auto(output_layout, m->wlr_output);
	}

	/* Now that we update the output layout we can get its box */
	wlr_output_layout_get_box(output_layout, NULL, &sgeom);

	wlr_scene_node_set_position(&root_bg->node, sgeom.x, sgeom.y);
	wlr_scene_rect_set_size(root_bg, sgeom.width, sgeom.height);

	wl_list_for_each(m, &mons, link) {
		if (!m->wlr_output->enabled)
			continue;
		config_head = wlr_output_configuration_head_v1_create(config, m->wlr_output);

		/* Get the effective monitor geometry to use for surfaces */
		old = m->m;
		wlr_output_layout_get_box(output_layout, m->wlr_output, &m->m);
		m->w = m->m;
		wlr_scene_output_set_position(m->scene_output, m->m.x, m->m.y);

		wlr_scene_node_set_position(&m->wallblur->node, m->m.x, m->m.y);
		wlr_scene_optimized_blur_set_size(m->wallblur, m->m.width, m->m.height);

		if (m->lock_surface) {
			struct wlr_scene_tree *scene_tree = m->lock_surface->surface->data;
			wlr_scene_node_set_position(&scene_tree->node, m->m.x, m->m.y);
			wlr_session_lock_surface_v1_configure(m->lock_surface, m->m.width, m->m.height);
		}

		/* Calculate the effective monitor geometry to use for clients */
		arrangelayers(m);
		/* Don't move clients to the left output when plugging monitors */
		arrange(m);
		/* make sure fullscreen clients have the right size, and that
		 * floating clients move with their monitor */
		wl_list_for_each(c, &clients, link) {
			if (c->mon != m)
				continue;
			if (c->isfullscreen)
				resize(c, m->m, 0);
			else if ((c->isfloating || !layoutof(c)->arrange) && !wlr_box_empty(&old)
					&& (m->m.x != old.x || m->m.y != old.y))
				resize(c, (struct wlr_box){.x = c->geom.x + m->m.x - old.x,
						.y = c->geom.y + m->m.y - old.y,
						.width = c->geom.width, .height = c->geom.height}, 0);
		}

		/* Try to re-set the gamma LUT when updating monitors,
		 * it's only really needed when enabling a disabled output, but meh. */
		m->gamma_lut_changed = 1;

		config_head->state.x = m->m.x;
		config_head->state.y = m->m.y;

		if (!selmon) {
			selmon = m;
		}
	}

	if (selmon && selmon->wlr_output->enabled) {
		wl_list_for_each(c, &clients, link) {
			if (!c->mon && client_surface(c)->mapped)
				setmon(c, selmon, c->tags);
		}
		focusclient(focustop(selmon), NULL, 1);
		if (selmon->lock_surface) {
			client_notify_enter(selmon->lock_surface->surface,
					wlr_seat_get_keyboard(seat));
			client_activate_surface(selmon->lock_surface->surface, 1);
		}
	}

	penplace();

	/* FIXME: figure out why the cursor image is at 0,0 after turning all
	 * the monitors on.
	 * Move the cursor image where it used to be. It does not generate a
	 * wl_pointer.motion event for the clients, it's only the image what it's
	 * at the wrong position after all. */
	wlr_cursor_move(cursor, NULL, 0, 0);

	wlr_output_manager_v1_set_configuration(output_mgr, config);

	wl_list_for_each(m, &mons, link)
		applypanelcolor(m->wlr_output);
}

void
updatetitle(struct wl_listener *listener, void *data)
{
	Client *c = wl_container_of(listener, c, set_title);
	if (c == focustop(c->mon))
		printstatus();

	if (c->foreign_toplevel_handle) {
		struct wlr_ext_foreign_toplevel_handle_v1_state foreign_toplevel_state = {
			.app_id = client_get_appid(c),
			.title = client_get_title(c),
		};
		wlr_ext_foreign_toplevel_handle_v1_update_state(c->foreign_toplevel_handle,
				&foreign_toplevel_state);
	}
	if (c->dock.handle)
		wlr_foreign_toplevel_handle_v1_set_title(c->dock.handle, client_get_title(c));
}

void
urgent(struct wl_listener *listener, void *data)
{
	struct wlr_xdg_activation_v1_request_activate_event *event = data;
	Client *c = NULL;
	toplevel_from_wlr_surface(event->surface, &c, NULL);
	if (!c || c == focustop(selmon))
		return;

	c->isurgent = 1;
	printstatus();

	if (client_surface(c)->mapped)
		client_set_border_color(c, urgentcolor);
}

void
view(const Arg *arg)
{
	uint32_t tags = viewable(arg->ui);

	if (selmon)
		viewmon(selmon, tags ? tags : selmon->tagset[selmon->seltags ^ 1]);
}

void
viewmon(Monitor *m, uint32_t tags)
{
	uint32_t old = m->tagset[m->seltags];
	int right;

	if (tags == old)
		return;
	right = spaceorder(tags) > spaceorder(old);
	m->seltags ^= 1; /* toggle sel tagset */
	m->tagset[m->seltags] = tags;
	tagsync(m);
	missionside(m, right);
	if (m == selmon)
		focusclient(focustop(m), NULL, 1);
	arrange(m);
	slideview(m, old, right);
	printstatus();
}

void
virtualkeyboard(struct wl_listener *listener, void *data)
{
	struct wlr_virtual_keyboard_v1 *kb = data;
	/* virtual keyboards shouldn't share keyboard group */
	KeyboardGroup *group = createkeyboardgroup();
	group->virtual_keyboard = &kb->keyboard;
	/* Set the keymap to match the group keymap */
	wlr_keyboard_set_keymap(&kb->keyboard, group->wlr_group->keyboard.keymap);
	LISTEN(&kb->keyboard.base.events.destroy, &group->destroy, destroykeyboardgroup);

	/* Add the new keyboard to the group */
	wlr_keyboard_group_add_keyboard(group->wlr_group, &kb->keyboard);
	wlr_seat_set_capabilities(seat, seat->capabilities | WL_SEAT_CAPABILITY_KEYBOARD);
}

void
virtualpointer(struct wl_listener *listener, void *data)
{
	struct wlr_virtual_pointer_v1_new_pointer_event *event = data;
	struct wlr_input_device *device = &event->new_pointer->pointer.base;

	wlr_cursor_attach_input_device(cursor, device);
	if ((device->data = event->suggested_output))
		wlr_cursor_map_input_to_output(cursor, device, event->suggested_output);
	wlr_seat_set_capabilities(seat, seat->capabilities | WL_SEAT_CAPABILITY_POINTER);
}

Monitor *
xytomon(double x, double y)
{
	struct wlr_output *o = wlr_output_layout_output_at(output_layout, x, y);
	return o ? o->data : NULL;
}

void
xytonode(double x, double y, struct wlr_surface **psurface,
		Client **pc, LayerSurface **pl, double *nx, double *ny)
{
	struct wlr_scene_node *node;
	struct wlr_surface *surface = NULL;
	struct wlr_scene_surface *scene_surface;
	Client *c = NULL, *title;
	int layer;

	if (pc) *pc = NULL;
	if (pl) *pl = NULL;
	for (layer = NUM_LAYERS - 1; !surface && layer >= (locked ? LyrBlock : 0); layer--) {
		int i = !topup ? layer : layer == LyrFS ? LyrTop : layer == LyrTop ? LyrFS : layer;
		if (layer == LyrIMPopup ||
				!(node = wlr_scene_node_at(&layers[i]->node, x, y, nx, ny)))
			continue;

		if ((title = titleat(node)) && !title->anim.out) {
			if (psurface) *psurface = NULL;
			if (pc) *pc = title;
			if (pl) *pl = NULL;
			return;
		}
		if (node->type == WLR_SCENE_NODE_BUFFER && (scene_surface =
				wlr_scene_surface_try_from_buffer(wlr_scene_buffer_from_node(node))))
			surface = scene_surface->surface;
		/* windows sliding out are already gone as far as input is concerned */
		if (surface && toplevel_from_wlr_surface(surface, &c, NULL) >= 0
				&& c && c->anim.out)
			surface = NULL;
		c = NULL;
	}

	if (psurface) *psurface = surface;
	toplevel_from_wlr_surface(surface, pc, pl);
}

void
zoom(const Arg *arg)
{
	Client *c, *sel = focustop(selmon);

	if (!sel || !selmon || !selmon->lt[selmon->sellt]->arrange || sel->isfloating)
		return;

	/* Search for the first tiled window that is not sel, marking sel as
	 * NULL if we pass it along the way */
	wl_list_for_each(c, &clients, link) {
		if (VISIBLEON(c, selmon) && !c->isfloating) {
			if (c != sel)
				break;
			sel = NULL;
		}
	}

	/* Return if no other tiled window was found */
	if (&c->link == &clients)
		return;

	/* If we passed sel, move c to the front; otherwise, move sel to the
	 * front */
	if (!sel)
		sel = c;
	wl_list_remove(&sel->link);
	wl_list_insert(&clients, &sel->link);

	focusclient(sel, NULL, 1);
	arrange(selmon);
}

#ifdef XWAYLAND
void
activatex11(struct wl_listener *listener, void *data)
{
	Client *c = wl_container_of(listener, c, activate);
	struct wlr_surface *surface = client_surface(c);

	/* Only "managed" windows can be activated */
	if (client_is_unmanaged(c))
		return;

	/* The X11 input focus goes with the keyboard focus: a client that
	 * doesn't have it is marked urgent, as with xdg-activation */
	if (c == focustop(selmon)) {
		wlr_xwayland_surface_activate(c->surface.xwayland, 1);
		return;
	}

	c->isurgent = 1;
	printstatus();

	if (surface && surface->mapped)
		client_set_border_color(c, urgentcolor);
}

void
associatex11(struct wl_listener *listener, void *data)
{
	Client *c = wl_container_of(listener, c, associate);

	LISTEN(&client_surface(c)->events.map, &c->map, mapnotify);
	LISTEN(&client_surface(c)->events.unmap, &c->unmap, unmapnotify);
}

void
configurex11(struct wl_listener *listener, void *data)
{
	Client *c = wl_container_of(listener, c, configure);
	struct wlr_xwayland_surface_configure_event *event = data;
	if (!client_surface(c) || !client_surface(c)->mapped
			|| client_is_unmanaged(c) || !c->mon) {
		wlr_xwayland_surface_configure(c->surface.xwayland,
				event->x, event->y, event->width, event->height);
		return;
	}
	if (c->isfullscreen) {
		/* It keeps the whole monitor, and is told so */
		resize(c, c->mon->m, 0);
	} else if ((c->isfloating && c != grabc) || !layoutof(c)->arrange) {
		int w = event->width + c->bw * 2;
		int h = event->height + c->bw * 2 + c->th;
		/* alwayscenter: programs may choose their size, not their place */
		int x = c->geom.x + (c->geom.width - w) / 2;
		int y = c->geom.y + (c->geom.height - h) / 2;
		resize(c, (struct wlr_box){.x = x, .y = y, .width = w, .height = h}, 0);
	} else {
		arrange(c->mon);
	}
}

void
createnotifyx11(struct wl_listener *listener, void *data)
{
	struct wlr_xwayland_surface *xsurface = data;
	Client *c;

	/* Allocate a Client for this surface */
	c = xsurface->data = ecalloc(1, sizeof(*c));
	c->surface.xwayland = xsurface;
	c->type = X11;
	c->bw = client_is_unmanaged(c) ? 0 : borderpx;
	c->cfact = 1.0f;
	c->scratchkey = 0;

	/* Listen to the various events it can emit */
	LISTEN(&xsurface->events.associate, &c->associate, associatex11);
	LISTEN(&xsurface->events.destroy, &c->destroy, destroynotify);
	LISTEN(&xsurface->events.dissociate, &c->dissociate, dissociatex11);
	LISTEN(&xsurface->events.request_activate, &c->activate, activatex11);
	LISTEN(&xsurface->events.request_configure, &c->configure, configurex11);
	LISTEN(&xsurface->events.request_fullscreen, &c->fullscreen, fullscreennotify);
	LISTEN(&xsurface->events.set_geometry, &c->set_geometry, setgeometryx11);
	LISTEN(&xsurface->events.set_hints, &c->set_hints, sethints);
	LISTEN(&xsurface->events.set_title, &c->set_title, updatetitle);
}

void
dissociatex11(struct wl_listener *listener, void *data)
{
	Client *c = wl_container_of(listener, c, dissociate);
	wl_list_remove(&c->map.link);
	wl_list_remove(&c->unmap.link);
}

void
setgeometryx11(struct wl_listener *listener, void *data)
{
	Client *c = wl_container_of(listener, c, set_geometry);

	if (!client_is_unmanaged(c) || !client_surface(c)
			|| !client_surface(c)->mapped)
		return;

	client_get_geometry(c, &c->geom);
	wlr_scene_node_set_position(&c->scene->node, c->geom.x, c->geom.y);
}

void
sethints(struct wl_listener *listener, void *data)
{
	Client *c = wl_container_of(listener, c, set_hints);
	struct wlr_surface *surface = client_surface(c);
	if (c == focustop(selmon) || client_is_unmanaged(c)
			|| !c->surface.xwayland->hints)
		return;

	c->isurgent = xcb_icccm_wm_hints_get_urgency(c->surface.xwayland->hints);
	printstatus();

	if (c->isurgent && surface && surface->mapped)
		client_set_border_color(c, urgentcolor);
}

void
xwaylandready(struct wl_listener *listener, void *data)
{
	struct wlr_xcursor *xcursor;

	/* assign the one and only seat */
	wlr_xwayland_set_seat(xwayland, seat);

	/* Set the default XWayland cursor to match the rest of dwl. */
	if ((xcursor = wlr_xcursor_manager_get_xcursor(cursor_mgr, "default", 1)))
		wlr_xwayland_set_cursor(xwayland, wlr_xcursor_image_get_buffer(xcursor->images[0]),
				xcursor->images[0]->hotspot_x, xcursor->images[0]->hotspot_y);
}
#endif

int
main(int argc, char *argv[])
{
	char *startup_cmd = NULL;
	int c;

	while ((c = getopt(argc, argv, "s:hdv")) != -1) {
		if (c == 's')
			startup_cmd = optarg;
		else if (c == 'd')
			log_level = WLR_DEBUG;
		else if (c == 'v')
			die("dwl " VERSION);
		else
			goto usage;
	}
	if (optind < argc)
		goto usage;

	/* Wayland requires XDG_RUNTIME_DIR for creating its communications socket */
	if (!getenv("XDG_RUNTIME_DIR"))
		die("XDG_RUNTIME_DIR must be set");
	setup();
	run(startup_cmd);
	cleanup();
	return EXIT_SUCCESS;

usage:
	die("Usage: %s [-v] [-d] [-s startup command]", argv[0]);
}

void
unblocksigs(void)
{
	sigset_t set;
	sigemptyset(&set);
	sigprocmask(SIG_SETMASK, &set, NULL);
}

void
nextkblayout(const Arg *arg)
{
	struct wlr_keyboard *kb = &kb_group->wlr_group->keyboard;
	xkb_layout_index_t n, cur;
	if (!kb->keymap || !kb->xkb_state || (n = xkb_keymap_num_layouts(kb->keymap)) < 2)
		return;
	cur = xkb_state_serialize_layout(kb->xkb_state, XKB_STATE_LAYOUT_EFFECTIVE);
	wlr_keyboard_notify_modifiers(kb, kb->modifiers.depressed,
			kb->modifiers.latched, kb->modifiers.locked, (cur + 1) % n);
}

int
kblayoutsig(int signo, void *data)
{
	nextkblayout(NULL);
	return 0;
}
