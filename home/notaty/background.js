// Notaty Background Daemon
// Minimalist, secure, non-blocking storage management

chrome.runtime.onMessage.addListener((req, sender, sendResponse) => {
  if (req.type === 'CACHE_HIGHLIGHT') {
    const item = req.payload;
    item.id = Date.now().toString(36) + Math.random().toString(36).substr(2, 4);
    item.timestamp = new Date().toISOString();

    chrome.storage.local.get({ highlights: [] }, (data) => {
      const list = data.highlights;
      list.unshift(item);
      // Ring buffer cap at 2000 items to prevent cache bloating
      if (list.length > 2000) list.pop();

      chrome.storage.local.set({ highlights: list }, () => {
        sendResponse({ ok: true, id: item.id, count: list.length });
      });
    });
    return true;
  }

  // Pop last item on Undo
  if (req.type === 'POP_LAST_CACHE') {
    chrome.storage.local.get({ highlights: [] }, (data) => {
      const list = data.highlights;
      if (list.length > 0) {
        list.shift(); // Remove the most recent item added
        chrome.storage.local.set({ highlights: list }, () => {
          sendResponse({ ok: true });
        });
      }
    });
    return true;
  }

  if (req.type === 'DELETE_ITEM') {
    chrome.storage.local.get({ highlights: [] }, (data) => {
      const filtered = data.highlights.filter(h => h.id !== req.id);
      chrome.storage.local.set({ highlights: filtered }, () => {
        sendResponse({ ok: true });
      });
    });
    return true;
  }

  if (req.type === 'CLEAR_ALL') {
    chrome.storage.local.set({ highlights: [] }, () => {
      sendResponse({ ok: true });
    });
    return true;
  }
});
