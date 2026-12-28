/* Taken from https://github.com/djpohly/dwl/issues/466 */
#define COLOR(hex)                                                             \
  {((hex >> 24) & 0xFF) / 255.0f, ((hex >> 16) & 0xFF) / 255.0f,               \
   ((hex >> 8) & 0xFF) / 255.0f, (hex & 0xFF) / 255.0f}
/* appearance */
static const int sloppyfocus = 0; /* focus follows mouse */
static const char penscreen[] = "eDP"; /* graphics tablets draw only on this screen (start of its name) */
static const int monfollow = 1; /* shortcuts, launcher and Dock go to the monitor the pointer enters */
static const int edgeholdms = 0; /* between two monitors the pointer can stop at the edge, so the Dock and the menu bar are easier to hit; */
static const int edgepush = 0;   /* it crosses after pushing on this long and this many pixels. 0 and 0: no stop (250 and 100 was too slow) */
static const int bypass_surface_visibility =
    0; /* 1 means idle inhibitors will disable idle tracking even if it's
          surface isn't visible  */
static const unsigned int borderpx = 0; /* border pixel of windows */
static const int titlepx = 26;          /* title bar with the 3 buttons */
static const char titlefont[] =
    "Inter Medium 10"; /* its text: process name (PID) */
static const int edgeout =
    8; /* drag a floating window's edge to resize it: grip outside it */
static const int edgein = 3; /* and inside it, px */
static const int edgecorner =
    22;                      /* how far the corners reach along the sides */
static const int gappx = 12; /* gap around windows */
static const int onegappx = 0; /* the same while a desktop has only one window */
static const int cornerradius = 14; /* window corner radius, 0 = square */
/* springs: the time is the period (macOS uses about 0.4-0.5 s), a damping of 1
 * never overshoots, lower values bounce more */
static const int animms =
    150; /* windows moving and opening, 0 = no animations */
static const int slidems = 150;      /* sliding between tags */
static const double movedamp = 0.92; /* a hint of give, no visible bounce */
static const double opendamp = 1.0;  /* opening: smooth, no wobble */
static const double openscale =
    0.80; /* windows grow from this size when they open */
static const double closescale =
    0.86; /* and shrink to this one when they close (macOS: slight) */
static const double minscale =
    0.12; /* neck of the genie, part of the window width */
static const int fadems = 320, closems = 460, minms = 640, menums = 320;
static const int blendms = 180; /* old contents blend into the resized ones */
static const int missionms =
    360; /* Mission Control opening and closing, see mission.h */
static const double swipewide = 420,
                    swipehigh = 220; /* finger travel for a whole desktop, and
                                        for the whole way to Mission Control */
static const int barms =
    240; /* full screen: menu bar and title bar sliding in, see space.h */
static const char switchfile[] = ".config/deskswitches"; /* in $HOME; see loadswitches() */
static const char nightfile[] =
    ".cache/nightshift";       /* Night Shift, see panelcolor.h */
static const int waitms = 360; /* longest wait for a window to redraw */
/* Floorp draws its page in subsurfaces and needs longer. Without the wait the free place is black for a moment */
static const int innerwaitms = 1500; /* longest wait for such a window */
static const int innerholdms = 120; /* and time for the page itself, after the window has its new size */
static const float glassalpha =
    0.85f;                      /* usual opacity of translucent windows */
static const int menudrop = 50; /* menus drop down by this many px */
static const double floatw =
    0.70; /* size of floating windows that ask for (nearly) */
static const double floath = 0.72; /* the whole screen, e.g. the file manager */
static const int shadowblur = 18;  /* window shadows, 0 = off */
static const int shadowy = 8;      /* shadow vertical offset */
static const int blurpasses = 3; /* the wallpaper is blurred once and cached */
static const int blurradius = 5; /* 0 = no blur */
/* a floating window over a video or other steady movement shows the blurred
 * wallpaper after this many ms, 0 = always blur live (3x the GPU load).
 * Keep 0: the wallpaper showing through instead of the video looks broken */
static const int blurbusyms = 0;
/* bars and menus that get the glass effect and fades */
static const char *const glasslayers[] = {"waybar", "rofi", "notifications",
                                          "dock"};
/* glass layers that blur the windows behind them live (menus, Control Center),
 * like macOS; the others show the cached wallpaper blur. Live blur is only
 * drawn while such a layer is mapped. */
static const char *const liveglasslayers[] = {"rofi", "notifications", "dock"};
static const float shadowcolor[] = COLOR(0x00000073);
/* notification banners get a shadow too; noteinset = the clear rows above the
 * banner in its surface. They slide in from the right
 * (macbar/Notifications.qml) */
/* shadow window of the bar's glass panels: fades and moves along with them */
static const char fadelayer[] = "macbar-shadow";
static const char notelayer[] = "notifications";
static const float noteshadow = 0.32f;
static const int noteinset = 0, noteradius = 22;
static const unsigned int snap = 30; /* snap pixel */
/* most redraws per second apps may do in each power mode, 0 = as fast as the
 * screen. Animations and the pointer always run at full speed. */
static const char powermodefile[] = "/run/power-mode"; /* written by rapl-cap */
static const int batteryfps = 0;
static const int saverfps = 30;
static const int lockms = 420, wakems = 500; /* lock screen fades in and out; screen wakes from black */
static const int wallms = 700; /* blend to a new wallpaper and its colours */
/* these four are replaced at runtime by ~/.cache/theme/dwl */
static float rootcolor[] = COLOR(0x1c1c1eff);
static float bordercolor[] = COLOR(0x3a3a3cff);
static float focuscolor[] = COLOR(0x0a84ffff);
static float glowcolor[] = COLOR(0x00000073); /* shadow of the focused window */
static const float urgentcolor[] = COLOR(0xff453aff);
/* full screen (space.h): the layers of the menu bar, the Dock, and the one that
 * is there while one of their menus is open */
static const char barlayer[] = "waybar", docklayer[] = "dock",
                  catchlayer[] = "macbar-catcher";
static const int dockms = 900; /* the Dock has slid out after this time */
/* windows that open over a full screen one, like dialogs; others go to the
 * desktop */
static const char *const overspace[] = {"satty", "barpop", "NautilusPreviewer"};
/* This conforms to the xdg-protocol. Set the alpha to zero to restore the old
 * behavior */
static const float fullscreen_bg[] = {0.0f, 0.0f, 0.0f, 1.0f};

/* Panel colour correction (see panelcolor.h): linear sRGB -> AUO B140HAN02.4,
 * from the panel's EDID primaries, at 80% strength to limit clipping.
 * Super+H toggles it. */
static const double panelctm[9] = {
    1.12322,  -0.23657, 0.11335, -0.05462, 1.17299,
    -0.11837, -0.06167, 0.05165, 1.01002,
};

/* tagging - TAGCOUNT must be no greater than 31 */
#define TAGCOUNT (9)

/* logging */
static int log_level = WLR_ERROR;

/* NOTE: ALWAYS keep a rule declared even if you don't use rules (e.g leave at
 * least one example) */
static const Rule rules[] = {
    /* app_id             title       tags mask     isfloating   monitor
       scratchkey */
    {"ONLYOFFICE", NULL, 1 << 3, 0, -1, 0},
    {"floorp", NULL, 1 << 1, 0, -1, 0},
    {"floorp", "Open File", 0, 1, -1, 0},
    {"floorp", "Save File", 0, 1, -1, 0},
    {"floorp", "File Upload", 0, 1, -1, 0},
    {"floorp", "Choose Files", 0, 1, -1, 0},
    {"vesktop", NULL, 1 << 7, 0, -1, 0},
    {"cz.viceverse.serein", NULL, 1 << 7, 0, -1, 0},
    {"Element", NULL, 1 << 8, 0, -1, 0},
    {"org.gnome.Nautilus", NULL, 0, 0, -1, 0}, /* fills an empty desktop, shares it by the layout */
    {"spotify-dashboard", NULL, 0, 1, -1, 0},
    {NULL, "Spotify Dashboard", 0, 1, -1, 0},
    {"Spotify", NULL, 1 << 8, 0, -1, 0},
    {"spotify", NULL, 1 << 8, 0, -1, 0},
    {"xdg-desktop-portal-gtk", NULL, 0, 1, -1, 0},
    {"xdg-desktop-portal", NULL, 0, 1, -1, 0},
    {NULL, "spterm", 0, 1, -1, 'y'},
    {"spterm", NULL, 0, 1, -1, 'y'},
    {NULL, "spfm", 0, 1, -1, 'u'},
    {"spfm", NULL, 0, 1, -1, 'u'},
    {"keepassxc", NULL, 0, 1, -1, 'x'},
    {NULL, "keepassxc", 0, 1, -1, 'x'},
    {"barpop", NULL, 0, 1, -1, 0}, /* calendar under the clock */
    {"org.gnome.NautilusPreviewer", NULL, 0, 1, -1, 0}, /* Quick Look */
    /* calculators; the Calculator (org.gnome.Calculator) has a fixed size and floats by itself */
    {"org.gnome.Calculator", NULL, 0, 1, -1, 0},
    {"fx-991", NULL, 0, 1, -1, 0},     /* CASIO emulator (wine) */
    {"termcalc", NULL, 0, 1, -1, 0},   /* Super+= */
    {"qalculate", NULL, 0, 1, -1, 0},
    {"satty", NULL, 0, 1, -1, 0},                       /* screenshot editor */
    {"Gimp_EXAMPLE", NULL, 0, 1, -1, 0},
};

/* layout(s); Alt+Space goes through them in this order */
static const Layout layouts[] = {
    /* symbol     arrange function */
    {"[]=", tile},
    {"[@]", spiral},   /* fibonacci.h */
    {"[\\]", dwindle}, /* fibonacci.h */
    {"><>", NULL}, /* no layout function means floating behavior */
    {"[M]", monocle},
};
/* the layout each tag starts with, e.g. [0] = &layouts[3] makes tag 1 floating;
 * tags that are not listed start with the one of the monitor rule below */
static const Layout *const taglayouts[TAGCOUNT] = {
    [0] = NULL,
};

/* monitors; &layouts[1]: every tag starts with spiral */
static const MonitorRule monrules[] = {
    {NULL, 0.50f, 1, 1, &layouts[1], WL_OUTPUT_TRANSFORM_NORMAL, -1, -1},
};

/* keyboard */
static const struct xkb_rule_names xkb_rules = {
    .rules = "evdev",
    .model = "pc105",
    .layout = "us,ara",
    .variant = "",
    .options = "grp:rctrl_rshift_toggle,caps:escape",
};

static const int repeat_rate = 25;
static const int repeat_delay = 600;

/* Trackpad */
static const int tap_to_click = 1;
static const int tap_and_drag = 1;
static const int drag_lock = 1;
static const int natural_scrolling = 0;
static const int disable_while_typing = 1;
static const int left_handed = 0;
static const int middle_button_emulation = 0;
static const enum libinput_config_scroll_method scroll_method =
    LIBINPUT_CONFIG_SCROLL_2FG;
static const enum libinput_config_click_method click_method =
    LIBINPUT_CONFIG_CLICK_METHOD_BUTTON_AREAS;
static const uint32_t send_events_mode = LIBINPUT_CONFIG_SEND_EVENTS_ENABLED;
static const enum libinput_config_accel_profile accel_profile =
    LIBINPUT_CONFIG_ACCEL_PROFILE_ADAPTIVE;
static const double accel_speed = 0.0;
static const enum libinput_config_tap_button_map button_map =
    LIBINPUT_CONFIG_TAP_MAP_LRM;

#define MODKEY WLR_MODIFIER_ALT
#define SUPKEY WLR_MODIFIER_LOGO

#define TAGKEYS(KEY, TAG)                                                      \
  {MODKEY, KEY, view, {.ui = 1 << TAG}},                                       \
      {MODKEY | WLR_MODIFIER_CTRL, KEY, toggleview, {.ui = 1 << TAG}},         \
      {MODKEY | WLR_MODIFIER_SHIFT, KEY, tag, {.ui = 1 << TAG}}, {             \
    MODKEY | WLR_MODIFIER_CTRL | WLR_MODIFIER_SHIFT, KEY, toggletag, {         \
      .ui = 1 << TAG                                                           \
    }                                                                          \
  }

/* helper for spawning shell commands */
#define SHCMD(cmd)                                                             \
  {                                                                            \
    .v = (const char *[]) { "/bin/sh", "-c", cmd, NULL }                       \
  }

/* commands */
static const char *termcmd[] = {"st", NULL};
static const char *wmenucmd[] = {"/home/tofix/.local/bin/launcher", NULL};

/* Scratchpads */
static const char *scratchpad_term[] = {"y",  "st",     "-n", "spterm",
                                        "-g", "120x34", NULL};
static const char *scratchpad_fm[] = {"u", "/home/tofix/.local/bin/spf-term",
                                      NULL};
static const char *scratchpad_keep[] = {"x", "keepassxc", NULL};

/* Audio controls */
static const char *volup[] = {"amixer", "-q", "set", "Master", "5%+", NULL};
static const char *voldown[] = {"amixer", "-q", "set", "Master", "5%-", NULL};
static const char *voltoggle[] = {"amixer", "-q",     "set",
                                  "Master", "toggle", NULL};
static const char *micmute[] = {"amixer", "set", "Capture", "toggle", NULL};

/* Media controls */
static const char *mediaplay[] = {"/home/tofix/.local/bin/media", "play-pause",
                                  NULL};
static const char *mediastop[] = {"/home/tofix/.local/bin/media", "stop", NULL};
static const char *mediaprev[] = {"/home/tofix/.local/bin/media", "previous",
                                  NULL};
static const char *medianext[] = {"/home/tofix/.local/bin/media", "next", NULL};

/* Brightness */
static const char *brightup[] = {"brightnessctl", "set", "5%+", NULL};
static const char *brightdown[] = {"brightnessctl", "set", "5%-", NULL};
static const char *kbdlightup[] = {"brightnessctl", "-d", "*kbd_backlight*",
                                   "set",           "+1", NULL};
static const char *kbdlightdown[] = {"brightnessctl", "-d", "*kbd_backlight*",
                                     "set",           "1-", NULL};

/* Screenshots */
static const char *screenshot_full[] = {"/home/tofix/.local/bin/shot-full",
                                        NULL};
static const char *screenshot_sel[] = {"/home/tofix/.local/bin/shot-area",
                                       NULL};
static const char *screenshot_win[] = {"/home/tofix/.local/bin/shot-window",
                                       NULL};
/* Power & Hardware */
static const char *suspendcmd[] = {"systemctl", "suspend", NULL};
static const char *hibernatecmd[] = {"systemctl", "hibernate", NULL};
static const char *btoggle[] = {"rfkill", "toggle", "bluetooth", NULL};
static const char *wifitoggle[] = {"rfkill", "toggle", "wifi", NULL};
static const char *lockcmd[] = {"/home/tofix/.local/bin/lock.sh", NULL};

/* Apps from sxhkd */
static const char *browsercmd[] = {"floorp", NULL};
static const char *mailcmd[] = {"st", "-e", "aerc", NULL};
static const char *calculatorcmd[] = {"qalculate-gtk", NULL};
static const char *thunarcmd[] = {"nautilus", "--new-window", NULL};
static const char *codecmd[] = {"code", NULL};
static const char *nvimcmd[] = {"st", "-e", "nvim", NULL};
static const char *spotifycmd[] = {"st", "-e", "ncspot", NULL};
static const char *telegramcmd[] = {"/home/tofix/.local/bin/webapp",
                                    "https://web.telegram.org/a/", NULL};
static const char *discordcmd[] = {"serein", NULL};
static const char *whatsappcmd[] = {"/home/tofix/.local/bin/webapp",
                                    "https://web.whatsapp.com/", NULL};
static const char *nmcmd[] = {"qs",  "-c",   "macbar", "ipc", "call",
                              "bar", "menu", "wifi",   NULL};
static const char *recordcmd[] = {"/home/tofix/.local/bin/record", NULL};
static const char *pickcmd[] = {"/home/tofix/.local/bin/pickcolor", NULL};
static const char *projectcmd[] = {"/home/tofix/.local/bin/project", NULL};
static const char *nightcmd[] = {"/home/tofix/.local/bin/nightshift", "toggle",
                                 NULL};
static const char *togglewaybarcmd[] = {"/home/tofix/.local/bin/bar-toggle",
                                        NULL};
static const char *bluetuicmd[] = {"/home/tofix/.local/bin/bt-tui", NULL};
static const char *htopcmd[] = {"st", "-e", "htop", NULL};
static const char *bccmd[] = {"st", "-n", "termcalc", "-g", "64x18", "-e", "bc", "-lq", NULL};
static const char *calendarcmd[] = {"gsimplecal", NULL};
static const char *qurancmd[] = {"/home/tofix/.local/bin/quran.sh", NULL};
static const char *mpvstreamcmd[] = {
    "sh", "-c", "/home/tofix/.local/bin/mpv-stream-menu \"$(wl-paste)\"", NULL};
static const char *passcmd[] = {"passmenu", NULL};
static const char *notescmd[] = {"st", "-e", "vim",
                                 "/home/tofix/Documents/notes.md", NULL};
static const char *weathercmd[] = {
    "st", "-e", "sh", "-c", "curl wttr.in && read", NULL};
static const char *stui_cmd[] = {"st", "-e", "s-tui", NULL};
static const char *calcmd[] = {"st", "-e", "cal", "-3m", NULL};
static const char *rmpccmd[] = {
    "st", "-e", "sh", "-c", "systemctl --user start mpd; exec rmpc", NULL};
static const char *powermenucmd[] = {"/home/tofix/.local/bin/dmenu-power.sh",
                                     NULL};
static const char *clipmenucmd[] = {"/home/tofix/.local/bin/clipmenu", NULL};
static const char *locatecmd[] = {"/home/tofix/.local/bin/dmenu-locate.sh",
                                  NULL};
static const char *websearchcmd[] = {
    "/home/tofix/.local/bin/dmenu-websearch.sh", NULL};

static const Key keys[] = {
    /* Window Management (Alt) */
    {SUPKEY, XKB_KEY_space, spawn, SHCMD("$HOME/.local/bin/launcher")},
    {MODKEY, XKB_KEY_p, spawn, {.v = wmenucmd}},
    {MODKEY | WLR_MODIFIER_SHIFT, XKB_KEY_Return, spawn, {.v = termcmd}},
    {MODKEY, XKB_KEY_b, spawn, {.v = togglewaybarcmd}},
    {MODKEY, XKB_KEY_j, focusstack, {.i = +1}},
    {MODKEY, XKB_KEY_k, focusstack, {.i = -1}},
    {MODKEY | WLR_MODIFIER_CTRL, XKB_KEY_j, pushdown, {0}},
    {MODKEY | WLR_MODIFIER_CTRL, XKB_KEY_k, pushup, {0}},
    {MODKEY, XKB_KEY_i, incnmaster, {.i = +1}},
    {MODKEY, XKB_KEY_d, incnmaster, {.i = -1}},
    {MODKEY, XKB_KEY_h, setmfact, {.f = -0.05f}},
    {MODKEY, XKB_KEY_l, setmfact, {.f = +0.05f}},
    {MODKEY | WLR_MODIFIER_SHIFT, XKB_KEY_h, setcfact, {.f = +0.25f}},
    {MODKEY | WLR_MODIFIER_SHIFT, XKB_KEY_l, setcfact, {.f = -0.25f}},
    {MODKEY | WLR_MODIFIER_SHIFT, XKB_KEY_o, setcfact, {.f = 0.00f}},
    {MODKEY, XKB_KEY_Return, zoom, {0}},
    {MODKEY, XKB_KEY_Tab, view, {0}},
    {MODKEY | WLR_MODIFIER_SHIFT, XKB_KEY_c, killclient, {0}},
    {MODKEY, XKB_KEY_space, cyclelayout, {.i = +1}}, /* next in layouts[] */
    {MODKEY | WLR_MODIFIER_SHIFT, XKB_KEY_space, togglefloating, {0}},
    {0, XKB_KEY_F11, togglefullscreen, {0}},
    {0, XKB_KEY_XF86Keyboard, togglefullscreen, {0}}, /* F11 with Fn lock off */
    {MODKEY, XKB_KEY_n, minimizeclient, {0}},         /* like Cmd-M */
    {MODKEY | WLR_MODIFIER_SHIFT, XKB_KEY_n, restoreclient, {0}},
    {MODKEY, XKB_KEY_0, view, {.ui = ~0}},
    {MODKEY | WLR_MODIFIER_SHIFT, XKB_KEY_0, tag, {.ui = ~0}},
    {MODKEY, XKB_KEY_comma, focusmon, {.i = WLR_DIRECTION_LEFT}},
    {MODKEY, XKB_KEY_period, focusmon, {.i = WLR_DIRECTION_RIGHT}},
    {MODKEY | WLR_MODIFIER_SHIFT,
     XKB_KEY_comma,
     tagmon,
     {.i = WLR_DIRECTION_LEFT}},
    {MODKEY | WLR_MODIFIER_SHIFT,
     XKB_KEY_period,
     tagmon,
     {.i = WLR_DIRECTION_RIGHT}},

    /* Scratchpads (Alt + y, u, x) */
    {MODKEY, XKB_KEY_y, togglescratch, {.v = scratchpad_term}},
    {MODKEY, XKB_KEY_u, togglescratch, {.v = scratchpad_fm}},
    {MODKEY, XKB_KEY_x, togglescratch, {.v = scratchpad_keep}},

    /* Tags 1-9 */
    TAGKEYS(XKB_KEY_1, 0),
    TAGKEYS(XKB_KEY_2, 1),
    TAGKEYS(XKB_KEY_3, 2),
    TAGKEYS(XKB_KEY_4, 3),
    TAGKEYS(XKB_KEY_5, 4),
    TAGKEYS(XKB_KEY_6, 5),
    TAGKEYS(XKB_KEY_7, 6),
    TAGKEYS(XKB_KEY_8, 7),
    TAGKEYS(XKB_KEY_9, 8),
    {MODKEY | WLR_MODIFIER_SHIFT, XKB_KEY_q, quit, {0}},

    /* Application Launchers & Shortcuts (Super / Mod4) from sxhkd */
    {SUPKEY, XKB_KEY_q, spawn, {.v = qurancmd}},
    {SUPKEY | WLR_MODIFIER_SHIFT, XKB_KEY_b, spawn, {.v = browsercmd}},
    {SUPKEY, XKB_KEY_e, spawn, {.v = thunarcmd}},
    {SUPKEY, XKB_KEY_c, spawn, {.v = codecmd}},
    {SUPKEY | WLR_MODIFIER_SHIFT, XKB_KEY_c, spawn, {.v = nvimcmd}},
    {SUPKEY, XKB_KEY_s, spawn, {.v = spotifycmd}},
    {SUPKEY, XKB_KEY_t, spawn, {.v = telegramcmd}},
    {SUPKEY, XKB_KEY_d, spawn, {.v = discordcmd}},
    {SUPKEY, XKB_KEY_w, spawn, {.v = whatsappcmd}},
    /* inkpane: F5 toggle drawing, F6 back to drawing from click-through (press
       1/V inside for click-through), F7 close and clear */
    {SUPKEY, XKB_KEY_F5, spawn,
     SHCMD("/home/tofix/.local/bin/inkpane-ctl.sh toggle")},
    {SUPKEY, XKB_KEY_F6, spawn,
     SHCMD("/home/tofix/.local/bin/inkpane-ctl.sh on")},
    {SUPKEY, XKB_KEY_F7, spawn,
     SHCMD("/home/tofix/.local/bin/inkpane-ctl.sh off")},
    {SUPKEY, XKB_KEY_h, togglepanelcolor, {0}},
    /* same, when the top row sends its media keys (Fn lock off): Super+F5/F6/F7
       without Fn */
    {SUPKEY, XKB_KEY_XF86MonBrightnessDown, spawn,
     SHCMD("/home/tofix/.local/bin/inkpane-ctl.sh toggle")},
    {SUPKEY, XKB_KEY_XF86MonBrightnessUp, spawn,
     SHCMD("/home/tofix/.local/bin/inkpane-ctl.sh on")},
    {SUPKEY, XKB_KEY_XF86Display, spawn,
     SHCMD("/home/tofix/.local/bin/inkpane-ctl.sh off")},
    {SUPKEY, XKB_KEY_v, spawn, {.v = mpvstreamcmd}},
    {SUPKEY, XKB_KEY_a, spawn, {.v = passcmd}},
    {SUPKEY, XKB_KEY_n, spawn, {.v = nmcmd}},
    {SUPKEY | WLR_MODIFIER_SHIFT, XKB_KEY_n, spawn, {.v = bluetuicmd}},
    {SUPKEY, XKB_KEY_Escape, spawn, {.v = htopcmd}},
    {SUPKEY, XKB_KEY_equal, spawn, {.v = bccmd}},
    {SUPKEY, XKB_KEY_F1, spawn, {.v = calendarcmd}},
    {SUPKEY, XKB_KEY_g, spawn, {.v = notescmd}},
    {SUPKEY, XKB_KEY_F2, spawn, {.v = weathercmd}},
    {SUPKEY | WLR_MODIFIER_SHIFT, XKB_KEY_F3, spawn, {.v = stui_cmd}},
    {SUPKEY, XKB_KEY_F3, spawn, {.v = calcmd}},
    {SUPKEY | WLR_MODIFIER_SHIFT, XKB_KEY_s, spawn, {.v = rmpccmd}},
    {SUPKEY, XKB_KEY_u, spawn, SHCMD("$HOME/.local/bin/wallpaper-cycle next")},
    {SUPKEY | WLR_MODIFIER_CTRL, XKB_KEY_u, spawn, SHCMD("$HOME/.local/bin/wallpaper-cycle prev")},
    /* the wallpaper for battery */
    {SUPKEY | WLR_MODIFIER_SHIFT, XKB_KEY_u, spawn, SHCMD("$HOME/.local/bin/wallpaper-cycle default")},
    {SUPKEY | WLR_MODIFIER_SHIFT, XKB_KEY_l, spawn, {.v = suspendcmd}}, /* Super+L locks */
    {SUPKEY | WLR_MODIFIER_SHIFT, XKB_KEY_Escape, spawn, {.v = powermenucmd}},
    {SUPKEY, XKB_KEY_f, spawn, {.v = locatecmd}},
    {SUPKEY, XKB_KEY_o, spawn, {.v = websearchcmd}},
    {SUPKEY | WLR_MODIFIER_SHIFT, XKB_KEY_m, spawn, {.v = clipmenucmd}},
    {SUPKEY, XKB_KEY_l, spawn, {.v = lockcmd}},
    /* where the external monitor stands, seen from the laptop; remembered */
    {SUPKEY | WLR_MODIFIER_SHIFT, XKB_KEY_Up, spawn, SHCMD("$HOME/.local/bin/displays above")},
    {SUPKEY | WLR_MODIFIER_SHIFT, XKB_KEY_Down, spawn, SHCMD("$HOME/.local/bin/displays below")},
    {SUPKEY | WLR_MODIFIER_SHIFT, XKB_KEY_Left, spawn, SHCMD("$HOME/.local/bin/displays left")},
    {SUPKEY | WLR_MODIFIER_SHIFT, XKB_KEY_Right, spawn, SHCMD("$HOME/.local/bin/displays right")},
    {SUPKEY, XKB_KEY_Up, togglemission, {0}},     /* also three fingers up */
    {SUPKEY, XKB_KEY_r, spawn, {.v = recordcmd}}, /* again: stop */
    /* load bar, colours, screens and services anew; the windows stay */
    {WLR_MODIFIER_CTRL | WLR_MODIFIER_ALT, XKB_KEY_r, spawn, SHCMD("exec $HOME/.local/bin/refresh")},
    {SUPKEY, XKB_KEY_i, spawn, {.v = pickcmd}},
    {SUPKEY, XKB_KEY_p, spawn, {.v = projectcmd}},
    {SUPKEY | WLR_MODIFIER_SHIFT, XKB_KEY_h, spawn, {.v = nightcmd}},
    /* moved from sxhkd (sxhkd is X11-only and clashed with dwl) */
    {SUPKEY, XKB_KEY_semicolon, spawn,
     SHCMD("command -v dmenu-emoji >/dev/null && dmenu-emoji || notify-send "
           "'dmenu-emoji not installed'")},

    /* Screenshots */
    {0, XKB_KEY_Print, spawn, {.v = screenshot_sel}},
    {WLR_MODIFIER_SHIFT, XKB_KEY_Print, spawn, {.v = screenshot_full}},
    {WLR_MODIFIER_CTRL | WLR_MODIFIER_SHIFT, XKB_KEY_Print, spawn, {.v = screenshot_win}},

    /* Media / Hardware Keys */
    {0, XKB_KEY_XF86AudioRaiseVolume, spawn, {.v = volup}},
    {0, XKB_KEY_XF86AudioLowerVolume, spawn, {.v = voldown}},
    {0, XKB_KEY_XF86AudioMute, spawn, {.v = voltoggle}},
    {0, XKB_KEY_XF86AudioMicMute, spawn, {.v = micmute}},
    {0, XKB_KEY_XF86MonBrightnessUp, spawn, {.v = brightup}},
    {0, XKB_KEY_XF86MonBrightnessDown, spawn, {.v = brightdown}},
    {0, XKB_KEY_XF86KbdBrightnessUp, spawn, {.v = kbdlightup}},
    {0, XKB_KEY_XF86KbdBrightnessDown, spawn, {.v = kbdlightdown}},
    {0, XKB_KEY_XF86AudioPlay, spawn, {.v = mediaplay}},
    {0, XKB_KEY_XF86AudioPause, spawn, {.v = mediaplay}},
    {0, XKB_KEY_XF86AudioNext, spawn, {.v = medianext}},
    {0, XKB_KEY_XF86AudioPrev, spawn, {.v = mediaprev}},
    {0, XKB_KEY_XF86AudioStop, spawn, {.v = mediastop}},
    {0, XKB_KEY_XF86Bluetooth, spawn, {.v = btoggle}},
    {0, XKB_KEY_XF86WLAN, spawn, {.v = wifitoggle}},
    {0, XKB_KEY_XF86RFKill, spawn, {.v = wifitoggle}},
    {0, XKB_KEY_XF86Sleep, spawn, {.v = suspendcmd}},
    {0, XKB_KEY_XF86Suspend, spawn, {.v = suspendcmd}},
    {0, XKB_KEY_XF86Hibernate, spawn, {.v = hibernatecmd}},
    {0, XKB_KEY_XF86Calculator, spawn, {.v = calculatorcmd}},
    {0, XKB_KEY_XF86Search, spawn, {.v = wmenucmd}},
    {0, XKB_KEY_XF86HomePage, spawn, {.v = browsercmd}},
    {0, XKB_KEY_XF86Explorer, spawn, {.v = browsercmd}},
    {0, XKB_KEY_XF86Favorites, spawn, {.v = browsercmd}},
    {0, XKB_KEY_XF86WWW, spawn, {.v = browsercmd}},
    {0, XKB_KEY_XF86Mail, spawn, {.v = mailcmd}},

/* VT switching */
#define CHVT(n)                                                                \
  {                                                                            \
    WLR_MODIFIER_CTRL | WLR_MODIFIER_ALT, XKB_KEY_F##n, chvt, { .ui = (n) }    \
  }
    CHVT(1),
    CHVT(2),
    CHVT(3),
    CHVT(4),
    CHVT(5),
    CHVT(6),
    CHVT(7),
    CHVT(8),
    CHVT(9),
    CHVT(10),
    CHVT(11),
    CHVT(12),
};

static const Button buttons[] = {
    {MODKEY, BTN_LEFT, moveresize, {.ui = CurMove}},
    {MODKEY, BTN_MIDDLE, togglefloating, {0}},
    {MODKEY, BTN_RIGHT, moveresize, {.ui = CurResize}},
};

static const Axis axes[] = {
    {0, 0, NULL, {0}},
};
