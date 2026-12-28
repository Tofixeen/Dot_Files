.pragma library
// Which menus an app gets in the menu bar, as on a Mac. The first entry whose `app` matches the app-id is used.
//   titles  extra menus, shown between View and Go:  { Name: rows }
//   file, edit, view, go   rows put on top of the menu that is always there
//   format  true = show the Format menu (Bold, Italic, ...)
// A row is [text, keys] or "-" for a line. Keys: "ctrl+shift+t"; names as in `wtype -k`.
// Do not use alt or super here: dwl takes those keys before the app sees them. F11 is dwl's full screen.
const save = [["Save", "ctrl+s"], ["Print…", "ctrl+p"]];
const apps = [
    { app: /^(st|st-256color|foot|footclient|spterm|barpopterm)$/i,
// zsh runs in vi mode here, so the usual Ctrl+A, Ctrl+E and Ctrl+R do nothing
      titles: { Shell: [["Previous Command", "Up"], ["Next Command", "Down"], "-", ["Clear Screen", "ctrl+l"], ["Delete to Start of Line", "ctrl+u"], "-", ["Stop the Running Command", "ctrl+c"], ["Pause It in the Background", "ctrl+z"]] } },
    { app: /^(code|code-oss|code-url-handler|codium|vscodium|antigravity)$/i,
      file: [["New File", "ctrl+n"], ["Open File…", "ctrl+o"], ["Save", "ctrl+s"], ["Save As…", "ctrl+shift+s"]],
      edit: [["Find in Files", "ctrl+shift+f"], ["Replace", "ctrl+h"], ["Comment Line", "ctrl+slash"]],
      view: [["Command Palette…", "ctrl+shift+p"], ["Explorer", "ctrl+shift+e"], ["Source Control", "ctrl+shift+g"], ["Extensions", "ctrl+shift+x"], ["Problems", "ctrl+shift+m"], ["Show or Hide Side Bar", "ctrl+b"]],
      go: [["Go to File…", "ctrl+p"], ["Go to Symbol…", "ctrl+shift+o"], ["Go to Line…", "ctrl+g"], ["Go to Definition", "F12"]],
      titles: { Selection: [["Select Line", "ctrl+l"], ["Add Next Occurrence", "ctrl+d"], ["Select All Occurrences", "ctrl+shift+l"]],
                Run: [["Start Debugging", "F5"], ["Run Without Debugging", "ctrl+F5"], ["Stop Debugging", "shift+F5"], "-", ["Step Over", "F10"], ["Toggle Breakpoint", "F9"]],
                Terminal: [["Show or Hide Terminal", "ctrl+grave"], ["New Terminal", "ctrl+shift+grave"], "-", ["Run Build Task…", "ctrl+shift+b"]] } },
    { app: /^org\.gnome\.nautilus$/i, folders: true,
      file: [["New Folder", "ctrl+shift+n"], ["New Tab", "ctrl+t"], ["Rename…", "F2"], ["Properties", "ctrl+i"], ["Close Tab", "ctrl+w"]],
      view: [["As List", "ctrl+1"], ["As Icons", "ctrl+2"], ["Show or Hide Hidden Files", "ctrl+h"], ["Show or Hide Sidebar", "F9"]] },
    { app: /^$/, folders: true },     // empty desktop = Finder
    { app: /^obsidian$/i, format: true,
      file: [["New Note", "ctrl+n"], ["Open Quickly…", "ctrl+o"], ["Close Tab", "ctrl+w"]],
      edit: [["Find in All Notes", "ctrl+shift+f"], ["Replace", "ctrl+h"]],
      view: [["Command Palette…", "ctrl+p"], ["Edit or Read", "ctrl+e"], ["Graph", "ctrl+g"], ["Settings", "ctrl+comma"]] },
    { app: /^com\.toolstack\.folio$/i,
      file: [["New Note", "ctrl+n"], ["Rename Note…", "ctrl+e"]],
      edit: [["Find Notes", "ctrl+f"]],
      view: [["Show or Hide Folders", "F9"], ["Settings", "ctrl+comma"]],
      titles: { Format: [["Bold", "ctrl+b"], ["Italic", "ctrl+i"], ["Strikethrough", "ctrl+t"], ["Highlight", "ctrl+h"], "-", ["Link", "ctrl+k"]] } },
    { app: /^(libreoffice.*|soffice.*)$/i, format: true,
      file: [["New Document", "ctrl+n"], ["Open Document…", "ctrl+o"], ["Save", "ctrl+s"], ["Save As…", "ctrl+shift+s"], ["Print…", "ctrl+p"]],
      edit: [["Find and Replace…", "ctrl+h"]], titles: { Insert: [["Link…", "ctrl+k"], ["Page Break", "ctrl+Return"]], Tools: [["Check Spelling…", "F7"]] } },
    { app: /onlyoffice/i, format: true, file: save, edit: [["Find and Replace…", "ctrl+h"]], titles: { Insert: [["Link…", "ctrl+k"], ["Page Break", "ctrl+Return"]] } },
    { app: /^mpv$/i,
      titles: { Playback: [["Play or Pause", "space"], "-", ["Forward 5 Seconds", "Right"], ["Back 5 Seconds", "Left"], ["Forward 1 Minute", "Up"], ["Back 1 Minute", "Down"], "-", ["Slower", "bracketleft"], ["Faster", "bracketright"], ["Normal Speed", "BackSpace"], "-", ["Next File", "greater"], ["Previous File", "less"]],
                Audio: [["Mute", "m"], ["Louder", "0"], ["Quieter", "9"], ["Next Audio Track", "numbersign"]],
                Subtitles: [["Show or Hide", "v"], ["Next Subtitle", "j"]] } },
    { app: /xournalpp|rnote|gimp|inkscape|kicad|eeschema|pcbnew|shotcut|figma/i, file: [["Save", "ctrl+s"]] },
    { app: /^(blender|qtcreator.*|org\.qt-project\.qtcreator|featherpad|notepad\+\+|omawrite)$/i, file: [["Save", "ctrl+s"]] },
    { app: /notesnook|simplenote|prospect|teams|slack/i, format: true },
    { app: /papers|evince/i, file: [["Print…", "ctrl+p"]], view: [["Zoom In", "ctrl+plus"], ["Zoom Out", "ctrl+minus"]] }
];
function find(appid) { return apps.find(a => a.app.test(appid)) || {}; }
const glyphs = { ctrl: "⌃", shift: "⇧", Return: "↩", BackSpace: "⌫", space: "Space", Left: "←", Right: "→", Up: "↑", Down: "↓",
    comma: ",", slash: "/", grave: "`", plus: "+", minus: "−", bracketleft: "[", bracketright: "]", greater: ">", less: "<", numbersign: "#" };
function split(keys) { const a = keys.split("+"); return { k: a.pop(), mods: a }; }
function label(keys) { return keys.split("+").map(k => glyphs[k] || (k.length === 1 ? k.toUpperCase() : k)).join(""); }
