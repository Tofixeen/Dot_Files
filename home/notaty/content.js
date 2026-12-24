// Notaty Content Script - Undo/Redo Engine, Shortcuts (Ctrl+Z / Ctrl+U), Group Menu
// Dark Frutiger Aero x macOS Dark Liquid Glass Design (#222222 Base)

(function () {
  'use strict';
  if (window.__NOTATY_RUNNING__) return;
  window.__NOTATY_RUNNING__ = true;

  // 9 High-contrast colors
  const PALETTE = [
    { name: 'yellow',    hex: '#ffd600', tag: 'notaty-yellow', textDark: true },
    { name: 'orange',    hex: '#ff6d00', tag: 'notaty-orange', textDark: false },
    { name: 'red',       hex: '#d50000', tag: 'notaty-red',    textDark: false },
    { name: 'pink',      hex: '#f50057', tag: 'notaty-pink',   textDark: false },
    { name: 'purple',    hex: '#7c4dff', tag: 'notaty-purple', textDark: false },
    { name: 'green',     hex: '#00c853', tag: 'notaty-green',  textDark: true },
    { name: 'cyan',      hex: '#00e5ff', tag: 'notaty-cyan',   textDark: true },
    { name: 'navy blue', hex: '#0d47a1', tag: 'notaty-navy',   textDark: false },
    { name: 'white',     hex: '#ffffff', tag: 'notaty-white',  textDark: true }
  ];

  // History Stacks for Undo / Redo
  const undoStack = [];
  const redoStack = [];

  let barEl = null;
  let groupMenuEl = null;
  let currentSelectionData = null;

  // CSS Custom Highlight API registration
  const hasHighlightAPI = (typeof CSS !== 'undefined' && 'highlights' in CSS);
  const highlightSet = {};
  if (hasHighlightAPI) {
    PALETTE.forEach(c => {
      const hl = new Highlight();
      CSS.highlights.set(c.tag, hl);
      highlightSet[c.tag] = hl;
    });
  }

  // --- Keyboard Shortcuts Listener: Ctrl+Z (Undo) and Ctrl+U (Redo) ---
  document.addEventListener('keydown', (e) => {
    // Only intercept when user is not typing inside an editable field
    const activeTag = document.activeElement ? document.activeElement.tagName.toLowerCase() : '';
    const isEditable = document.activeElement && (document.activeElement.isContentEditable || activeTag === 'input' || activeTag === 'textarea' || activeTag === 'select');

    if (isEditable) return; // let native input undo/redo work in textboxes

    if (e.ctrlKey || e.metaKey) {
      if (e.key === 'z' || e.key === 'Z') {
        if (e.shiftKey) {
          // Ctrl+Shift+Z also triggers redo
          e.preventDefault();
          executeRedo();
        } else {
          e.preventDefault();
          executeUndo();
        }
      } else if (e.key === 'u' || e.key === 'U') {
        // Requested Ctrl+U for Redo
        e.preventDefault();
        executeRedo();
      }
    }
  });

  // Fast selection listeners
  document.addEventListener('mouseup', onSelectionCheck);
  document.addEventListener('keyup', onSelectionCheck);
  document.addEventListener('mousedown', (e) => {
    if (barEl && !barEl.contains(e.target)) {
      dismissBar();
    }
  });

  function onSelectionCheck(e) {
    // If clicking inside toolbar or menu, don't trigger selection change
    if (barEl && barEl.contains(e.target)) return;

    setTimeout(() => {
      const sel = window.getSelection();
      if (!sel || sel.isCollapsed) return;

      const text = sel.toString().trim();
      if (!text || (barEl && barEl.contains(sel.anchorNode))) return;

      try {
        const range = sel.getRangeAt(0);
        const rect = range.getBoundingClientRect();
        if (rect.width === 0 && rect.height === 0) return;

        const contextParagraph = extractParagraph(range);

        currentSelectionData = {
          text: text,
          paragraph: contextParagraph,
          url: window.location.href,
          title: document.title || window.location.hostname,
          range: range.cloneRange(),
          rect: rect
        };

        renderBar(rect);
      } catch (err) {}
    }, 15);
  }

  function extractParagraph(range) {
    let node = range.commonAncestorContainer;
    while (node && node !== document.body) {
      if (node.nodeType === Node.ELEMENT_NODE) {
        const tag = node.tagName.toLowerCase();
        if (['p', 'article', 'section', 'blockquote', 'li', 'td', 'div', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6'].includes(tag)) {
          const raw = node.innerText || node.textContent || '';
          return raw.trim().replace(/\s+/g, ' ').substring(0, 500);
        }
      }
      node = node.parentNode;
    }
    return '';
  }

  function renderBar(rect) {
    dismissBar();

    barEl = document.createElement('div');
    barEl.className = 'notaty-bar';

    // 1. Glossy Circular Swatches
    const swatches = document.createElement('div');
    swatches.className = 'notaty-swatches';
    PALETTE.forEach(c => {
      const sw = document.createElement('div');
      sw.className = 'notaty-swatch';
      sw.style.backgroundColor = c.hex;
      sw.title = `Highlight in ${c.name}`;
      sw.addEventListener('mousedown', (e) => {
        e.preventDefault();
        e.stopPropagation();
        execHighlight(c);
      });
      swatches.appendChild(sw);
    });
    barEl.appendChild(swatches);

    // Separator
    const sep1 = document.createElement('div');
    sep1.className = 'notaty-sep';
    barEl.appendChild(sep1);

    // Actions Group
    const actions = document.createElement('div');
    actions.className = 'notaty-actions';

    // 2. Undo Button
    const undoBtn = document.createElement('button');
    undoBtn.className = `notaty-act-btn ${undoStack.length === 0 ? 'disabled' : ''}`;
    undoBtn.title = 'Undo highlight (Ctrl+Z)';
    undoBtn.innerHTML = `
      <svg viewBox="0 0 24 24"><path d="M3 7v6h6"></path><path d="M21 17a9 9 0 0 0-9-9 9 9 0 0 0-6 2.3L3 13"></path></svg>
      <span>Undo</span>
    `;
    undoBtn.addEventListener('mousedown', (e) => {
      e.preventDefault();
      e.stopPropagation();
      executeUndo();
    });
    actions.appendChild(undoBtn);

    // 3. Redo Button
    const redoBtn = document.createElement('button');
    redoBtn.className = `notaty-act-btn ${redoStack.length === 0 ? 'disabled' : ''}`;
    redoBtn.title = 'Redo highlight (Ctrl+U)';
    redoBtn.innerHTML = `
      <svg viewBox="0 0 24 24"><path d="M21 7v6h-6"></path><path d="M3 17a9 9 0 0 1 9-9 9 9 0 0 1 6 2.3l3 2.7"></path></svg>
      <span>Redo</span>
    `;
    redoBtn.addEventListener('mousedown', (e) => {
      e.preventDefault();
      e.stopPropagation();
      executeRedo();
    });
    actions.appendChild(redoBtn);

    // 4. Quick Copy Button
    const copyBtn = document.createElement('button');
    copyBtn.className = 'notaty-act-btn';
    copyBtn.title = 'Copy quote with website & paragraph context';
    copyBtn.innerHTML = `
      <svg viewBox="0 0 24 24"><rect x="9" y="9" width="13" height="13" rx="2"></rect><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"></path></svg>
      <span>Copy</span>
    `;
    copyBtn.addEventListener('mousedown', (e) => {
      e.preventDefault();
      e.stopPropagation();
      execCopyOnly();
    });
    actions.appendChild(copyBtn);

    // 5. Group Options Menu Trigger Button
    const groupBtn = document.createElement('button');
    groupBtn.className = 'notaty-act-btn group-btn';
    groupBtn.title = 'More Options (Obsidian, Search, Speak, Tools)';
    groupBtn.innerHTML = `
      <svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="1.5"></circle><circle cx="19" cy="12" r="1.5"></circle><circle cx="5" cy="12" r="1.5"></circle></svg>
      <span>More ▾</span>
    `;

    // Dropdown Menu Panel
    groupMenuEl = document.createElement('div');
    groupMenuEl.className = 'notaty-group-menu';
    buildGroupMenu(groupMenuEl);

    groupBtn.addEventListener('mousedown', (e) => {
      e.preventDefault();
      e.stopPropagation();
      const isOpen = groupMenuEl.classList.toggle('open');
      groupBtn.classList.toggle('open', isOpen);
    });

    actions.appendChild(groupBtn);
    actions.appendChild(groupMenuEl);

    barEl.appendChild(actions);
    document.documentElement.appendChild(barEl);

    // Position Bar
    const barW = barEl.offsetWidth || 560;
    const barH = barEl.offsetHeight || 42;
    let top = rect.top + window.scrollY - barH - 10;
    let left = rect.left + window.scrollX + (rect.width / 2) - (barW / 2);

    if (top < window.scrollY + 6) top = rect.bottom + window.scrollY + 10;
    if (left < 10) left = 10;
    if (left + barW > window.innerWidth - 10) left = window.innerWidth - barW - 10;

    barEl.style.top = `${top}px`;
    barEl.style.left = `${left}px`;
  }

  function buildGroupMenu(menu) {
    menu.innerHTML = `
      <button class="notaty-menu-item item-obsidian" data-action="obsidian">
        <svg viewBox="0 0 24 24"><path d="M12 2L2 7l10 5 10-5-10-5zM2 17l10 5 10-5M2 12l10 5 10-5"></path></svg>
        <span>Send to Obsidian</span>
      </button>

      <button class="notaty-menu-item item-search" data-action="search">
        <svg viewBox="0 0 24 24"><circle cx="11" cy="11" r="8"></circle><line x1="21" y1="21" x2="16.65" y2="16.65"></line></svg>
        <span>Search on Google</span>
      </button>

      <div class="notaty-menu-divider"></div>

      <button class="notaty-menu-item item-translate" data-action="translate">
        <svg viewBox="0 0 24 24"><path d="M5 8l6 6"></path><path d="M4 14l6-6 2-3"></path><path d="M2 5h12"></path><path d="M7 2h1"></path><path d="M22 22l-5-10-5 10"></path><path d="M14 18h6"></path></svg>
        <span>Translate Text</span>
      </button>

      <button class="notaty-menu-item item-wikipedia" data-action="wikipedia">
        <svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="10"></circle><line x1="2" y1="12" x2="22" y2="12"></line><path d="M12 2a15.3 15.3 0 0 1 4 10 15.3 15.3 0 0 1-4 10 15.3 15.3 0 0 1-4-10 15.3 15.3 0 0 1 4-10z"></path></svg>
        <span>Search Wikipedia</span>
      </button>

      <button class="notaty-menu-item item-summarize" data-action="copy-quote">
        <svg viewBox="0 0 24 24"><path d="M16 4h2a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h2"></path><rect x="8" y="2" width="8" height="4" rx="1" ry="1"></rect></svg>
        <span>Copy Clean Quote</span>
      </button>
    `;

    menu.querySelectorAll('.notaty-menu-item').forEach(item => {
      item.addEventListener('mousedown', (e) => {
        e.preventDefault();
        e.stopPropagation();
        const action = item.getAttribute('data-action');
        handleMenuAction(action);
      });
    });
  }

  function handleMenuAction(action) {
    if (!currentSelectionData) return;
    const text = currentSelectionData.text;

    switch (action) {
      case 'obsidian':
        execObsidianSync();
        break;
      case 'search':
        window.open(`https://www.google.com/search?q=${encodeURIComponent(text)}`, '_blank');
        dismissBar();
        break;
      case 'translate':
        window.open(`https://translate.google.com/?sl=auto&tl=en&text=${encodeURIComponent(text)}&op=translate`, '_blank');
        dismissBar();
        break;
      case 'wikipedia':
        window.open(`https://en.wikipedia.org/wiki/Special:Search?search=${encodeURIComponent(text)}`, '_blank');
        dismissBar();
        break;
      case 'copy-quote':
        navigator.clipboard.writeText(`"${text}"`).then(() => {
          showToast('📋 Copied clean quotation!');
        });
        dismissBar();
        break;
    }
  }

  function dismissBar() {
    if (barEl) {
      barEl.remove();
      barEl = null;
      groupMenuEl = null;
    }
  }

  function formatClippingText(data, colorName) {
    const timeStr = new Date().toLocaleString();
    let out = `> ${data.text}\n\n`;
    out += `**Website:** [${data.title}](${data.url})\n`;
    if (data.paragraph && data.paragraph !== data.text) {
      out += `**Paragraph context:**\n> *"${data.paragraph}"*\n`;
    }
    out += `**Highlight:** ${colorName || 'standard'} | **Date:** ${timeStr}\n`;
    return out;
  }

  // --- Apply Highlight & Push to Undo Stack ---
  function execHighlight(color) {
    if (!currentSelectionData) return;
    const d = currentSelectionData;

    let rangeObj = d.range;
    let markNode = null;

    // Apply visual highlight
    let visuallyDone = false;
    if (hasHighlightAPI && highlightSet[color.tag]) {
      highlightSet[color.tag].add(rangeObj);
      visuallyDone = true;
    }
    if (!visuallyDone) {
      try {
        markNode = document.createElement('mark');
        markNode.className = 'notaty-hl';
        markNode.style.backgroundColor = color.hex;
        markNode.style.color = color.textDark ? '#000000' : '#ffffff';
        markNode.textContent = d.text;
        rangeObj.deleteContents();
        rangeObj.insertNode(markNode);
      } catch (e) {}
    }

    // Save in browser storage cache
    let cacheId = null;
    chrome.runtime.sendMessage({
      type: 'CACHE_HIGHLIGHT',
      payload: {
        text: d.text,
        paragraph: d.paragraph,
        url: d.url,
        title: d.title,
        color: color.hex,
        colorName: color.name
      }
    }, (resp) => {
      if (resp && resp.id) cacheId = resp.id;
    });

    // Record action in Undo Stack & clear Redo stack
    undoStack.push({
      range: rangeObj,
      color: color,
      text: d.text,
      markNode: markNode,
      selectionData: d,
      cacheId: cacheId
    });
    redoStack.length = 0; // Clear redo on new action

    showToast(`✨ Highlighted in ${color.name} & saved!`);

    window.getSelection().removeAllRanges();
    dismissBar();
  }

  // --- Execute Undo (Ctrl+Z) ---
  function executeUndo() {
    if (undoStack.length === 0) {
      showToast('⚠️ Nothing to undo');
      return;
    }

    const action = undoStack.pop();

    // Remove visual highlight
    if (hasHighlightAPI && highlightSet[action.color.tag]) {
      highlightSet[action.color.tag].delete(action.range);
    }
    if (action.markNode && action.markNode.parentNode) {
      const parent = action.markNode.parentNode;
      const textNode = document.createTextNode(action.markNode.textContent);
      parent.replaceChild(textNode, action.markNode);
    }

    // Remove from local cache
    chrome.runtime.sendMessage({ type: 'POP_LAST_CACHE' });

    // Push to Redo stack
    redoStack.push(action);

    showToast('↩️ Highlight undone (Ctrl+U / Redo available)');
    dismissBar();
  }

  // --- Execute Redo (Ctrl+U or Ctrl+Shift+Z) ---
  function executeRedo() {
    if (redoStack.length === 0) {
      showToast('⚠️ Nothing to redo');
      return;
    }

    const action = redoStack.pop();

    // Re-apply visual highlight
    let visuallyDone = false;
    if (hasHighlightAPI && highlightSet[action.color.tag]) {
      highlightSet[action.color.tag].add(action.range);
      visuallyDone = true;
    }
    if (!visuallyDone) {
      try {
        const mark = document.createElement('mark');
        mark.className = 'notaty-hl';
        mark.style.backgroundColor = action.color.hex;
        mark.style.color = action.color.textDark ? '#000000' : '#ffffff';
        mark.textContent = action.text;
        action.range.deleteContents();
        action.range.insertNode(mark);
        action.markNode = mark;
      } catch (e) {}
    }

    // Re-cache in background storage
    chrome.runtime.sendMessage({
      type: 'CACHE_HIGHLIGHT',
      payload: {
        text: action.selectionData.text,
        paragraph: action.selectionData.paragraph,
        url: action.selectionData.url,
        title: action.selectionData.title,
        color: action.color.hex,
        colorName: action.color.name
      }
    });

    // Push back to Undo stack
    undoStack.push(action);

    showToast(`🔁 Redone highlight in ${action.color.name}!`);
    dismissBar();
  }

  function execCopyOnly() {
    if (!currentSelectionData) return;
    const d = currentSelectionData;
    const clipText = formatClippingText(d, 'copied');

    navigator.clipboard.writeText(clipText).then(() => {
      showToast('📋 Copied with website & paragraph context!');
      dismissBar();
    }).catch(() => {
      showToast('Clipboard access denied');
      dismissBar();
    });
  }

  function execObsidianSync() {
    if (!currentSelectionData) return;
    const d = currentSelectionData;
    const clipMarkdown = '\n\n---\n' + formatClippingText(d, 'Obsidian Clip');

    chrome.storage.local.get(['settings'], (res) => {
      const vault = (res.settings && res.settings.obsidianVault) ? res.settings.obsidianVault : 'obsidian-NOTES';
      const folder = (res.settings && res.settings.obsidianFolder) ? res.settings.obsidianFolder : 'Notaty Highlights';
      const cleanTitle = (d.title || 'Web Clipping').replace(/[\/\\:*?"<>|]/g, '-').trim().substring(0, 40);
      const filePath = folder ? `${folder}/${cleanTitle}` : cleanTitle;

      const uri = `obsidian://new?vault=${encodeURIComponent(vault)}&file=${encodeURIComponent(filePath)}&content=${encodeURIComponent(clipMarkdown)}&append=true`;

      navigator.clipboard.writeText(clipMarkdown).catch(() => {});
      execHighlight(PALETTE[4]); // purple

      const a = document.createElement('a');
      a.href = uri;
      document.body.appendChild(a);
      a.click();
      setTimeout(() => a.remove(), 100);

      showToast(`💜 Sent to Obsidian vault "${vault}"!`);
    });
  }

  function showToast(msg) {
    let t = document.querySelector('.notaty-toast');
    if (!t) {
      t = document.createElement('div');
      t.className = 'notaty-toast';
      document.documentElement.appendChild(t);
    }
    t.innerHTML = msg;
    t.classList.add('show');
    setTimeout(() => t.classList.remove('show'), 2400);
  }

})();
