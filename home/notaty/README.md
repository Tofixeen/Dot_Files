# Notaty - Firefox Web Highlighter & Obsidian Sync

**Notaty** is a Firefox extension that allows you to instantly highlight text on any webpage like a PDF reader, choose between 8 distinct colors, cache highlights locally, and send them directly to your Obsidian vault.

---

## 🎨 Features
- **Instant Floating Highlighter**: Selecting text on any webpage immediately pops up a sleek toolbar.
- **8 Distinct Highlighting Colors**:
  1. 🟡 Yellow (`#fff176`)
  2. 🟢 Green (`#a5d6a7`)
  3. 🩵 Cyan (`#80deea`)
  4. 🔵 Blue (`#90caf9`)
  5. 🟣 Purple (`#ce93d8`)
  6. 🌸 Pink (`#f48fb1`)
  7. 🟠 Orange (`#ffcc80`)
  8. 🔴 Red (`#ef9a9a`)
- **Direct Obsidian Sync**: 1-click button (💜) on the floating toolbar or popup that sends clippings directly to your Obsidian vault via the `obsidian://new` URI scheme.
- **Local Storage Cache**: Every highlight is automatically stored in the extension cache with title, URL, date/time, and color tag.
- **Full Popup Dashboard**:
  - View all cached highlights with color labels.
  - Delete or re-send individual clips to Obsidian.
  - Bulk Export All highlights into a single compiled Obsidian note.
  - Download as Markdown (`.md`) or raw JSON backup.
  - Configurable Obsidian Vault name (preconfigured to your vault: `obsidian-NOTES`).

---

## 🚀 How to Install & Load in Firefox

1. Open Firefox.
2. In the URL address bar, type:
   ```text
   about:debugging#/runtime/this-firefox
   ```
   and press **Enter**.
3. Click the **"Load Temporary Add-on..."** button.
4. Browse to `/home/tofix/notaty/manifest.json` and select it.
5. Notaty is now loaded and active!

---

## ⚙️ Configuration for Obsidian
- Open the Notaty popup icon in your Firefox toolbar.
- Go to the **Settings** tab.
- **Obsidian Vault Name**: Set to your vault name (e.g. `obsidian-NOTES`).
- **Destination Folder**: By default set to `Notaty Highlights`.
- Click **Save Settings**.
