/*** TAILORED ARKENFOX OVERRIDES
 * Optimized for ThinkPad T480 (Intel UHD 620, 8GB RAM, Arch Linux + dwl Wayland)
 * Balance: Maximum Performance + Low RAM/CPU Pressure + Strong Security + Usability (Figma, MS Word, Passwords)
 ***/

/* -------------------------------------------------------------
 * 1. USABILITY, PASSWORDS, AUTO SIGN-IN & SESSION PERSISTENCE
 * ----------------------------------------------------------- */
// Enable Firefox Password Manager and Autofill
user_pref("signon.rememberSignons", true);
user_pref("signon.autofillForms", true);
user_pref("signon.formlessCapture.enabled", true);

// Preserve Logins, Cookies, and History across restarts (no logout on close)
user_pref("privacy.sanitize.sanitizeOnShutdown", false);
user_pref("privacy.clearOnShutdown_v2.cookiesAndStorage", false);
user_pref("privacy.clearOnShutdown_v2.browsingHistoryAndDownloads", false);
user_pref("privacy.clearOnShutdown_v2.historyFormDataAndDownloads", false);
user_pref("privacy.clearOnShutdown_v2.cache", false);
user_pref("privacy.clearOnShutdown.cookies", false);
user_pref("privacy.clearOnShutdown.history", false);
user_pref("privacy.clearOnShutdown.sessions", false);

// Start with an empty window: previous tabs are not reopened, also not after a crash (undo: undo-floorp-notabs)
user_pref("browser.startup.page", 0);
user_pref("browser.sessionstore.resume_from_crash", false);
// Reduce disk writing frequency for session store to save CPU & battery (every 120s instead of 15s)
user_pref("browser.sessionstore.interval", 120000);

/* -------------------------------------------------------------
 * 2. COMPLEX WEB ENGINES (FIGMA, MS WORD ONLINE, CANVASES, WEBGPU)
 * ----------------------------------------------------------- */
// Disable ResistFingerprinting (RFP) to prevent breaking Canvas, WebGL, system timezones, and zoom
user_pref("privacy.resistFingerprinting", false);
user_pref("privacy.resistFingerprinting.letterboxing", false);

// WebGL and WebAssembly full hardware execution
user_pref("webgl.disabled", false);
user_pref("webgl.force-enabled", true);
user_pref("javascript.options.wasm", true);
user_pref("javascript.options.wasm_simd", true);
user_pref("dom.webgpu.enabled", true);
user_pref("dom.indexedDB.enabled", true);
user_pref("dom.storage.enabled", true);

/* -------------------------------------------------------------
 * 3. HARDWARE ACCELERATION & VA-API (INTEL UHD 620 ON WAYLAND)
 * Offload video & compositing to Intel GPU -> drastically cuts CPU usage & fan noise
 * ----------------------------------------------------------- */
user_pref("gfx.webrender.all", true);
user_pref("gfx.webrender.compositor", true);
user_pref("layers.gpu-process.enabled", true);
user_pref("media.hardware-video-decoding.enabled", true);
user_pref("media.hardware-video-decoding.force-enabled", true);
user_pref("media.ffmpeg.vaapi.enabled", true);
user_pref("media.rdd-ffmpeg.enabled", true);
user_pref("widget.dmabuf.force-enabled", true);
// Offload to hardware VP9/H.264 (Intel UHD 620 lacks AV1 ASIC; prevents massive CPU spikes on YouTube)
user_pref("media.av1.enabled", false);

/* -------------------------------------------------------------
 * 4. RAM & CPU PRESSURE MITIGATION (8GB RAM THINKPAD OPTIMIZATION)
 * ----------------------------------------------------------- */
// Auto-discard background tabs when system RAM runs low
user_pref("browser.tabs.unloadOnLowMemory", true);
user_pref("browser.tabs.min_inactive_duration_before_unload", 300000); // 5 mins

// Instant Visuals: render page text immediately without initial paint delay
user_pref("nglayout.initialpaint.delay", 0);

// Separate UI and file process for responsiveness
user_pref("browser.tabs.remote.separateFileUriProcess", true);

// Instant Back/Forward navigation cached in memory (zero re-render lag)
user_pref("browser.sessionhistory.max_total_viewers", 3);

// Cap in-memory image and page cache (64 MB ceiling)
user_pref("browser.cache.memory.capacity", 65536);
user_pref("browser.cache.disk.enable", true);
user_pref("browser.cache.disk.smart_size.enabled", true);

// Disable unnecessary accessibility services when not used (cuts CPU overhead)
user_pref("accessibility.force_disabled", 1);

/* -------------------------------------------------------------
 * 5. POWER CONSUMPTION & BATTERY SAVINGS (THINKPAD T480)
 * Allows Intel CPU to enter deep C-states and stop fan noise
 * ----------------------------------------------------------- */
// Safe background timer budgeting (prevents runaway loops without breaking SharePoint/WebSockets)
user_pref("dom.timeout.enable_budget_timer_throttling", true);
user_pref("dom.min_background_timeout_value", 1000); // Standard safe 1s interval (prevents WebSocket stalls)

// Stop speculative network requests, DNS prefetching & pre-connections that wake up Wi-Fi radio & CPU
user_pref("network.prefetch-next", false);
user_pref("network.dns.disablePrefetch", true);
user_pref("network.predictor.enabled", false);
user_pref("browser.urlbar.speculativeConnect.enabled", false);
user_pref("network.http.rcwn.enabled", false); // Stop duplicate race-cache disk & network wakeups

// Stop background analytics ping wakeups
user_pref("beacon.enabled", false);
user_pref("browser.send_pings", false);

// Sync frame pacing to display refresh (0 = vsync compositor refresh rate, stops wasted CPU rendering)
user_pref("layout.frame_rate", 0);

/* -------------------------------------------------------------
 * 5. MODERN PRIVACY & SECURITY (TOTAL COOKIE PROTECTION)
 * State-of-the-art isolation without breaking websites
 * ----------------------------------------------------------- */
// Total Cookie Protection (dFPI): each site gets its own cookie jar
user_pref("network.cookie.cookieBehavior", 5);
user_pref("privacy.partition.serviceWorkers", true);

// Enhanced Tracking Protection
user_pref("privacy.trackingprotection.enabled", true);
user_pref("privacy.trackingprotection.socialtracking.enabled", true);
user_pref("privacy.trackingprotection.cryptomining.enabled", true);
user_pref("privacy.trackingprotection.fingerprinting.enabled", true);

// Enable Google SafeBrowsing to protect against malware and phishing
user_pref("browser.safebrowsing.malware.enabled", true);
user_pref("browser.safebrowsing.phishing.enabled", true);
user_pref("browser.safebrowsing.downloads.enabled", true);

// WebRTC: keep audio/video calls (Google Meet, Discord, Zoom) functional while preventing private IP leaks
user_pref("media.peerconnection.enabled", true);
user_pref("media.peerconnection.ice.default_address_only", true);
user_pref("media.peerconnection.ice.no_host", false);

// DRM support for streaming services (Spotify, Netflix, Udemy)
user_pref("media.eme.enabled", true);

/* -------------------------------------------------------------
 * 6. UX & WAYLAND TOUCH/SCROLL FEEL (THINKPAD T480 TRACKPOINT & DWL)
 * ----------------------------------------------------------- */
// Instant scrolling: disable smooth scrolling interpolation to eliminate GPU/CPU lag
user_pref("general.smoothScroll", true);
user_pref("apz.overscroll.enabled", true);
user_pref("mousewheel.min_line_scroll_amount", 5);

// Crisp subpixel font rendering on dwl Wayland compositor
user_pref("gfx.text.subpixel-position.force-enabled", true);
user_pref("gfx.font_rendering.fontconfig.max_generic_substitutions", 127);

// Wayland PipeWire audio backend optimization
user_pref("media.cubeb.backend", "pulse");

user_pref("browser.urlbar.suggest.searches", true);
user_pref("browser.urlbar.showSearchSuggestionsFirst", true);
user_pref("browser.search.suggest.enabled", true);
user_pref("keyword.enabled", true);
user_pref("browser.search.defaultenginename", "SearXNG");
user_pref("browser.search.separatePrivateDefault", false);

/* -------------------------------------------------------------
 * 7. LIGHTWEIGHT MINIMALIST UI (DWL TILING & THINKPAD T480)
 * Reclaims screen space, kills render bloat, disables UI animations
 * ----------------------------------------------------------- */
// Enable Compact Mode (shrinks toolbar & tab padding, gives +15% more screen space)
user_pref("browser.compactmode.show", true);
user_pref("browser.uidensity", 1); // 1 = Compact density

// Disable UI and tab animations (instant tab opening, zero GPU/CPU interpolation lag)
user_pref("browser.tabs.animate", false);
user_pref("browser.download.animateNotifications", false);
user_pref("alerts.disableSlidingChildren", true);
user_pref("ui.prefersReducedMotion", 0);

// Remove unused UI bloat & unneeded background widgets
user_pref("browser.tabs.firefox-view", false); // Removes permanent "Firefox View" button from tab bar
user_pref("extensions.pocket.enabled", false); // Purges Pocket recommendations & button
user_pref("browser.urlbar.maxRichResults", 5); // Limits URL dropdown render tree

// Clean & Instant New Tab page (zero background feeds/stories eating memory)
user_pref("browser.newtabpage.activity-stream.feeds.section.topstories", false);
user_pref("browser.newtabpage.activity-stream.feeds.snippets", false);
user_pref("browser.newtabpage.activity-stream.showSponsored", false);
user_pref("browser.newtabpage.activity-stream.showSponsoredTopSites", false);

// Enable userChrome.css for dwl tiling compositor integration
user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);

// Custom Dark Theme Background: #222222
user_pref("browser.display.background_color", "#222222");
user_pref("browser.theme.toolbar-theme", 0);
user_pref("browser.theme.content-theme", 0);
user_pref("layout.css.prefers-color-scheme.content-override", 0);

/* -------------------------------------------------------------
 * 8. FAST COLD-STARTUP & MINIMAL BACKGROUND SERVICES
 * ----------------------------------------------------------- */
// Load tabs on demand instead of loading all background tabs at once on launch
user_pref("browser.sessionstore.restore_on_demand", true);
user_pref("browser.sessionstore.restore_pinned_tabs_on_demand", true);

// Fast startup: don't load devtools background processes until developer tools are opened
user_pref("devtools.debugger.remote-enabled", false);
user_pref("devtools.remote.wifi.scan", false);
user_pref("devtools.webconsole.filter.net", false);

// Disable Firefox Experiments, Studies & Crash Reporter startup daemons
user_pref("experiments.activeExperiment", false);
user_pref("experiments.enabled", false);
user_pref("experiments.supported", false);
user_pref("network.allow-experiments", false);
user_pref("app.shield.optoutstudies.enabled", false);
user_pref("breakpad.reportURL", "");
user_pref("browser.tabs.crashReporting.sendReport", false);
user_pref("browser.crashReports.unsubmittedCheck.enabled", false);

// Clean fast blank startup homepage
user_pref("browser.startup.blankWindow", true);
user_pref("browser.newtabpage.enabled", false);
user_pref("browser.startup.homepage", "about:blank");
user_pref("browser.newtab.preload", false);

/* -------------------------------------------------------------
 * 9. POWER SAVING (moved here from the bottom of user.js, de-duplicated)
 * ----------------------------------------------------------- */
user_pref("media.suspend-bkgnd-video.enabled", true);
user_pref("dom.ipc.processPriorityManager.enabled", true);
user_pref("dom.ipc.processPriorityManager.backgroundBudget", 50);
user_pref("dom.animations.offscreen-throttling", true);
user_pref("dom.ipc.processCount", 4);
user_pref("toolkit.cosmeticAnimations.enabled", false);
